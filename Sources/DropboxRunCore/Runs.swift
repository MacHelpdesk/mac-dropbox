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
///
/// Returns nil, without running `body`, when the lock cannot be taken (any failure other than
/// an interrupted call): nothing that belongs under the lock is done without it.
@discardableResult
public func withRunLock<T>(_ run: Run, _ body: () -> T) -> T? {
    while flock(run.dir.fd, LOCK_EX) != 0 {
        if errno != EINTR { return nil }
    }
    defer { flock(run.dir.fd, LOCK_UN) }
    return body()
}

/// What taking the run lock within a time gave.
public enum Locked<T> {
    case done(T)
    case failed               // the lock could not be taken at all
    case busy                 // another holder kept it for the whole wait
    case interrupted(Int32)   // a handled signal arrived while waiting
}

/// Runs `body` under the run lock, trying for it every 50 ms for at most `waitMillis` and
/// looking for a handled signal between tries: a holder that keeps the lock cannot make the
/// caller wait without end, and a signal ends the wait.
public func withRunLock<T>(_ run: Run, waitMillis: Int, _ body: () -> T) -> Locked<T> {
    lockRunTimed(run, waitMillis: waitMillis, beforeSleep: {}, body)
}

/// withRunLock with a point for tests: `beforeSleep` runs after a try that failed, when the
/// limit has not passed, right before the sleep that precedes the next try.
func lockRunTimed<T>(_ run: Run, waitMillis: Int, beforeSleep: () -> Void, _ body: () -> T) -> Locked<T> {
    // The limit is measured on the clock, not counted in sleeps.
    let start = monotonicNanos()
    let limit = UInt64(waitMillis) * 1_000_000
    var waitedOnce = false
    while flock(run.dir.fd, LOCK_EX | LOCK_NB) != 0 {
        if errno != EWOULDBLOCK && errno != EINTR { return .failed }
        if let s = takePendingSignal() { return .interrupted(s) }
        if monotonicNanos() - start >= limit { return .busy }
        beforeSleep()
        sleepMillis(50)
        waitedOnce = true
    }
    // A signal that arrived during the last sleep, just before a try that took the lock, is
    // not lost to that try: the lock is given back and nothing is done under it. This is
    // looked at before the limit, so that an interruption is never reported as a busy lock.
    if let s = takePendingSignal() {
        flock(run.dir.fd, LOCK_UN)
        return .interrupted(s)
    }
    // A try that took the lock only after the limit had passed (this process was not run
    // for a while) is still past the limit: the lock is given back.
    if waitedOnce && monotonicNanos() - start >= limit {
        flock(run.dir.fd, LOCK_UN)
        return .busy
    }
    defer { flock(run.dir.fd, LOCK_UN) }
    return .done(body())
}

/// How long result and cancel wait for the run lock. Its holders keep it only while they
/// read three files or remove a run.
public let runLockWaitMillis = 10_000

/// Claims a run for cancelling and, when the claim is cancel, removes it, both under the
/// run lock. Returns the claim, or nil when the run lock could not be taken (then nothing
/// was written or removed).
@discardableResult
public func cancelAndRemove(_ run: Run) -> Claim? {
    withRunLock(run) {
        let c = makeClaim(run.dir.fd, "cancel")
        if c == .cancel { removeRun(run) }
        return c
    }
}

/// The claim of a run: nothing, a link to exactly `runner` or `cancel`, or anything else.
/// A claim that could not be looked up or read counts as anything else.
public func readClaim(_ dir: Int32) -> Claim { readClaimChecked(dir) ?? .other }

/// The claim of a run, or nil when it could not be looked up or read: what is unknown is
/// told apart from a claim that is there and is neither `runner` nor `cancel`.
public func readClaimChecked(_ dir: Int32) -> Claim? {
    guard let st = lstatAt(dir, "claim") else { return errno == ENOENT ? Claim.none : nil }
    guard isLink(st) else { return .other }
    var buf = [CChar](repeating: 0, count: 64)
    let n = readlinkat(dir, "claim", &buf, buf.count)
    guard n >= 0 else { return nil }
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

/// The names in an open folder, without "." and ".."; nil when it cannot be listed.
private func namesIn(_ fd: Int32) -> [String]? {
    let dupFD = dup(fd)
    guard dupFD >= 0, let dirp = fdopendir(dupFD) else {
        if dupFD >= 0 { close(dupFD) }
        return nil
    }
    defer { closedir(dirp) }
    rewinddir(dirp)
    var names: [String] = []
    while true {
        errno = 0
        guard let ent = readdir(dirp) else {
            if errno != 0 { return nil }
            break
        }
        let n = withUnsafePointer(to: ent.pointee.d_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(ent.pointee.d_namlen) + 1) { String(cString: $0) }
        }
        if n != "." && n != ".." { names.append(n) }
    }
    return names
}

/// The three files that are a finished run's result. They are removed after everything
/// else of the run, so that a removal that fails before them leaves a result to read again.
let resultFiles: Set<String> = ["output", "messages", "exit_code"]

/// The file flags that stop an entry from being unlinked.
private let undeletable = UInt32(UF_IMMUTABLE | UF_APPEND | SF_IMMUTABLE | SF_APPEND)
private func canGo(_ st: stat) -> Bool { st.st_flags & undeletable == 0 }

/// Removes a run's own entries, then the claim, then the marker, then the folder, all by
/// descriptor. Everything is looked at before anything is removed: when the folder holds a
/// name that is not the run's, when one of the run's names is taken by something of another
/// kind (a link where a file belongs, a claim that is not a link), when a name cannot be
/// looked up, or when an entry carries a flag that forbids removing it, nothing is removed
/// and the run stays as it was, found by its id and with its claim. When removing fails
/// later all the same, the claim and the marker are kept; a claim that was already removed
/// when the marker cannot go is put back, so a cancelled run is never left without its
/// claim. Returns false when something is left.
@discardableResult
public func removeRun(_ run: Run) -> Bool {
    let d = run.dir.fd
    func kept(_ why: String) -> Bool {
        warn("\(why); nothing of the run was removed: \(run.path)")
        return false
    }
    // 1. Look at everything.
    guard let dst = fstatOf(d), canGo(dst) else { return kept("the run folder cannot be checked or carries a flag that forbids changing it") }
    guard let pst = fstatOf(run.runs.fd.fd), canGo(pst) else { return kept("the runs folder cannot be checked or carries a flag that forbids removing a run from it") }
    guard let names = namesIn(d) else { return kept("the run folder cannot be listed") }
    let known = Set(runFiles + runDirs + ["claim", runMarker])
    for n in names where !known.contains(n) {
        return kept("the run folder holds an entry that is not the run's")
    }
    var files: [String] = []
    var dirs: [(String, FD, [String])] = []
    for f in runFiles {
        switch lookupAt(d, f) {
        case .absent: continue
        case .failed: return kept("cannot check \(f)")
        case .found(let st):
            guard isReg(st) else { return kept("\(f) is not a regular file") }
            guard canGo(st) else { return kept("\(f) carries a flag that forbids removing it") }
            files.append(f)
        }
    }
    for f in runDirs {
        switch lookupAt(d, f) {
        case .absent: continue
        case .failed: return kept("cannot check \(f)")
        case .found(let st):
            guard isDir(st), canGo(st) else { return kept("\(f) is not a folder that can be removed") }
            let fd = openat(d, f, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { return kept("cannot open \(f)") }
            let h = FD(fd)
            guard let inner = namesIn(h.fd) else { return kept("cannot list \(f)") }
            for n in inner {
                guard case .found(let ist) = lookupAt(h.fd, n), isReg(ist), canGo(ist) else {
                    return kept("\(f) holds an entry that is not a regular file that can be removed")
                }
            }
            dirs.append((f, h, inner))
        }
    }
    var claimTarget: String? = nil
    switch lookupAt(d, "claim") {
    case .absent: break
    case .failed: return kept("cannot check the claim")
    case .found(let st):
        guard isLink(st), canGo(st) else { return kept("the claim is not a link that can be removed") }
        switch readClaim(d) {
        case .runner: claimTarget = "runner"
        case .cancel: claimTarget = "cancel"
        default: return kept("the claim is neither runner nor cancel")
        }
    }
    var hasMarker = false
    switch lookupAt(d, runMarker) {
    case .absent: break
    case .failed: return kept("cannot check the marker")
    case .found(let st):
        guard isReg(st), canGo(st) else { return kept("the marker is not a regular file that can be removed") }
        hasMarker = true
    }
    // 2. Remove the run's entries, the three result files last: a failure before them
    // leaves the result, the claim and the marker, so the run can be read again by its id.
    var left = false
    for f in files where !resultFiles.contains(f) && unlinkat(d, f, 0) != 0 {
        warn("could not remove \(run.path)/\(f)")
        left = true
    }
    for (f, h, inner) in dirs {
        var ok = true
        for n in inner where unlinkat(h.fd, n, 0) != 0 { ok = false }
        if !ok || unlinkat(d, f, AT_REMOVEDIR) != 0 {
            warn("could not remove \(run.path)/\(f)")
            left = true
        }
    }
    if left {
        warn("the run folder was not fully removed; its result, claim and marker are kept: \(run.path)")
        return false
    }
    // The exit status goes last of the three: while it is there the run still reads as
    // finished, and what is missing is said.
    for f in ["messages", "output", "exit_code"] where files.contains(f) && unlinkat(d, f, 0) != 0 {
        warn("could not remove \(run.path)/\(f); the claim and marker are kept")
        return false
    }
    // 3. The marker, then the claim, then the folder. In this order a run is never left
    // with a marker and without its claim, which is the one state a runner arriving late
    // could claim: a marker that cannot go leaves the claim in place, and a claim that
    // cannot go is left in a folder without a marker, which no runner starts from.
    if hasMarker, unlinkat(d, runMarker, 0) != 0 {
        warn("could not remove \(run.path)/\(runMarker); the claim is kept")
        return false
    }
    if claimTarget != nil, unlinkat(d, "claim", 0) != 0 {
        warn("could not remove \(run.path)/claim; the folder is left with it and without a marker: no runner starts from it")
        return false
    }
    if unlinkat(run.runs.fd.fd, run.id, AT_REMOVEDIR) != 0 {
        warn("the run folder could not be removed and was left in place, empty: \(run.path)")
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
