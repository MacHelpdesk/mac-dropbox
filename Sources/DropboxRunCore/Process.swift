import Darwin

/// The signals a subcommand handles itself: blocked from its start and looked for at fixed
/// points, so that a signal can never land between two steps that belong together.
public let handledSignals: [Int32] = [SIGINT, SIGTERM, SIGHUP]

/// Blocks the handled signals and ignores SIGPIPE, so every write is checked instead. With
/// `resetIgnored`, a handled signal that was ignored when this process started (as a shell
/// does for a command it starts in the background) is set back to its default: an ignored
/// signal never becomes pending, and the runner must still pass it on to the download.
public func blockHandledSignals(resetIgnored: Bool = false) {
    var set = sigset_t()
    sigemptyset(&set)
    for s in handledSignals { sigaddset(&set, s) }
    sigprocmask(SIG_BLOCK, &set, nil)
    if resetIgnored { for s in handledSignals { signal(s, SIG_DFL) } }
    sigprocmask(SIG_BLOCK, &set, nil)
    signal(SIGPIPE, SIG_IGN)
}

/// Lets the handled signals through again, with their default action: for a subcommand
/// that never looks for them (`pace`), so that TERM ends it as it would any short command.
public func unblockHandledSignals() {
    var set = sigset_t()
    sigemptyset(&set)
    for s in handledSignals { sigaddset(&set, s) }
    sigprocmask(SIG_UNBLOCK, &set, nil)
}

/// A handled signal that is pending, taken off the pending set; nil when there is none.
public func takePendingSignal() -> Int32? {
    var pending = sigset_t()
    sigpending(&pending)
    for s in handledSignals where sigismember(&pending, s) == 1 {
        var one = sigset_t()
        sigemptyset(&one)
        sigaddset(&one, s)
        var got: Int32 = 0
        sigwait(&one, &got)
        return s
    }
    return nil
}

/// Whether a handled signal is pending, without taking it: the caller's own way out takes it.
public func takePendingSignalPeek() -> Bool {
    var pending = sigset_t()
    sigpending(&pending)
    return handledSignals.contains { sigismember(&pending, $0) == 1 }
}

/// What a child is started with. Nil for a standard stream means /dev/null.
struct SpawnSpec {
    var path: String
    var argv: [String]
    var searchPath = false
    var env: [String: String]? = nil
    var cwd: String? = nil
    var stdin: Int32? = nil
    var stdout: Int32? = nil
    var stderr: Int32? = nil
    /// Descriptors kept open in the child besides the three standard ones.
    var inherit: [Int32] = []
    /// Descriptors given to the child under another number: (source, number in the child).
    var moves: [(Int32, Int32)] = []
    var newProcessGroup = false
}

/// Starts a child with posix_spawn: default dispositions and an empty signal mask, every
/// descriptor closed except the three standard ones and `inherit`.
func spawn(_ s: SpawnSpec) throws -> pid_t {
    // Every setup call is checked: a child started without one of them (its own process
    // group, the lock descriptor) would run without what this tool promises.
    func check(_ rc: Int32, _ what: String) throws {
        if rc != 0 { throw ToolError(1, "could not prepare \(s.path) (\(what)): \(errnoText(rc))") }
    }
    var attr: posix_spawnattr_t? = nil
    try check(posix_spawnattr_init(&attr), "attributes")
    defer { posix_spawnattr_destroy(&attr) }
    var flags = Int32(POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_CLOEXEC_DEFAULT)
    if s.newProcessGroup {
        flags |= Int32(POSIX_SPAWN_SETPGROUP)
        try check(posix_spawnattr_setpgroup(&attr, 0), "process group")
    }
    try check(posix_spawnattr_setflags(&attr, Int16(flags)), "flags")
    var empty = sigset_t()
    sigemptyset(&empty)
    try check(posix_spawnattr_setsigmask(&attr, &empty), "signal mask")
    var defaults = sigset_t()
    sigemptyset(&defaults)
    for sig in [SIGINT, SIGTERM, SIGHUP, SIGPIPE, SIGQUIT] { sigaddset(&defaults, sig) }
    try check(posix_spawnattr_setsigdefault(&attr, &defaults), "signal defaults")

    var actions: posix_spawn_file_actions_t? = nil
    try check(posix_spawn_file_actions_init(&actions), "file actions")
    defer { posix_spawn_file_actions_destroy(&actions) }
    for (target, src) in [(Int32(0), s.stdin), (1, s.stdout), (2, s.stderr)] {
        if let src, src == target {
            try check(posix_spawn_file_actions_addinherit_np(&actions, src), "standard stream")
        } else if let src {
            try check(posix_spawn_file_actions_adddup2(&actions, src, target), "standard stream")
        } else {
            try check(posix_spawn_file_actions_addopen(&actions, target, "/dev/null", target == 0 ? O_RDONLY : O_WRONLY, 0), "standard stream")
        }
    }
    for fd in s.inherit { try check(posix_spawn_file_actions_addinherit_np(&actions, fd), "inherited descriptor") }
    for (src, dst) in s.moves {
        if src == dst {
            try check(posix_spawn_file_actions_addinherit_np(&actions, src), "inherited descriptor")
        } else {
            try check(posix_spawn_file_actions_adddup2(&actions, src, dst), "inherited descriptor")
        }
    }
    if let cwd = s.cwd { try check(posix_spawn_file_actions_addchdir_np(&actions, cwd), "working folder") }

    var envList: [String]
    if let env = s.env {
        envList = env.map { "\($0.key)=\($0.value)" }
    } else {
        envList = currentEnvironment().map { "\($0.key)=\($0.value)" }
    }
    var pid: pid_t = 0
    let rc = withCStrings(s.argv) { argv in
        withCStrings(envList) { envp in
            s.searchPath
                ? posix_spawnp(&pid, s.path, &actions, &attr, argv, envp)
                : posix_spawn(&pid, s.path, &actions, &attr, argv, envp)
        }
    }
    if rc != 0 { throw ToolError(1, "could not start \(s.path): \(errnoText(rc))") }
    return pid
}

/// The environment of this process.
public func currentEnvironment() -> [String: String] {
    var out: [String: String] = [:]
    var p = environ
    while let entry = p.pointee {
        let s = String(cString: entry)
        if let eq = s.firstIndex(of: "=") {
            out[String(s[..<eq])] = String(s[s.index(after: eq)...])
        }
        p += 1
    }
    return out
}

private func withCStrings<R>(_ strings: [String], _ body: ([UnsafeMutablePointer<CChar>?]) -> R) -> R {
    var ptrs: [UnsafeMutablePointer<CChar>?] = strings.map { strdup($0) }
    ptrs.append(nil)
    defer { for p in ptrs where p != nil { free(p) } }
    return body(ptrs)
}

enum WaitOutcome: Equatable {
    case exited(Int32)      // decoded status
    case timedOut
    case signal(Int32)      // a handled signal arrived for this process
}

/// Waits for a child, looking for handled signals every 50 ms. With a timeout it gives up
/// after that many seconds; the child is left running in both of those cases.
func waitChild(_ pid: pid_t, timeout: Int? = nil) -> WaitOutcome {
    let start = monotonicNanos()
    while true {
        var status: Int32 = 0
        let r = waitpid(pid, &status, WNOHANG)
        if r == pid { return .exited(decodeStatus(status)) }
        if r < 0 && errno != EINTR { return .exited(127) }
        if let s = takePendingSignal() { return .signal(s) }
        if let t = timeout, monotonicNanos() - start >= UInt64(t) * 1_000_000_000 { return .timedOut }
        sleepMillis(50)
    }
}

/// Ends a child within a bounded time: TERM, up to two seconds, KILL, up to two seconds.
/// Returns true when it is gone (and reaped).
func stopChild(_ pid: pid_t) -> Bool {
    kill(pid, SIGTERM)
    for sig in [SIGKILL, 0] {
        for _ in 0..<40 {
            var status: Int32 = 0
            if waitpid(pid, &status, WNOHANG) == pid { return true }
            sleepMillis(50)
        }
        if sig == SIGKILL { kill(pid, SIGKILL) }
    }
    return false
}

/// Ends a child that leads its own process group, and the group with it, within a bounded
/// time: TERM to the group, up to two seconds, KILL to the group, up to two seconds. The
/// group is signalled as well as the child, so what the child started (a `find` of a scan)
/// does not go on after it. Returns true when the child is gone (and reaped).
func stopGroup(_ pid: pid_t) -> Bool {
    kill(-pid, SIGTERM)
    kill(pid, SIGTERM)
    var reaped = false
    for sig in [SIGKILL, 0] {
        for _ in 0..<40 where !reaped {
            var status: Int32 = 0
            if waitpid(pid, &status, WNOHANG) == pid { reaped = true }
            else { sleepMillis(50) }
        }
        if reaped { break }
        if sig == SIGKILL { kill(-pid, SIGKILL); kill(pid, SIGKILL) }
    }
    // The leader is gone; whatever of its group is left gets KILL, which cannot be held off.
    kill(-pid, SIGKILL)
    return reaped
}
