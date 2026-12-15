import Darwin
import MachO

/// The AppleScript `launch` sends on standard input. It never contains a path: the copied
/// tool and the run folder are items 1 and 2 of argv and reach the shell through
/// `quoted form of`.
public let launchAppleScript = """
on run argv
\ttell application "Terminal"
\t\tdo script quoted form of (item 1 of argv) & " run " & quoted form of (item 2 of argv) & "; exit"
\tend tell
end run

"""

public struct LaunchOptions {
    public var script: String
    public var iopolicy: String
    public var pause: Int
    public var osaWait: Int
    public var path: [UInt8]
}

/// The path of this executable, resolved.
func selfExecutable() -> String? {
    var size: UInt32 = 0
    _NSGetExecutablePath(nil, &size)
    var buf = [CChar](repeating: 0, count: Int(size) + 1)
    guard _NSGetExecutablePath(&buf, &size) == 0, let real = realpath(buf, nil) else { return nil }
    defer { free(real) }
    return String(cString: real)
}

/// Copies a file into the run folder with a mode.
func copyInto(_ run: Run, from source: String, as name: String, mode: mode_t) -> Bool {
    let fd = open(source, O_RDONLY | O_CLOEXEC)
    guard fd >= 0 else { return false }
    let h = FD(fd)
    guard let st = fstatOf(h.fd), isReg(st), let bytes = readAll(h.fd, limit: 256 << 20) else { return false }
    return createFileAt(run.dir.fd, name, bytes, mode: mode)
}

/// Prints the run id. When it cannot be written the id goes to stderr and the exit code
/// is 1: the run may start, so this is not a case for the Finder step.
func printRunID(_ id: String) -> Int32? {
    if writeAll(1, Array("run_id=\(id)\n".utf8)) { return nil }
    warn("could not print the run id; the run may start: run_id=\(id)")
    return 1
}

/// `launch`: everything `download-via-terminal` does after its PATH was checked.
public func launch(_ o: LaunchOptions) -> Int32 {
    // dropbox-fix.sh starts launch in the background so that it can pass signals on, and a
    // shell starts background commands with SIGINT ignored: set it back so it can be handled.
    blockHandledSignals(resetIgnored: true)
    ensureStandardDescriptors()
    let runs: OpenFolder
    let heldAtStart: String?
    do {
        runs = try openRunsFolder(create: true)
        heldAtStart = try lockHeldMessage(runs)
    } catch let e as ToolError {
        if let s = takePendingSignal() { return 128 + s }
        warn(e.message)
        return e.code
    } catch { return 1 }
    // A signal that is already waiting decides the exit code before anything else does.
    if let s = takePendingSignal() { return 128 + s }
    if let held = heldAtStart {
        warn(held)
        return 9
    }

    let run: Run
    do { run = try createRun(in: runs) } catch let e as ToolError {
        warn(e.message)
        return e.code
    } catch { return 1 }
    // From here until Terminal is asked, every way out removes the run.
    // A signal that is waiting decides the exit code on every one of these ways out.
    func giveUp(_ code: Int32, _ message: String? = nil) -> Int32 {
        let removed = removeUnderLock(run)
        if let s = takePendingSignal() {
            warn(interruptedText(removed))
            return 128 + s
        }
        // A code above 128 is an interruption already taken by the caller: what is said
        // about the run is what happened to it.
        if code > 128 { warn(interruptedText(removed)) } else if let message { warn(message) }
        return code
    }
    guard let me = selfExecutable() else { return giveUp(1, "cannot find the dropbox-run executable to copy; Terminal was not asked") }
    guard createFileAt(run.dir.fd, runMarker, [], mode: 0o400),
          copyInto(run, from: o.script, as: "dropbox-fix.sh", mode: 0o400),
          copyInto(run, from: o.iopolicy, as: "iopolicy.js", mode: 0o400),
          copyInto(run, from: me, as: "dropbox-run", mode: 0o500)
    else { return giveUp(1, "could not write the run folder \(run.path); Terminal was not asked") }
    if let s = takePendingSignal() { return giveUp(128 + s) }

    // A copy taken while the plugin was being rewritten may be cut short.
    do {
        let pid = try spawn(SpawnSpec(path: "/bin/bash", argv: ["bash", "-n", run.path + "/dropbox-fix.sh"]))
        let parsed = waitChild(pid)
        // A signal that arrived while the check was ending is handled before its result.
        if case .exited = parsed, let s = takePendingSignal() {
            return giveUp(128 + s)
        }
        switch parsed {
        case .exited(0): break
        case .exited:
            return giveUp(1, "the copy of dropbox-fix.sh does not parse (was the plugin being updated?); Terminal was not asked")
        case .signal(let s):
            _ = stopChild(pid)
            return giveUp(128 + s)
        case .timedOut: return giveUp(1)
        }
    } catch let e as ToolError { return giveUp(1, e.message) } catch { return giveUp(1) }

    // The scan and the free-space check, run by the copy inside the run folder, so that the
    // scan's lists stay there.
    switch preflight(run, o) {
    case .proceed: break
    case .nothingOnline:
        let removed = removeUnderLock(run)
        if let s = takePendingSignal() {
            warn(interruptedText(removed))
            return 128 + s
        }
        return writeAll(1, Array("online_only=0\n".utf8)) ? 0 : 1
    case .stop(let code, let message): return giveUp(code, message)
    }

    // The run folder's path is put into the command Terminal runs, quoted for a POSIX shell.
    // Terminal runs it with the user's own shell, and not every shell leaves everything
    // inside single quotes alone (fish reads a backslash, an interactive tcsh an exclamation
    // mark): a path with one of these, or with a control character, is not handed over.
    // Checked here, when there is something to hand over.
    if !shellNeutral(run.path) {
        return giveUp(1, "the home folder's path holds a backslash, an exclamation mark or a control character, which the shell Terminal uses may read differently; Terminal was not asked")
    }

    var pathFile = o.path
    pathFile.append(0)
    guard createFileAt(run.dir.fd, "path", pathFile, mode: 0o400),
          createFileAt(run.dir.fd, "pause", Array("\(o.pause)\n".utf8), mode: 0o400)
    else { return giveUp(1, "could not write the run folder \(run.path); Terminal was not asked") }

    // The lock may have been taken while this run was being prepared.
    do {
        if let held = try lockHeldMessage(runs) { return giveUp(9, held) }
    } catch let e as ToolError { return giveUp(e.code, e.message) } catch { return giveUp(1) }
    if let s = takePendingSignal() { return giveUp(128 + s) }
    return askTerminal(run, o)
}

/// osascript by its full path: a folder on PATH that another account can write to has no
/// say in what asks Terminal. DROPBOX_FIX_OSASCRIPT, set by the same user, replaces it in
/// tests, as it does for the hooks.
func osascriptPath() -> String {
    if let p = getenv("DROPBOX_FIX_OSASCRIPT").map({ String(cString: $0) }), p.hasPrefix("/") { return p }
    return "/usr/bin/osascript"
}

/// Whether every common shell reads a path inside single quotes as it is written.
func shellNeutral(_ path: String) -> Bool {
    !path.utf8.contains { $0 == 0x5C || $0 == 0x21 || $0 < 0x20 || $0 == 0x7F }
}

/// Removes a run under its run lock; says so when the lock cannot be taken (the run stays).
@discardableResult
func removeUnderLock(_ run: Run) -> Bool {
    guard let removed = withRunLock(run, { removeRun(run) }) else {
        warn("the run folder could not be locked for removal and was left in place: \(run.path)")
        return false
    }
    return removed
}

/// What an interrupted launch says: Terminal was not asked either way, and the run folder
/// is reported as removed only when it was.
func interruptedText(_ removed: Bool) -> String {
    removed ? "interrupted; the run was removed"
        : "interrupted; Terminal was not asked, and the run folder could not be removed (see above)"
}

/// Sends a script to a child through a pipe. This process closes its own copy of the read
/// end first: while it is open, a write succeeds even when the child has already closed its
/// standard input, and a script nobody can read would count as sent. Both ends are closed
/// when this returns. A write that succeeds says the script is in the pipe, not that the
/// child read it.
func handScript(_ bytes: [UInt8], readEnd: inout FD?, writeEnd: inout FD?) -> Bool {
    readEnd = nil
    let ok = writeEnd.map { writeAll($0.fd, bytes) } ?? false
    writeEnd = nil
    return ok
}

enum PreflightResult: Equatable {
    case proceed
    case nothingOnline
    case stop(Int32, String?)
}

func preflight(_ run: Run, _ o: LaunchOptions) -> PreflightResult {
    var pipeFDs: [Int32] = [0, 0]
    guard pipe(&pipeFDs) == 0 else { return .stop(1, "cannot create a pipe") }
    let readEnd = FD(pipeFDs[0])
    var writeEnd: FD? = FD(pipeFDs[1])
    _ = fcntl(readEnd.fd, F_SETFD, FD_CLOEXEC)
    _ = fcntl(writeEnd!.fd, F_SETFD, FD_CLOEXEC)
    var env = currentEnvironment()
    env["DROPBOX_FIX_RUN_DIR"] = run.path
    let pathString = String(decoding: o.path, as: UTF8.self)
    // A path that is not valid UTF-8 cannot be passed through argv as a String unchanged.
    guard Array(pathString.utf8) == o.path else { return .stop(1, "the path is not valid UTF-8; Terminal was not asked") }
    let pid: pid_t
    do {
        pid = try spawn(SpawnSpec(path: "/bin/bash", argv: ["bash", "./dropbox-fix.sh", "preflight", pathString],
                                  env: env, cwd: run.path, stdout: writeEnd!.fd, stderr: 2,
                                  newProcessGroup: true))
    } catch let e as ToolError { return .stop(1, e.message) } catch { return .stop(1, nil) }
    // The scan runs in its own process group, so that stopping it stops what it started
    // (find, stat) as well, within a bounded time.
    writeEnd = nil
    _ = fcntl(readEnd.fd, F_SETFL, O_NONBLOCK)
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 4096)
    var status: Int32? = nil
    // More than this is not the one line the scan prints: the group is stopped at once and
    // nothing more is read from it, here and after the scan has ended.
    let limit = 4096
    func tooMuch() -> PreflightResult {
        _ = stopGroup(pid)
        if let s = takePendingSignal() { return .stop(128 + s, "interrupted; the run was removed") }
        return .stop(1, "the scan printed more than expected; Terminal was not asked")
    }
    while status == nil {
        let n = buf.withUnsafeMutableBytes { read(readEnd.fd, $0.baseAddress!, $0.count) }
        if n > 0 { out.append(contentsOf: buf[0..<n]); if out.count > limit { return tooMuch() } ; continue }
        var st: Int32 = 0
        if waitpid(pid, &st, WNOHANG) == pid { status = decodeStatus(st); break }
        if let s = takePendingSignal() {
            _ = stopGroup(pid)
            return .stop(128 + s, "interrupted; the run was removed")
        }
        sleepMillis(50)
    }
    while true {
        let n = buf.withUnsafeMutableBytes { read(readEnd.fd, $0.baseAddress!, $0.count) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
        if out.count > limit { return tooMuch() }
    }
    guard let code = status else { return tooMuch() }
    // A signal that arrived while the scan was ending is handled, not lost. The scan's
    // leader is gone by now; whatever it started and left in its group is ended with it.
    if let s = takePendingSignal() {
        kill(-pid, SIGKILL)
        return .stop(128 + s, "interrupted; the run was removed")
    }
    if code != 0 { return .stop(code, nil) }
    let text = String(decoding: out, as: UTF8.self)
    if text == "online_only=0\n" { return .nothingOnline }
    if text.hasPrefix("online_only="), text.hasSuffix("\n"),
       let n = Int(text.dropFirst("online_only=".count).dropLast()), n > 0 {
        return .proceed
    }
    return .stop(1, "the scan did not report how many files are online-only; Terminal was not asked")
}

/// Asks Terminal to run `<run>/dropbox-run run <run>` and handles what comes back.
func askTerminal(_ run: Run, _ o: LaunchOptions) -> Int32 {
    // Until osascript is started, a way out removes the run; a signal that is waiting wins.
    func notAsked(_ code: Int32, _ message: String?) -> Int32 {
        let removed = removeUnderLock(run)
        if let s = takePendingSignal() {
            warn(interruptedText(removed))
            return 128 + s
        }
        if let message { warn(message) }
        return code
    }
    var pipeFDs: [Int32] = [0, 0]
    guard pipe(&pipeFDs) == 0 else { return notAsked(1, "cannot create a pipe; Terminal was not asked") }
    var readEnd: FD? = FD(pipeFDs[0])
    var writeEnd: FD? = FD(pipeFDs[1])
    _ = fcntl(readEnd!.fd, F_SETFD, FD_CLOEXEC)
    _ = fcntl(writeEnd!.fd, F_SETFD, FD_CLOEXEC)
    let errFD = openat(run.dir.fd, "osa.err", O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard errFD >= 0 else { return notAsked(1, "could not write the run folder \(run.path); Terminal was not asked") }
    let osaErr = FD(errFD)
    // The last look for a signal before the Apple event can leave.
    if takePendingSignalPeek() { return notAsked(1, nil) }
    let pid: pid_t
    do {
        pid = try spawn(SpawnSpec(path: osascriptPath(), argv: ["osascript", "-", run.path + "/dropbox-run", run.path],
                                  stdin: readEnd!.fd, stderr: osaErr.fd))
    } catch let e as ToolError {
        return notAsked(6, "\(e.message); Terminal was not asked")
    } catch { return notAsked(6, nil) }
    // From here the Apple event may be on its way: the run is cancelled when it can be,
    // and its id is printed otherwise.
    // A script that did not reach osascript is a failed hand-off even when osascript exits 0.
    // A signal that arrived while osascript was being started: it has no script yet, so
    // stopping it now asks Terminal for nothing.
    if takePendingSignalPeek() {
        readEnd = nil
        writeEnd = nil
        if stopChild(pid) { return notAsked(1, nil) }
    }
    let sent = handScript(Array(launchAppleScript.utf8), readEnd: &readEnd, writeEnd: &writeEnd)
    var outcome = waitChild(pid, timeout: o.osaWait)
    // Only a child that waitChild left running (a signal arrived first) still needs stopping.
    var needsStop = false
    if case .signal = outcome { needsStop = true }
    if case .timedOut = outcome {
        let stopped = stopChild(pid)
        if let s = takePendingSignal() {
            outcome = .signal(s)
        } else {
            warn(stopped
                 ? "osascript did not return within \(o.osaWait)s (an Automation permission prompt may be waiting); stopped it. Terminal may still start the run: check it with terminal-result, cancel it with terminal-cancel"
                 : "osascript did not return within \(o.osaWait)s and could not be stopped. Terminal may still start the run: check it with terminal-result, cancel it with terminal-cancel")
            return printRunID(run.id) ?? 6
        }
    } else if case .exited(let code) = outcome {
        // A signal that arrived while osascript was ending is handled, not lost.
        if let s = takePendingSignal() {
            outcome = .signal(s)
        } else if code == 0 && !sent {
            outcome = .exited(70)
        }
    }
    switch outcome {
    case .timedOut:
        return printRunID(run.id) ?? 6   // handled above
    case .signal(let s):
        // stopChild only on a child that has not been reaped: waitChild returns .signal
        // before reaping, and the other paths above have already reaped or stopped it.
        if needsStop { _ = stopChild(pid) }
        let claim = cancelAndRemove(run)
        if claim == .cancel {
            warn("interrupted while asking Terminal; the run was cancelled")
        } else if claim == nil {
            _ = printRunID(run.id)
            warn("interrupted while asking Terminal; the run could not be locked and was left as it is: read it with terminal-result, cancel it with terminal-cancel")
        } else {
            _ = printRunID(run.id)
            warn("interrupted while asking Terminal; the run may have started: read it with terminal-result")
        }
        return 128 + s
    case .exited(0):
        return printRunID(run.id) ?? 0
    case .exited(let code):
        let text = (readFileAt(run.dir.fd, "osa.err", limit: 1 << 20) ?? []).prefix(300)
        let reason = code == 70 && !sent ? "the script could not be sent to osascript"
            : String(decoding: text.map { $0 == 10 ? 32 : $0 }, as: UTF8.self)
        let locked = cancelAndRemove(run)
        // A signal that arrived while the error was being handled decides the exit code; what
        // was done to the run is said all the same.
        let interrupted = takePendingSignal()
        // The run lock could not be taken: the claim was not looked at and the run is as it was.
        guard let claim = locked else {
            warn("osascript reported an error (exit \(code)): \(reason); the run could not be locked and was left as it is: read it with terminal-result, cancel it with terminal-cancel")
            let printed = printRunID(run.id)
            return interrupted.map { 128 + $0 } ?? printed ?? 6
        }
        switch claim {
        case .cancel:
            warn("osascript could not ask Terminal to run the download (exit \(code)): \(reason); the run was cancelled")
            return interrupted.map { 128 + $0 } ?? 6
        case .runner:
            warn("osascript reported an error (exit \(code)), but the run has already started")
            let printed = printRunID(run.id)
            return interrupted.map { 128 + $0 } ?? printed ?? 0
        default:
            warn("osascript reported an error (exit \(code)) and the run's claim is neither runner nor cancel; check it with terminal-result")
            let printed = printRunID(run.id)
            return interrupted.map { 128 + $0 } ?? printed ?? 6
        }
    }
}
