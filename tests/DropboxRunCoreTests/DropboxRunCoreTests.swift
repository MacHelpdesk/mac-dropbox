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

/// What a thread of its own found when it took the run lock with a signal waiting.
final class LockProbe: @unchecked Sendable {
    let run: Run
    var sent = false
    var ran = false
    var interruptedBy: Int32? = nil
    init(_ run: Run) { self.run = run }
}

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
    @Test("no entry passes on the way and as the runs folder") func noEntryPassesOnTheWayAndAsTheRunsFolder() throws {
        let t = try TempFolder()
        let d = openDir(t.sub("a"))
        #expect(aclKind(fd: d.fd) == AclKind.none)
        #expect(throws: Never.self) { try checkWayLevel(d.fd, "a") }
        #expect(throws: Never.self) { try checkContract(d.fd, "a") }
    }

    @Test("entries decide the level", arguments: [
        ([AclEntryKind.deny], true, AclKind.denyOnly, true),
        ([AclEntryKind.deny], false, AclKind.denyOnly, true),
        ([AclEntryKind.deny, .allow], true, AclKind.allows, false),
        ([AclEntryKind.allow], true, AclKind.allows, false),
    ])
    func entriesDecideTheLevel(kinds: [AclEntryKind], perm: Bool, kind: AclKind, passesOnTheWay: Bool) throws {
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
    @Test("the contract needs exactly 0700", arguments: [(mode_t(0o700), true), (0o755, false), (0o1700, false), (0o750, false)])
    func theContractNeedsExactly0700(mode: mode_t, passes: Bool) throws {
        let t = try TempFolder()
        let d = openDir(t.sub("r", mode: mode))
        if passes {
            #expect(throws: Never.self) { try checkContract(d.fd, "r") }
        } else {
            #expect(throws: ToolError.self) { try checkContract(d.fd, "r") }
        }
    }

    @Test("a level on the way is not writable by others unless sticky", arguments: [(mode_t(0o755), true), (0o775, false), (0o1777, true), (0o757, false)])
    func aLevelOnTheWayIsNotWritableByOthersUnlessSticky(mode: mode_t, passes: Bool) throws {
        let t = try TempFolder()
        let d = openDir(t.sub("w", mode: mode))
        if passes {
            #expect(throws: Never.self) { try checkWayLevel(d.fd, "w") }
        } else {
            #expect(throws: ToolError.self) { try checkWayLevel(d.fd, "w") }
        }
    }

    @Test("the runs folder is created from the home folder down and found again") func theRunsFolderIsCreatedFromTheHomeFolderDownAndFoundAgain() throws {
        let t = try TempFolder()
        let home = t.sub("home", mode: 0o755)
        #expect(throws: ToolError.self) { try openRunsFolder(create: false, home: home) }
        let runs = try openRunsFolder(create: true, home: home)
        #expect(runs.path == home + "/.local/state/mac-dropbox/runs")
        _ = try openRunsFolder(create: false, home: home)
    }

    // spec-example: dropbox-local-files / a name that starts with a combining mark is a level of its own
    @Test("a name that starts with a combining mark is a level of its own")
    func combiningMarkLevel() throws {
        let t = try TempFolder()
        let x = t.sub("x", mode: 0o777)
        let level = x + "/\u{301}level"
        mkdir(level, 0o755)
        let home = level + "/home"
        mkdir(home, 0o755)
        chmod(level, 0o755)
        chmod(home, 0o755)
        do {
            _ = try openRunsFolder(create: true, home: home)
            Issue.record("a group-writable level before the combining mark was not checked")
        } catch let e as ToolError {
            #expect(e.message.contains("/x can be changed by another account"))
        }
        #expect(lstatAt(openDir(home).fd, ".local") == nil)
    }

    @Test("a linked level is refused") func aLinkedLevelIsRefused() throws {
        let t = try TempFolder()
        let home = t.sub("home", mode: 0o755)
        _ = t.sub("elsewhere")
        mkdir(home + "/.local", 0o700)
        symlink(t.path + "/elsewhere", home + "/.local/state")
        #expect(throws: ToolError.self) { try openRunsFolder(create: true, home: home) }
        #expect(lstatAt(openDir(t.path + "/elsewhere").fd, "mac-dropbox") == nil)
    }
}

// One test at a time: two of them hold a SIGTERM on a thread of their own, and run at the same
// time one could take the signal that waits on the other's thread (the tool has one thread).
@Suite("runs, claims and removal", .serialized)
struct RunTests {
    func makeRuns() throws -> (TempFolder, OpenFolder) {
        let t = try TempFolder()
        let home = t.sub("home", mode: 0o755)
        return (t, try openRunsFolder(create: true, home: home))
    }

    @Test("a cancel claim wins when there is none, and a runner claim is never overwritten") func aCancelClaimWinsWhenThereIsNoneAndARunnerClaimIsNeverOverwritten() throws {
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

    @Test("removal keeps the claim and marker when an entry cannot go") func removalKeepsTheClaimAndMarkerWhenAnEntryCannotGo() throws {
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

    @Test("the run lock excludes a second holder of the run folder")
    func runLockExcludes() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        let other = FD(openat(runs.fd.fd, run.id, O_RDONLY | O_DIRECTORY))
        let blocked: Bool? = withRunLock(run) {
            flock(other.fd, LOCK_EX | LOCK_NB) != 0 && errno == EWOULDBLOCK
        }
        #expect(blocked == true)
        #expect(flock(other.fd, LOCK_EX | LOCK_NB) == 0)
        flock(other.fd, LOCK_UN)
    }

    // spec-example: dropbox-local-files / a run lock that cannot be taken runs nothing
    @Test("a run lock that cannot be taken runs nothing")
    func aRunLockThatCannotBeTakenRunsNothing() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        #expect(createFileAt(run.dir.fd, runMarker, [], mode: 0o400))
        // The same run through a descriptor flock refuses (EBADF): not an interrupted call.
        let broken = Run(runs: runs, id: run.id, dir: FD(-1))
        var ran = false
        let got: Int? = withRunLock(broken) { ran = true; return 1 }
        #expect(got == nil)
        #expect(!ran)
        #expect(cancelAndRemove(broken) == nil)
        #expect(readClaim(run.dir.fd) == .none)
        #expect(lstatAt(run.dir.fd, runMarker) != nil)
    }

    @Test("removal looks at everything first and removes nothing when something is wrong")
    func removalLooksAtEverythingFirst() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        func fresh() throws -> Run {
            let run = try createRun(in: runs)
            #expect(createFileAt(run.dir.fd, runMarker, [], mode: 0o400))
            #expect(createFileAt(run.dir.fd, "output", Array("x".utf8), mode: 0o600))
            _ = makeClaim(run.dir.fd, "cancel")
            return run
        }
        func untouched(_ run: Run) {
            #expect(readClaim(run.dir.fd) == .cancel)
            #expect(lstatAt(run.dir.fd, runMarker) != nil)
            #expect(lstatAt(run.dir.fd, "output") != nil)
        }
        // A name that is not the run's: before, the run's files, claim and marker went and
        // the folder stayed, no longer found by its id.
        let extra = try fresh()
        #expect(createFileAt(extra.dir.fd, "stranger", [], mode: 0o600))
        #expect(!removeRun(extra))
        untouched(extra)
        // A link where a regular file belongs is not something to remove.
        let linked = try fresh()
        #expect(symlinkat("/etc/hosts", linked.dir.fd, "messages") == 0)
        #expect(!removeRun(linked))
        untouched(linked)
        #expect(lstatAt(linked.dir.fd, "messages") != nil)
        // A claim that is not a link: before, it was skipped and the marker removed.
        let odd = try createRun(in: runs)
        #expect(createFileAt(odd.dir.fd, runMarker, [], mode: 0o400))
        #expect(createFileAt(odd.dir.fd, "claim", [], mode: 0o600))
        #expect(!removeRun(odd))
        #expect(lstatAt(odd.dir.fd, runMarker) != nil)
        #expect(lstatAt(odd.dir.fd, "claim") != nil)
    }

    @Test("a marker that cannot be removed keeps the claim")
    func aMarkerThatCannotBeRemovedKeepsTheClaim() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        #expect(createFileAt(run.dir.fd, runMarker, [], mode: 0o400))
        #expect(createFileAt(run.dir.fd, "output", Array("x".utf8), mode: 0o600))
        _ = makeClaim(run.dir.fd, "cancel")
        let marker = FD(openat(run.dir.fd, runMarker, O_RDONLY))
        #expect(fchflags(marker.fd, UInt32(UF_IMMUTABLE)) == 0)
        defer { fchflags(marker.fd, 0) }
        // Before: the claim was removed first, so a runner arriving later could claim the run.
        #expect(!removeRun(run))
        #expect(readClaim(run.dir.fd) == .cancel)
        #expect(lstatAt(run.dir.fd, runMarker) != nil)
        #expect(lstatAt(run.dir.fd, "output") != nil)
        #expect(fchflags(marker.fd, 0) == 0)
        #expect(removeRun(run))
    }

    // spec-example: dropbox-local-files / a script is not sent when nobody can read it
    @Test("a script is not sent when nobody can read it")
    func aScriptIsNotSentWhenNobodyCanReadIt() {
        signal(SIGPIPE, SIG_IGN)
        var fds: [Int32] = [0, 0]
        #expect(pipe(&fds) == 0)
        var readEnd: FD? = FD(fds[0])
        var writeEnd: FD? = FD(fds[1])
        // The child closed its standard input; the only read end left is this process's own.
        // Before, that copy stayed open and the write of a short script succeeded.
        #expect(!handScript(Array("on run\nend run\n".utf8), readEnd: &readEnd, writeEnd: &writeEnd))
        #expect(readEnd == nil && writeEnd == nil)
        // With a reader that keeps its end, the script goes into the pipe.
        #expect(pipe(&fds) == 0)
        let childEnd = FD(dup(fds[0]))
        readEnd = FD(fds[0]); writeEnd = FD(fds[1])
        #expect(handScript(Array("x".utf8), readEnd: &readEnd, writeEnd: &writeEnd))
        withExtendedLifetime(childEnd) {}
    }

    // spec-example: dropbox-local-files / a name that cannot be looked up is not absent
    @Test("a name that cannot be looked up is not absent")
    func aNameThatCannotBeLookedUpIsNotAbsent() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        if case .absent = lookupAt(run.dir.fd, "exit_code") {} else { Issue.record("a missing name is absent") }
        #expect(createFileAt(run.dir.fd, "exit_code", Array("0\n".utf8), mode: 0o600))
        if case .found = lookupAt(run.dir.fd, "exit_code") {} else { Issue.record("an existing name is found") }
        // A name longer than the file system allows cannot be looked up: that is a failure,
        // not "no such file".
        let long = String(repeating: "x", count: 2000)
        if case .failed = lookupAt(run.dir.fd, long) {} else { Issue.record("a failed lookup is not absent") }
    }

    // spec-example: dropbox-local-files / a signal that is waiting when the run lock is taken
    @Test("a signal that is waiting when the run lock is taken runs nothing")
    func aSignalWaitingWhenTheRunLockIsTakenRunsNothing() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        // A signal that is ignored is dropped even while it is held: the test process may have
        // been started with TERM ignored.
        let before = signal(SIGTERM, SIG_DFL)
        defer { signal(SIGTERM, before) }
        // On a thread of its own (a signal cannot be sent to a thread of the test runner's
        // pool): TERM is held for that thread and sent to it alone, so it stays pending.
        let probe = LockProbe(run)
        var thread: pthread_t? = nil
        let made = pthread_create(&thread, nil, { raw in
            let p = Unmanaged<LockProbe>.fromOpaque(raw).takeRetainedValue()
            var set = sigset_t()
            sigemptyset(&set)
            sigaddset(&set, SIGTERM)
            pthread_sigmask(SIG_BLOCK, &set, nil)
            p.sent = pthread_kill(pthread_self(), SIGTERM) == 0 && takePendingSignalPeek()
            // The lock is free: the first try takes it. Before, the body then ran although
            // the signal had arrived first.
            if case .interrupted(let s) = withRunLock(p.run, waitMillis: 1000, { p.ran = true }) { p.interruptedBy = s }
            _ = takePendingSignal()   // nothing is left pending when the thread ends
            return nil
        }, Unmanaged.passRetained(probe).toOpaque())
        #expect(made == 0)
        if let thread { pthread_join(thread, nil) }
        #expect(probe.sent)
        #expect(probe.interruptedBy == SIGTERM)
        #expect(!probe.ran)
        // The lock was given back, and without a signal the body runs.
        let other = FD(open(run.path, O_RDONLY))
        #expect(flock(other.fd, LOCK_EX | LOCK_NB) == 0)
        flock(other.fd, LOCK_UN)
        var ran = false
        if case .done = withRunLock(run, waitMillis: 1000, { ran = true }) {} else { Issue.record("the lock was not taken") }
        #expect(ran)
    }

    // spec-example: dropbox-local-files / a try that takes the run lock after the limit gives it back
    @Test("a try that takes the run lock after the limit has passed runs nothing")
    func aTryThatTakesTheRunLockAfterTheLimitRunsNothing() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        // Another descriptor holds the lock. It lets go at the point right before the sleep
        // that follows the first try that failed, after more time than the limit: the next try
        // finds the lock free and the limit passed. Before, that try ran the body.
        let holder = FD(open(run.path, O_RDONLY))
        #expect(flock(holder.fd, LOCK_EX | LOCK_NB) == 0)
        var ran = false
        var failedTries = 0
        let got = lockRunTimed(run, waitMillis: 1000, beforeSleep: {
            failedTries += 1
            usleep(1_200_000)
            flock(holder.fd, LOCK_UN)
        }) { ran = true }
        #expect(failedTries == 1)
        if case .busy = got {} else { Issue.record("a lock taken after the limit was not reported as busy") }
        #expect(!ran)
        // The lock was given back.
        #expect(flock(holder.fd, LOCK_EX | LOCK_NB) == 0)
        flock(holder.fd, LOCK_UN)
        // A lock that is free at the first try is taken whatever the limit.
        if case .done = withRunLock(run, waitMillis: 0, { ran = true }) {} else { Issue.record("a free lock was not taken") }
        #expect(ran)
    }

    // spec-example: dropbox-local-files / an interruption is not reported as a busy lock
    @Test("a signal that arrives before a late try is an interruption, not a busy lock")
    func aSignalBeforeALateTryIsAnInterruption() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        let before = signal(SIGTERM, SIG_DFL)
        defer { signal(SIGTERM, before) }
        let probe = LockProbe(run)
        var thread: pthread_t? = nil
        let made = pthread_create(&thread, nil, { raw in
            let p = Unmanaged<LockProbe>.fromOpaque(raw).takeRetainedValue()
            var set = sigset_t()
            sigemptyset(&set)
            sigaddset(&set, SIGTERM)
            pthread_sigmask(SIG_BLOCK, &set, nil)
            let holder = FD(open(p.run.path, O_RDONLY))
            flock(holder.fd, LOCK_EX | LOCK_NB)
            // In the sleep after the first try: TERM arrives, the limit passes, the lock is
            // let go. Before, the next try reported a busy lock.
            let got = lockRunTimed(p.run, waitMillis: 1000, beforeSleep: {
                p.sent = pthread_kill(pthread_self(), SIGTERM) == 0 && takePendingSignalPeek()
                usleep(1_200_000)
                flock(holder.fd, LOCK_UN)
            }) { p.ran = true }
            if case .interrupted(let s) = got { p.interruptedBy = s }
            _ = takePendingSignal()
            return nil
        }, Unmanaged.passRetained(probe).toOpaque())
        #expect(made == 0)
        if let thread { pthread_join(thread, nil) }
        #expect(probe.sent)
        #expect(probe.interruptedBy == SIGTERM)
        #expect(!probe.ran)
    }

    // spec-example: dropbox-local-files / a home folder whose path a shell may read differently is not handed to Terminal
    @Test("paths a shell may read differently inside single quotes", arguments: [
        ("/h/me/.local", true), ("/h/m e's/新", true), ("/h/m\\e", false),
        ("/h/me!x", false), ("/h/m\ne", false), ("/h/m\u{7F}e", false),
    ])
    func pathsAShellMayReadDifferently(path: String, neutral: Bool) {
        #expect(shellNeutral(path) == neutral)
    }

    // spec-example: dropbox-local-files / the result is removed last
    @Test("a removal that fails before the result files keeps the result, the claim and the marker")
    func aRemovalThatFailsBeforeTheResultKeepsIt() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        #expect(createFileAt(run.dir.fd, runMarker, [], mode: 0o400))
        for f in ["output", "messages", "exit_code", "path"] {
            #expect(createFileAt(run.dir.fd, f, Array("x\n".utf8), mode: 0o600))
        }
        _ = makeClaim(run.dir.fd, "runner")
        // A work folder that can be listed but not changed: everything passes the look, and
        // removing what is in it fails. Before, the result files were already gone by then.
        #expect(mkdirat(run.dir.fd, "work", 0o700) == 0)
        let work = FD(openat(run.dir.fd, "work", O_RDONLY | O_DIRECTORY))
        #expect(createFileAt(work.fd, "todo", [], mode: 0o600))
        #expect(fchmod(work.fd, 0o500) == 0)
        defer { fchmod(work.fd, 0o700) }
        #expect(!removeRun(run))
        for f in ["output", "messages", "exit_code", runMarker] { #expect(lstatAt(run.dir.fd, f) != nil) }
        #expect(readClaim(run.dir.fd) == .runner)
        // The run's other file went: only the result, the claim and the marker are promised.
        #expect(lstatAt(run.dir.fd, "path") == nil)
        #expect(fchmod(work.fd, 0o700) == 0)
        #expect(removeRun(run))
    }

    // spec-example: dropbox-local-files / a runs folder that forbids removal keeps the whole run
    @Test("a flag on the runs folder that forbids removing a run from it removes nothing")
    func aFlagOnTheRunsFolderRemovesNothing() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        #expect(createFileAt(run.dir.fd, runMarker, [], mode: 0o400))
        #expect(createFileAt(run.dir.fd, "output", Array("x".utf8), mode: 0o600))
        _ = makeClaim(run.dir.fd, "cancel")
        #expect(fchflags(runs.fd.fd, UInt32(UF_APPEND)) == 0)
        defer { fchflags(runs.fd.fd, 0) }
        // Before: the run's entries and its marker went, the folder stayed and was not found.
        #expect(!removeRun(run))
        #expect(lstatAt(run.dir.fd, "output") != nil)
        #expect(lstatAt(run.dir.fd, runMarker) != nil)
        #expect(readClaim(run.dir.fd) == .cancel)
        #expect(fchflags(runs.fd.fd, 0) == 0)
        #expect(removeRun(run))
    }

    // spec-example: dropbox-local-files / a claim that cannot be read is not a claim of another kind
    @Test("a claim that cannot be looked up is unknown, not absent and not other")
    func aClaimThatCannotBeLookedUpIsUnknown() throws {
        let (tmp, runs) = try makeRuns()
        defer { withExtendedLifetime(tmp) {} }
        let run = try createRun(in: runs)
        #expect(readClaimChecked(run.dir.fd) == Claim.none)
        _ = makeClaim(run.dir.fd, "runner")
        #expect(readClaimChecked(run.dir.fd) == .runner)
        // A descriptor that is not open: the lookup fails for a reason other than "no such file".
        #expect(readClaimChecked(-1) == nil)
        #expect(readClaim(-1) == .other)
    }

    @Test("the lock reports its holder while held and is free after") func theLockReportsItsHolderWhileHeldAndIsFreeAfter() throws {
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

    @Test("a record round-trips") func aRecordRoundTrips() {
        let r = PaceRecord(boot: boot, nanos: 42, state: .done)
        #expect(PaceRecord.parse(Array(r.line.utf8)) == r)
    }

    @Test("malformed records are not records", arguments: [
        "",
        "pending\n",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 42 done",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 42 done\nmore\n",
        "mac-dropbox-pace 2 00000000-0000-0000-0000-000000000000 42 done\n",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 42 done extra\n",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 -1 done\n",
        "mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 42 later\n",
    ])
    func malformedRecordsAreNotRecords(text: String) {
        #expect(PaceRecord.parse(Array(text.utf8)) == nil)
    }

    // spec-example: dropbox-local-files / records that are not trusted wait the full pause
    @Test("records that are not trusted wait the full pause") func recordsThatAreNotTrustedWaitTheFullPause() {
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
    @Test("a recent record shortens the wait") func aRecentRecordShortensTheWait() {
        let now: UInt64 = 1_000_000_000_000
        let three = PaceRecord(boot: boot, nanos: now - 3_000_000_000, state: .done)
        #expect(secondsLeft(record: three, pause: 7, boot: boot, now: now) == 4)
        let partial = PaceRecord(boot: boot, nanos: now - 2_500_000_000, state: .done)
        #expect(secondsLeft(record: partial, pause: 7, boot: boot, now: now) == 5)
        let old = PaceRecord(boot: boot, nanos: now - 9_000_000_000, state: .done)
        #expect(secondsLeft(record: old, pause: 7, boot: boot, now: now) == 0)
    }

    @Test("the boot session can be read") func theBootSessionCanBeRead() {
        #expect(bootSession() != nil)
    }
}

@Suite("hand-off and result parsing")
struct ParseTests {
    @Test("hand-off files are checked strictly") func handOffFilesAreCheckedStrictly() {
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

    @Test("the first stop line is reported", arguments: [
        ("downloaded=1\n", nil as String?),
        ("stopped=fileproviderd_restarted\ndownloaded=0\n", "fileproviderd_restarted"),
        ("stopped=something_else\n", "unknown"),
        ("stopped=\n", "unknown"),
        ("x\nstopped=timeouts\nstopped=read_not_stopped\n", "timeouts"),
    ])
    func theFirstStopLineIsReported(output: String, reason: String?) {
        #expect(stopReason(in: Array(output.utf8)) == reason)
    }

    // A status has no limit of its own on its digits (123456 was refused before); a process
    // id has, because it becomes a pid_t.
    @Test("exit status files", arguments: [("0\n", "0" as String?), ("2", "2"), ("12\n\n", "12"), ("123456\n", "123456"),
                                           (String(repeating: "9", count: 100) + "\n", String(repeating: "9", count: 100)),
                                           ("", nil), ("x\n", nil), ("1 2\n", nil), ("\n", nil)])
    func exitStatusFiles(text: String, code: String?) {
        #expect(parseExitCode(Array(text.utf8)) == code)
    }

    @Test("process ids", arguments: [("1\n", pid_t(1) as pid_t?), ("12345", 12345), ("0\n", nil), ("99999999999\n", nil),
                                     ("4294967297\n", nil), ("", nil), ("12x\n", nil)])
    func processIDs(text: String, pid: pid_t?) {
        #expect(parsePID(Array(text.utf8)) == pid)
    }

    @Test("the stop line is found in a large output without a list of its lines")
    func theStopLineIsFoundInALargeOutput() {
        var big = [UInt8](repeating: 120, count: 4 << 20)
        big.append(10)
        big += Array("stopped=timeouts\nonline_only_file=stopped=x\n".utf8)
        #expect(stopReason(in: big) == "timeouts")
        #expect(stopReason(in: Array("xstopped=timeouts\n".utf8)) == nil)
        #expect(stopReason(in: Array("stopped=timeouts".utf8)) == "timeouts")
    }

    // spec-example: dropbox-local-files / a stop reason of any length is compared as bytes
    @Test("a very long stop value is unknown and a known one is found whatever follows")
    func aVeryLongStopValueIsUnknown() {
        var big = Array("stopped=".utf8)
        big += [UInt8](repeating: 120, count: 8 << 20)
        big.append(10)
        big += Array("stopped=timeouts\n".utf8)
        #expect(stopReason(in: big) == "unknown")
        #expect(stopReason(in: Array("stopped=timeoutsx\n".utf8)) == "unknown")
        #expect(stopReason(in: Array("stopped=\u{FF}\u{FE}\n".unicodeScalars.map { UInt8($0.value) })) == "unknown")
        for k in ["timeouts", "fast_failures", "fileproviderd_restarted", "read_not_stopped"] {
            #expect(stopReason(in: Array("downloaded=0\nstopped=\(k)\nx\n".utf8)) == k)
        }
        #expect(parseExitCode(Array((String(repeating: "7", count: 5000) + "\n").utf8)) == String(repeating: "7", count: 5000))
    }

    // spec-example: dropbox-local-files / osascript is run by its full path
    @Test("osascript is the system's unless an absolute path is given for tests")
    func osascriptIsTheSystemsUnlessAnAbsolutePathIsGiven() {
        let old = getenv("DROPBOX_FIX_OSASCRIPT").map { String(cString: $0) }
        defer { if let old { setenv("DROPBOX_FIX_OSASCRIPT", old, 1) } else { unsetenv("DROPBOX_FIX_OSASCRIPT") } }
        unsetenv("DROPBOX_FIX_OSASCRIPT")
        #expect(osascriptPath() == "/usr/bin/osascript")
        setenv("DROPBOX_FIX_OSASCRIPT", "osascript", 1)
        #expect(osascriptPath() == "/usr/bin/osascript")
        setenv("DROPBOX_FIX_OSASCRIPT", "", 1)
        #expect(osascriptPath() == "/usr/bin/osascript")
        setenv("DROPBOX_FIX_OSASCRIPT", "/tmp/stand-in", 1)
        #expect(osascriptPath() == "/tmp/stand-in")
    }

    @Test("run ids and seconds") func runIdsAndSeconds() {
        #expect(isRunID("abcD1234"))
        #expect(!isRunID("abc"))
        #expect(!isRunID("../x/yy1"))
        #expect(parseSeconds("08") == 8)
        #expect(parseSeconds("") == nil)
        #expect(parseSeconds("123456") == nil)
    }
}
