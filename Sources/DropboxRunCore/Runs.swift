import Darwin

/// The marker file every run folder holds.
public let runMarker = "mac-dropbox-run"

/// The files a run folder may hold, removed by cancel and result before the claim, the
/// marker and the folder itself. A folder holding anything else is left in place.
public let runFiles = [
    "path", "pause", "dropbox-fix.sh", "iopolicy.js", "dropbox-run", "pid", "pid.tmp",
    "osa.err", "output", "messages", "exit_code", "exit_code.tmp",
]
/// The folders a run folder may hold; they contain only regular files.
public let runDirs = ["scan", "work"]

/// A run folder opened by descriptor inside its runs folder.
public struct Run {
    public let runs: OpenFolder
    public let id: String
    public let dir: FD
    public var path: String { runs.path + "/" + id }
}

/// Creates a new run folder (mode 0700, a random 8-character id) and checks its contract.
public func createRun(in runs: OpenFolder) throws -> Run {
    let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789".utf8)
    for _ in 0..<100 {
        var id = ""
        for _ in 0..<8 { id.append(Character(UnicodeScalar(chars[Int(arc4random_uniform(UInt32(chars.count)))]))) }
        if mkdirat(runs.fd.fd, id, 0o700) != 0 {
            if errno == EEXIST { continue }
            throw ToolError(1, "could not create a run folder under \(runs.path): \(errnoText(errno))")
        }
        let fd = openat(runs.fd.fd, id, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            unlinkat(runs.fd.fd, id, AT_REMOVEDIR)
            throw ToolError(1, "could not open the new run folder under \(runs.path)")
        }
        let run = Run(runs: runs, id: id, dir: FD(fd))
        _ = fchmod(fd, 0o700)   // mkdirat applies the umask
        do {
            try checkContract(fd, run.path)
        } catch {
            unlinkat(runs.fd.fd, id, AT_REMOVEDIR)
            throw ToolError(1, "the new run folder \(run.path) is not mode 700 without an ACL; Terminal was not asked")
        }
        return run
    }
    throw ToolError(1, "could not find a free run id under \(runs.path)")
}

/// Finds an existing run by id: a real folder meeting the contract that holds a regular,
/// non-link marker file. Nothing is created or changed.
public func locateRun(_ id: String, home: String? = nil) throws -> Run {
    let runs: OpenFolder
    do {
        runs = try openRunsFolder(create: false, home: home)
    } catch let e as ToolError {
        throw ToolError(1, "\(e.message)\nno run \(id)")
    }
    let notFound = ToolError(1, "no run \(id) under \(runs.path)")
    guard let st = lstatAt(runs.fd.fd, id), isDir(st) else { throw notFound }
    let fd = openat(runs.fd.fd, id, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { throw notFound }
    let run = Run(runs: runs, id: id, dir: FD(fd))
    do { try checkContract(fd, run.path) } catch { throw notFound }
    guard let m = lstatAt(fd, runMarker), isReg(m) else { throw notFound }
    return run
}

public enum Claim: Equatable { case none, runner, cancel, other }

/// Runs `body` while holding flock on the run folder itself. The runner claims a run and
/// cancel or result remove one only under this lock, so a runner can never claim a run in
/// the middle of its removal.
public func withRunLock<T>(_ run: Run, _ body: () -> T) -> T {
    while flock(run.dir.fd, LOCK_EX) != 0 && errno == EINTR {}
    defer { flock(run.dir.fd, LOCK_UN) }
    return body()
}

/// Claims a run for cancelling and, when the claim is cancel, removes it, both under the
/// run lock. Returns the claim.
@discardableResult
public func cancelAndRemove(_ run: Run) -> Claim {
    withRunLock(run) {
        let c = makeClaim(run.dir.fd, "cancel")
        if c == .cancel { removeRun(run) }
        return c
    }
}

/// The claim of a run: nothing, a link to exactly `runner` or `cancel`, or anything else.
public func readClaim(_ dir: Int32) -> Claim {
    guard let st = lstatAt(dir, "claim") else { return errno == ENOENT ? .none : .other }
    guard isLink(st) else { return .other }
    var buf = [CChar](repeating: 0, count: 64)
    let n = readlinkat(dir, "claim", &buf, buf.count)
    guard n > 0 else { return .other }
    let target = String(decoding: buf[0..<n].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    switch target {
    case "runner": return .runner
    case "cancel": return .cancel
    default: return .other
    }
}

/// Creates the claim link when there is no claim at all (an existing claim, whatever it is,
/// is never written through), then reads the claim back.
public func makeClaim(_ dir: Int32, _ target: String) -> Claim {
    if lstatAt(dir, "claim") == nil && errno == ENOENT {
        _ = symlinkat(target, dir, "claim")
    }
    return readClaim(dir)
}

/// Removes the regular files of a folder inside the run, then the folder. Returns false
/// when anything is left.
private func removeInnerFolder(_ run: Run, _ name: String) -> Bool {
    let fd = openat(run.dir.fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { return false }
    let h = FD(fd)
    let dupFD = dup(h.fd)
    guard dupFD >= 0, let dirp = fdopendir(dupFD) else {
        if dupFD >= 0 { close(dupFD) }
        return false
    }
    var ok = true
    var names: [String] = []
    while let ent = readdir(dirp) {
        let n = withUnsafePointer(to: ent.pointee.d_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(ent.pointee.d_namlen) + 1) { String(cString: $0) }
        }
        if n != "." && n != ".." { names.append(n) }
    }
    closedir(dirp)
    for n in names {
        guard let st = lstatAt(h.fd, n), isReg(st) || isLink(st) else { ok = false; continue }
        if unlinkat(h.fd, n, 0) != 0 { ok = false }
    }
    if !ok { return false }
    return unlinkat(run.dir.fd, name, AT_REMOVEDIR) == 0
}

/// Removes a run's own entries, then the claim, then the marker, then the folder, all by
/// descriptor. When an entry cannot be removed, or one of its names is taken by something
/// of another kind, the claim and the marker are kept, so a cancelled run stays cancelled
/// and can still be found by its id; when the claim cannot be removed the marker is kept.
/// Returns false when something is left.
@discardableResult
public func removeRun(_ run: Run) -> Bool {
    var left = false
    let d = run.dir.fd
    // A name that cannot be looked up (an error other than "no such file") is not taken as
    // absent: the run is kept.
    func look(_ f: String) -> stat?? {
        if let st = lstatAt(d, f) { return .some(st) }
        if errno == ENOENT { return .some(nil) }
        warn("cannot check \(run.path)/\(f); the run is kept")
        left = true
        return nil
    }
    for f in runFiles {
        guard let found = look(f), let st = found else { continue }
        if isReg(st) || isLink(st) {
            if unlinkat(d, f, 0) != 0 {
                warn("could not remove \(run.path)/\(f)")
                left = true
            }
        } else {
            warn("\(run.path)/\(f) is not a file; the run is kept")
            left = true
        }
    }
    for f in runDirs {
        guard let found = look(f), let st = found else { continue }
        if isDir(st) {
            if !removeInnerFolder(run, f) {
                warn("could not remove \(run.path)/\(f)")
                left = true
            }
        } else {
            warn("\(run.path)/\(f) is not a folder; the run is kept")
            left = true
        }
    }
    if left {
        warn("the run folder was not fully removed; its claim and marker are kept: \(run.path)")
        return false
    }
    guard let claimFound = look("claim"), let markerFound = look(runMarker) else {
        warn("the run folder was not fully removed; its claim and marker are kept: \(run.path)")
        return false
    }
    if let st = claimFound, isLink(st), unlinkat(d, "claim", 0) != 0 {
        warn("could not remove \(run.path)/claim; the marker is kept")
        return false
    }
    if let st = markerFound, isReg(st), unlinkat(d, runMarker, 0) != 0 {
        return false
    }
    if unlinkat(run.runs.fd.fd, run.id, AT_REMOVEDIR) != 0 {
        warn("the run folder holds other entries and was left in place: \(run.path)")
        return false
    }
    return true
}

// MARK: - the lock

/// Opens the lock file `runs/lock`: a regular file of this user with one link, created with
/// mode 600 when missing. `inheritable` leaves close-on-exec off, so that the processes a
/// runner starts keep the lock while they live.
public func openLock(_ runs: OpenFolder, inheritable: Bool) throws -> FD {
    var flags = O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK
    if !inheritable { flags |= O_CLOEXEC }
    let fd = openat(runs.fd.fd, "lock", flags, 0o600)
    guard fd >= 0 else {
        throw ToolError(1, "cannot open the lock \(runs.path)/lock (\(errnoText(errno))); it must be a regular file of this user")
    }
    let h = FD(fd)
    guard let st = fstatOf(fd), isReg(st), st.st_uid == getuid(), st.st_nlink == 1 else {
        throw ToolError(1, "the lock \(runs.path)/lock is not a regular file of this user")
    }
    // O_NONBLOCK was only for opening; reads and writes of the lock file need no such mode.
    _ = fcntl(fd, F_SETFL, 0)
    return h
}

/// The run id recorded in the lock file, when it is 8 letters or digits.
func lockHolder(_ fd: Int32) -> String? {
    var buf = [UInt8](repeating: 0, count: 64)
    let n = buf.withUnsafeMutableBytes { pread(fd, $0.baseAddress!, $0.count, 0) }
    guard n > 0 else { return nil }
    let text = String(decoding: buf[0..<n], as: UTF8.self)
    let first = text.split(whereSeparator: { $0 == " " || $0 == "\n" }).first.map(String.init) ?? ""
    return isRunID(first) ? first : nil
}

/// Tries the lock without waiting and releases it at once. Returns nil when it is free, or
/// the message to print when it is held.
public func lockHeldMessage(_ runs: OpenFolder) throws -> String? {
    let lock = try openLock(runs, inheritable: false)
    if flock(lock.fd, LOCK_EX | LOCK_NB) == 0 {
        flock(lock.fd, LOCK_UN)
        return nil
    }
    guard errno == EWOULDBLOCK else {
        throw ToolError(1, "cannot lock \(runs.path)/lock: \(errnoText(errno))")
    }
    let who = lockHolder(lock.fd).map { " (run \($0))" } ?? ""
    return "another Terminal download, or a read it started, is still running\(who); Terminal was not asked. The system releases the lock when they end; read that run with terminal-result"
}
