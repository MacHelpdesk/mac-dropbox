import Darwin
import Testing
@testable import DropboxRunCore

/// A fresh folder under the temporary directory, removed when the value goes away.
final class TempFolder {
    let path: String
    init(mode: mode_t = 0o700) throws {
        let base = getenv("TMPDIR").map { String(cString: $0) } ?? "/tmp"
        var template = Array((base + "/dropbox-run-test.XXXXXX").utf8CString)
        guard let p = mkdtemp(&template) else { throw ToolError(1, "mkdtemp") }
        let raw = String(cString: p)
        let real = realpath(raw, nil)!
        path = String(cString: real)
        free(real)
        chmod(path, mode)
    }
    func sub(_ name: String, mode: mode_t = 0o700) -> String {
        let p = path + "/" + name
        mkdir(p, mode)
        chmod(p, mode)
        return p
    }
    deinit {
        if let pid = try? spawn(SpawnSpec(path: "/bin/rm", argv: ["rm", "-rf", path])) {
            var st: Int32 = 0
            waitpid(pid, &st, 0)
        }
    }
}

func openDir(_ p: String) -> FD { FD(open(p, O_RDONLY | O_DIRECTORY)) }

enum AclEntryKind: Sendable { case deny, allow }

// membership.h is not part of the Darwin module.
@_silgen_name("mbr_uid_to_uuid")
func mbr_uid_to_uuid(_ uid: uid_t, _ uu: UnsafeMutablePointer<UInt8>) -> Int32

/// Sets an ACL on a folder through acl_set_fd_np: one entry per kind, for this user, with
/// the delete permission when `withPerm`.
func setAcl(_ path: String, _ kinds: [AclEntryKind], withPerm: Bool = true) -> Bool {
    let fd = FD(open(path, O_RDONLY | O_DIRECTORY))
    guard let made = acl_init(Int32(kinds.count)) else { return false }
    var acl: acl_t? = made
    defer { acl_free(UnsafeMutableRawPointer(acl!)) }
    var uu = [UInt8](repeating: 0, count: 16)
    guard mbr_uid_to_uuid(getuid(), &uu) == 0 else { return false }
    for k in kinds {
        var e: acl_entry_t?
        guard acl_create_entry(&acl, &e) == 0 else { return false }
        acl_set_tag_type(e, k == .deny ? ACL_EXTENDED_DENY : ACL_EXTENDED_ALLOW)
        _ = uu.withUnsafeMutableBytes { acl_set_qualifier(e, $0.baseAddress) }
        var ps: acl_permset_t?
        acl_get_permset(e, &ps)
        acl_clear_perms(ps)
        if withPerm { acl_add_perm(ps, ACL_DELETE) }
        acl_set_permset(e, ps)
    }
    return acl_set_fd_np(fd.fd, acl, ACL_TYPE_EXTENDED) == 0
}

// spec-example: dropbox-local-files / ACL entries are read by tag
@Suite("ACL entries are read by tag")
struct AclTests {
    @Test func `no entry passes on the way and as the runs folder`() throws {
        let t = try TempFolder()
        let d = openDir(t.sub("a"))
        #expect(aclKind(fd: d.fd) == AclKind.none)
        #expect(throws: Never.self) { try checkWayLevel(d.fd, "a") }
        #expect(throws: Never.self) { try checkContract(d.fd, "a") }
    }

    @Test(arguments: [
        ([AclEntryKind.deny], true, AclKind.denyOnly, true),
        ([AclEntryKind.deny], false, AclKind.denyOnly, true),
        ([AclEntryKind.deny, .allow], true, AclKind.allows, false),
        ([AclEntryKind.allow], true, AclKind.allows, false),
    ])
    func `entries decide the level`(kinds: [AclEntryKind], perm: Bool, kind: AclKind, passesOnTheWay: Bool) throws {
        let t = try TempFolder()
        let p = t.sub("a")
        try #require(setAcl(p, kinds, withPerm: perm), "this volume does not take ACLs")
        let d = openDir(p)
        #expect(aclKind(fd: d.fd) == kind)
        if passesOnTheWay {
            #expect(throws: Never.self) { try checkWayLevel(d.fd, "a") }
        } else {
            #expect(throws: ToolError.self) { try checkWayLevel(d.fd, "a") }
        }
        #expect(throws: ToolError.self) { try checkContract(d.fd, "a") }
    }
}

@Suite("folder modes")
struct ModeTests {
    @Test(arguments: [(mode_t(0o700), true), (0o755, false), (0o1700, false), (0o750, false)])
    func `the contract needs exactly 0700`(mode: mode_t, passes: Bool) throws {
        let t = try TempFolder()
        let d = openDir(t.sub("r", mode: mode))
        if passes {
            #expect(throws: Never.self) { try checkContract(d.fd, "r") }
        } else {
            #expect(throws: ToolError.self) { try checkContract(d.fd, "r") }
        }
    }

    @Test(arguments: [(mode_t(0o755), true), (0o775, false), (0o1777, true), (0o757, false)])
    func `a level on the way is not writable by others unless sticky`(mode: mode_t, passes: Bool) throws {
        let t = try TempFolder()
        let d = openDir(t.sub("w", mode: mode))
        if passes {
            #expect(throws: Never.self) { try checkWayLevel(d.fd, "w") }
        } else {
            #expect(throws: ToolError.self) { try checkWayLevel(d.fd, "w") }
        }
    }

    @Test func `the runs folder is created from the home folder down and found again`() throws {
        let t = try TempFolder()
        let home = t.sub("home", mode: 0o755)
        #expect(throws: ToolError.self) { try openRunsFolder(create: false, home: home) }
        let runs = try openRunsFolder(create: true, home: home)
        #expect(runs.path == home + "/.local/state/mac-dropbox/runs")
        _ = try openRunsFolder(create: false, home: home)
    }

    @Test func `a linked level is refused`() throws {
        let t = try TempFolder()
        let home = t.sub("home", mode: 0o755)
        _ = t.sub("elsewhere")
        mkdir(home + "/.local", 0o700)
        symlink(t.path + "/elsewhere", home + "/.local/state")
        #expect(throws: ToolError.self) { try openRunsFolder(create: true, home: home) }
        #expect(lstatAt(openDir(t.path + "/elsewhere").fd, "mac-dropbox") == nil)
    }
}

@Suite("runs, claims and removal")
struct RunTests {
    func makeRuns() throws -> (TempFolder, OpenFolder) {
        let t = try TempFolder()
        let home = t.sub("home", mode: 0o755)
        return (t, try openRunsFolder(create: true, home: home))
    }

    @Test func `a cancel claim wins when there is none, and a runner claim is never overwritten`() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        #expect(readClaim(run.dir.fd) == .none)
        #expect(makeClaim(run.dir.fd, "cancel") == .cancel)
        #expect(makeClaim(run.dir.fd, "runner") == .cancel)
        let run2 = try createRun(in: runs)
        #expect(symlinkat("runner", run2.dir.fd, "claim") == 0)
        #expect(makeClaim(run2.dir.fd, "cancel") == .runner)
        let run3 = try createRun(in: runs)
        #expect(symlinkat("runnerX", run3.dir.fd, "claim") == 0)
        #expect(makeClaim(run3.dir.fd, "cancel") == .other)
    }

    @Test func `removal keeps the claim and marker when an entry cannot go`() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        #expect(createFileAt(run.dir.fd, runMarker, [], mode: 0o400))
        _ = makeClaim(run.dir.fd, "cancel")
        mkdirat(run.dir.fd, "path", 0o700)          // a run file name taken by a folder
        #expect(!removeRun(run))
        #expect(readClaim(run.dir.fd) == .cancel)
        #expect(lstatAt(run.dir.fd, runMarker) != nil)
        unlinkat(run.dir.fd, "path", AT_REMOVEDIR)
        #expect(removeRun(run))
        #expect(lstatAt(runs.fd.fd, run.id) == nil)
    }

    @Test func `the lock reports its holder while held and is free after`() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        #expect(try lockHeldMessage(runs) == nil)
        let held = try openLock(runs, inheritable: false)
        #expect(flock(held.fd, LOCK_EX | LOCK_NB) == 0)
        _ = Array("abcd1234 1\n".utf8).withUnsafeBytes { pwrite(held.fd, $0.baseAddress!, $0.count, 0) }
        // flock locks belong to the open file, so a second open of the same file conflicts.
        let message = try lockHeldMessage(runs)
        #expect(message?.contains("abcd1234") == true)
        flock(held.fd, LOCK_UN)
        #expect(try lockHeldMessage(runs) == nil)
    }
}

@Suite("pacing record")
struct PaceTests {
    let boot = "00000000-0000-0000-0000-000000000000"

    @Test func `a record round-trips`() {
        let r = PaceRecord(boot: boot, nanos: 42, state: .done)
        #expect(PaceRecord.parse(Array(r.line.utf8)) == r)
    }

    @Test(arguments: [
        "",
        "pending\n",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 42 done",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 42 done\nmore\n",
        "mac-dropbox-pace 2 00000000-0000-0000-0000-000000000000 42 done\n",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 42 done extra\n",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 -1 done\n",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 42 later\n",
    ])
    func `malformed records are not records`(text: String) {
        #expect(PaceRecord.parse(Array(text.utf8)) == nil)
    }

    // spec-example: dropbox-local-files / records that are not trusted wait the full pause
    @Test func `records that are not trusted wait the full pause`() {
        let now: UInt64 = 1_000_000_000_000
        let other = PaceRecord(boot: "OTHER-BOOT", nanos: now - 1_000_000_000, state: .done)
        let pending = PaceRecord(boot: boot, nanos: now - 1_000_000_000, state: .pending)
        let ahead = PaceRecord(boot: boot, nanos: now + 1_000_000_000, state: .done)
        #expect(secondsLeft(record: nil, pause: 7, boot: boot, now: now) == 7)
        #expect(secondsLeft(record: other, pause: 7, boot: boot, now: now) == 7)
        #expect(secondsLeft(record: pending, pause: 7, boot: boot, now: now) == 7)
        #expect(secondsLeft(record: ahead, pause: 7, boot: boot, now: now) == 7)
        #expect(secondsLeft(record: PaceRecord(boot: boot, nanos: 0, state: .done), pause: 7, boot: nil, now: now) == 7)
    }

    // spec-example: dropbox-local-files / a recent record shortens the wait
    @Test func `a recent record shortens the wait`() {
        let now: UInt64 = 1_000_000_000_000
        let three = PaceRecord(boot: boot, nanos: now - 3_000_000_000, state: .done)
        #expect(secondsLeft(record: three, pause: 7, boot: boot, now: now) == 4)
        let partial = PaceRecord(boot: boot, nanos: now - 2_500_000_000, state: .done)
        #expect(secondsLeft(record: partial, pause: 7, boot: boot, now: now) == 5)
        let old = PaceRecord(boot: boot, nanos: now - 9_000_000_000, state: .done)
        #expect(secondsLeft(record: old, pause: 7, boot: boot, now: now) == 0)
    }

    @Test func `the boot session can be read`() {
        #expect(bootSession() != nil)
    }
}

@Suite("hand-off and result parsing")
struct ParseTests {
    @Test func `hand-off files are checked strictly`() {
        let ok = checkHandoff(path: Array("/a b\0".utf8), pause: Array("180\n".utf8))
        if case .success(let v) = ok {
            #expect(v.0 == Array("/a b".utf8))
            #expect(v.1 == 180)
        } else {
            Issue.record("a good hand-off was refused")
        }
        let bad: [([UInt8]?, [UInt8]?)] = [
            (Array("\0".utf8), Array("180\n".utf8)),
            (Array("/a\0/b\0".utf8), Array("180\n".utf8)),
            (Array("/a".utf8), Array("180\n".utf8)),
            (nil, Array("180\n".utf8)),
            (Array("/a\0".utf8), Array("180\n0\n".utf8)),
            (Array("/a\0".utf8), Array("180".utf8)),
            (Array("/a\0".utf8), Array("123456\n".utf8)),
            (Array("/a\0".utf8), Array("\n".utf8)),
        ]
        for (p, q) in bad {
            if case .success = checkHandoff(path: p, pause: q) { Issue.record("accepted \(String(describing: p)) \(String(describing: q))") }
        }
    }

    @Test(arguments: [
        ("downloaded=1\n", nil as String?),
        ("stopped=fileproviderd_restarted\ndownloaded=0\n", "fileproviderd_restarted"),
        ("stopped=something_else\n", "unknown"),
        ("stopped=\n", "unknown"),
        ("x\nstopped=timeouts\nstopped=read_not_stopped\n", "timeouts"),
    ])
    func `the first stop line is reported`(output: String, reason: String?) {
        #expect(stopReason(in: Array(output.utf8)) == reason)
    }

    @Test(arguments: [("0\n", 0 as Int?), ("2", 2), ("12\n\n", 12), ("", nil), ("x\n", nil), ("1 2\n", nil)])
    func `exit status files`(text: String, code: Int?) {
        #expect(parseExitCode(Array(text.utf8)) == code)
    }

    @Test func `run ids and seconds`() {
        #expect(isRunID("abcD1234"))
        #expect(!isRunID("abc"))
        #expect(!isRunID("../x/yy1"))
        #expect(parseSeconds("08") == 8)
        #expect(parseSeconds("") == nil)
        #expect(parseSeconds("123456") == nil)
    }
}
