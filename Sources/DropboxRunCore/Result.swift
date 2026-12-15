import Darwin

/// The stop reasons `download` prints; any other value is reported as unknown.
let knownStops: Set<String> = ["timeouts", "fast_failures", "fileproviderd_restarted", "read_not_stopped"]

/// The first `stopped=` line of a download's output, mapped to a known reason or `unknown`;
/// nil when there is none. `download` prints it on its own line before any file name, and
/// file names in its output have control characters replaced, so a file name cannot make one.
public func stopReason(in output: [UInt8]) -> String? {
    // Walks the bytes once and looks only at the starts of lines: no copy of the output and
    // no list of its lines is made, however large it is. The value is compared as bytes
    // with the known reasons, so a value of any length is never decoded.
    let key = Array("stopped=".utf8)
    let known = knownStops.map { Array($0.utf8) }
    var start = 0
    let n = output.count
    while start < n {
        var end = start
        while end < n && output[end] != 10 { end += 1 }
        if end - start >= key.count && output[start..<(start + key.count)].elementsEqual(key) {
            let value = output[(start + key.count)..<end]
            for k in known where value.elementsEqual(k) { return String(decoding: k, as: UTF8.self) }
            return "unknown"
        }
        start = end + 1
    }
    return nil
}

/// An exit status file: one or more digits, optionally followed by newlines. The digits are
/// returned as they are written: the status is printed, never used as a number, so it has no
/// limit on its length.
public func parseExitCode(_ bytes: [UInt8]) -> String? {
    var b = bytes[...]
    while b.last == 10 { b = b.dropLast() }
    guard !b.isEmpty, b.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
    return String(decoding: b, as: UTF8.self)
}



/// Looks up `pid` or `exit_code` under the run lock. A runner makes and writes them under
/// that lock (or renames a written file into place), so an empty one was left by a runner
/// that was killed between making the file and writing it: it says nothing, as when the
/// file is not there.
func lookupWritten(_ dir: Int32, _ name: String) -> Lookup {
    let found = lookupAt(dir, name)
    if case .found(let st) = found, isReg(st), st.st_size == 0 { return .absent }
    return found
}

/// `result ID [SECONDS]`.
public func result(_ id: String, wait: Int) -> Int32 {
    // Signals are looked for at fixed points; one that the caller's shell left ignored is
    // set back, so that Ctrl-C ends a wait.
    blockHandledSignals(resetIgnored: true)
    ensureStandardDescriptors()
    let run: Run
    do { run = try locateRun(id) } catch let e as ToolError {
        warn(e.message)
        return e.code
    } catch { return 1 }
    let d = run.dir.fd
    let keep = "; the run folder is kept"
    // Every look at a name tells found, absent and failed apart: a name that could not be
    // looked up is never taken as absent, the run is kept and the exit code is 1.
    func cannotCheck(_ name: String) -> Int32 {
        warn("cannot check \(name) of run \(id)\(keep)")
        return 1
    }
    // Everything under the run lock goes through here: the lock is tried for a bounded
    // time and a signal ends the wait. Returns the value, or the exit code to end with.
    func under<T>(_ body: () -> T) -> (T?, Int32) {
        switch withRunLock(run, waitMillis: runLockWaitMillis, body) {
        case .done(let v): return (v, 0)
        case .failed:
            warn("the run \(id) could not be locked for reading\(keep)")
            return (nil, 1)
        case .busy:
            warn("the run \(id) is locked by another terminal-result or terminal-cancel\(keep); ask again")
            return (nil, 1)
        case .interrupted(let s): return (nil, 128 + s)
        }
    }
    // The exit status, the claim, the process id and the folder are looked at together,
    // under the run lock that removal takes: a run that another result is removing is never
    // seen half removed and reported as unfinished or interrupted.
    struct Seen {
        let exit: Lookup
        let claim: Claim?
        let pid: Lookup
        let pidBytes: [UInt8]?
        let folder: Lookup
    }
    func look() -> (Seen?, Int32) {
        under { Seen(exit: lookupWritten(d, "exit_code"), claim: readClaimChecked(d),
                     pid: lookupWritten(d, "pid"), pidBytes: readFileAt(d, "pid", limit: 32),
                     folder: lookupAt(run.runs.fd.fd, run.id)) }
    }
    enum Step { case finished, unfinished(Claim), end(Int32) }
    // What one look says. `waited` only chooses the wording for a run that is gone.
    func judge(_ s: Seen, waited: Int) -> Step {
        switch s.folder {
        case .found: break
        case .absent:
            warn(waited > 0 ? "run \(id) was removed while waiting for it"
                 : "run \(id) was removed by another result or a cancel while this one was reading it")
            return .end(1)
        case .failed: return .end(cannotCheck("the folder"))
        }
        guard let claim = s.claim else { return .end(cannotCheck("the claim")) }
        switch s.exit {
        case .found: return .finished
        case .failed: return .end(cannotCheck("the exit status"))
        case .absent: break
        }
        // A runner writes its claim and its process id in one step under the run lock, and
        // only removal takes the process id away. A runner's claim without a process id and
        // without a result is therefore not a run in progress.
        if claim == .runner {
            switch s.pid {
            case .found: break
            case .failed: return .end(cannotCheck("the process id"))
            case .absent:
                warn("run \(id) has a runner's claim but no process id and no result: nothing is running it. Either its process id could not be written, or it finished and its removal was not completed; terminal-cancel removes what is left")
                return .end(1)
            }
        }
        return .unfinished(claim)
    }
    var waited = 0
    var done = false
    var claim = Claim.none
    // The process id as it was read under the lock in the last look: read later, outside the
    // lock, it could be missing because another result had removed the run meanwhile.
    var pidBytes: [UInt8]? = nil
    waiting: while true {
        let (seen, rc) = look()
        guard let s = seen else { return rc }
        pidBytes = s.pidBytes
        switch judge(s, waited: waited) {
        case .finished: done = true; break waiting
        case .end(let code): return code
        case .unfinished(let c): claim = c
        }
        if waited >= wait || claim == .cancel { break }
        // One second, looking for a signal every 100 ms.
        for _ in 0..<10 {
            if let s = takePendingSignal() { return 128 + s }
            sleepMillis(100)
        }
        waited += 1
    }
    if let s = takePendingSignal() { return 128 + s }
    // First whether the runner is gone, then one more look under the lock. A runner
    // publishes its exit status before it ends, so what is seen after it was gone is final:
    // a result (it finished), no run (another result took it), no claim (it gave the run
    // back without starting a download), or none of these (it was interrupted). In the other
    // order a runner that finished in between would be reported as interrupted. Only "no such
    // process" means gone: a probe that is denied (EPERM, in a sandbox for one) says nothing.
    var gone = false
    if !done, claim == .runner, let p = pidBytes, let pid = parsePID(p),
       kill(pid, 0) != 0, errno == ESRCH {
        let (seen, rc) = look()
        guard let s = seen else { return rc }
        switch judge(s, waited: waited) {
        case .finished: done = true
        case .end(let code): return code
        case .unfinished(let c):
            claim = c
            gone = c == .runner
        }
    }
    if !done {
        var text = ""
        switch claim {
        case .runner: text = gone ? "started=yes\ninterrupted=yes\n" : "started=yes\n"
        case .cancel: text = "started=no\ncancelled=yes\n"
        default: text = "started=no\n"
        }
        text += "finished=no\n"
        // The note goes out with signals let through as well: a full pipe can hold stderr as
        // it can hold standard output.
        let printed = printInterruptibly {
            guard writeAll(1, Array(text.utf8)) else {
                warn("could not write the result of run \(id)\(keep)")
                return false
            }
            if gone {
                warn("the runner of run \(id) is no longer running; the system releases the lock when the reads it started end")
            }
            return true
        }
        return printed ? 0 : 1
    }
    // The three files of a finished run are read under the run lock, the lock removal takes:
    // another result of the same run cannot remove one of them between two of these reads.
    enum Snapshot {
        case ok(String, [UInt8], [UInt8])
        case bad(String)
    }
    let (snapped, snapRC): (Snapshot?, Int32) = under { () -> Snapshot in
        switch lookupAt(d, "exit_code") {
        case .failed: return .bad("cannot check the exit status of run \(id)")
        case .absent: return .bad("run \(id) was removed by another result while this one was reading it")
        case .found(let st):
            guard isReg(st) else { return .bad("the exit status of run \(id) is not a regular file") }
        }
        guard let codeBytes = readFileAt(d, "exit_code", limit: Int.max) else {
            return .bad("cannot read the exit status of run \(id)")
        }
        guard let code = parseExitCode(codeBytes) else {
            return .bad("the exit status of run \(id) is not a number")
        }
        let output: [UInt8]
        switch lookupAt(d, "output") {
        case .failed: return .bad("cannot check the output of run \(id)")
        case .absent: return .bad("the output of run \(id) is missing")
        case .found(let ost):
            guard isReg(ost), let o = readFileAt(d, "output", limit: Int.max) else {
                return .bad("the output of run \(id) is not a regular file or cannot be read")
            }
            output = o
        }
        var messages: [UInt8] = []
        switch lookupAt(d, "messages") {
        case .failed: return .bad("cannot check the messages of run \(id)")
        case .absent: break
        case .found(let mst):
            guard isReg(mst), let m = readFileAt(d, "messages", limit: Int.max) else {
                return .bad("the messages of run \(id) are not a regular file or cannot be read")
            }
            messages = m
        }
        return .ok(code, output, messages)
    }
    let code: String, output: [UInt8], messages: [UInt8]
    switch snapped {
    case nil:
        return snapRC
    case .bad(let why)?:
        warn(why + keep)
        return 1
    case .ok(let c, let o, let m)?:
        (code, output, messages) = (c, o, m)
    }
    // Both files were read to their end before anything is printed. They are written piece
    // by piece: joining them would hold every byte of a large result twice.
    var head = "started=yes\nfinished=yes\nexit_code=\(code)\n"
    if let s = stopReason(in: output) { head += "stopped=\(s)\n" }
    head += "--- download output ---\n"
    var tail = "--- download messages ---\n"
    if !output.isEmpty && output.last != 10 { tail = "\n" + tail }
    // A signal ends the process anywhere in here. The run is not touched until everything
    // has been written, so it can be read again.
    let printed = printInterruptibly {
        if writeAll(1, Array(head.utf8)) && writeAll(1, output)
            && writeAll(1, Array(tail.utf8)) && writeAll(1, messages) { return true }
        warn("could not write the result of run \(id)\(keep)")
        return false
    }
    guard printed else { return 1 }
    // The result is printed; a removal that cannot take the lock in time leaves the run,
    // which can be read again.
    if case .done = withRunLock(run, waitMillis: runLockWaitMillis, { removeRun(run) }) {} else {
        warn("the run folder could not be locked for removal and was left in place: \(run.path)")
    }
    return 0
}

/// `cancel ID`.
public func cancel(_ id: String) -> Int32 {
    // Blocked for the whole of it: a cancel is short and is never left half done.
    blockHandledSignals(resetIgnored: true)
    ensureStandardDescriptors()
    let run: Run
    do { run = try locateRun(id) } catch let e as ToolError {
        warn(e.message)
        return e.code
    } catch { return 1 }
    // A signal that arrived before anything was changed ends the cancel without a change:
    // before the lock is waited for, while it is waited for, and once it is held.
    if let s = takePendingSignal() {
        warn("interrupted; nothing was changed")
        return 128 + s
    }
    enum Outcome { case interrupted, leftover(Bool), claim(Claim) }
    let d = run.dir.fd
    let locked = withRunLock(run, waitMillis: runLockWaitMillis) { () -> Outcome in
        if takePendingSignalPeek() { return .interrupted }
        // A runner's claim without a process id and without a result is not a run in
        // progress (see result): what is left of it is removed.
        if readClaimChecked(d) == .runner, case .absent = lookupWritten(d, "pid"),
           case .absent = lookupWritten(d, "exit_code") {
            return .leftover(removeRun(run))
        }
        let c = makeClaim(d, "cancel")
        if c == .cancel { removeRun(run) }
        return .claim(c)
    }
    let claim: Claim
    switch locked {
    case .failed:
        warn("the run \(id) could not be locked; nothing was changed")
        return 1
    case .busy:
        warn("the run \(id) is locked by another terminal-result or terminal-cancel; nothing was changed, ask again")
        return 1
    case .interrupted(let s):
        warn("interrupted; nothing was changed")
        return 128 + s
    case .done(.interrupted):
        warn("interrupted; nothing was changed")
        return 128 + (takePendingSignal() ?? SIGTERM)
    case .done(.leftover(let removed)):
        warn(removed
             ? "run \(id) had a runner's claim but no process id and no result: nothing was running it; what was left of it was removed"
             : "run \(id) has a runner's claim but no process id and no result: nothing is running it, and what is left of it could not be removed")
        return 1
    case .done(.claim(let c)):
        claim = c
    }
    switch claim {
    case .cancel:
        return writeAll(1, Array("cancelled=yes\n".utf8)) ? 0 : 1
    case .runner:
        return writeAll(1, Array("cancelled=no\nstarted=yes\n".utf8)) ? 0 : 1
    default:
        warn("the run \(id) has a claim that is not runner or cancel; nothing was changed")
        return 1
    }
}
