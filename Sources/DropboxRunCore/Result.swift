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
    func finished() -> Lookup { lookupAt(d, "exit_code") }
    // The exit status and the claim are looked at together, under the run lock that removal
    // takes: a run that another result is removing is never seen half removed (its exit
    // status gone, its claim still there) and reported as unfinished.
    func look() -> (Lookup, Claim?)? { withRunLock(run) { (finished(), readClaimChecked(d)) } }
    func cannotLock() -> Int32 {
        warn("the run \(id) could not be locked for reading\(keep)")
        return 1
    }
    var waited = 0
    var done = false
    var claim = Claim.none
    waiting: while true {
        guard let (fin, cl) = look() else { return cannotLock() }
        switch fin {
        case .found: done = true; break waiting
        case .failed: return cannotCheck("the exit status")
        case .absent: break
        }
        guard let c = cl else { return cannotCheck("the claim") }
        claim = c
        // A run whose folder is gone was removed (by another result, or by a cancel) before
        // this look: there is nothing to report about it.
        switch lookupAt(run.runs.fd.fd, run.id) {
        case .found: break
        case .absent:
            warn(waited > 0 ? "run \(id) was removed while waiting for it"
                 : "run \(id) was removed by another result or a cancel while this one was reading it")
            return 1
        case .failed: return cannotCheck("the folder")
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
    func emit(_ text: String) -> Bool { writeAll(1, Array(text.utf8)) }
    if !done {
        var text = ""
        switch claim {
        case .runner:
            var gone = false
            if let p = readFileAt(d, "pid", limit: 32), let pid = parsePID(p),
               kill(pid, 0) != 0, errno == ESRCH {
                gone = true
            }
            // A runner publishes its exit status and then ends: one that is gone may have
            // finished between the look above and this one. A finished run is reported as
            // finished, never as interrupted.
            if gone {
                switch finished() {
                case .found: done = true
                case .failed: return cannotCheck("the exit status")
                case .absent: break
                }
            }
            if !done {
                text += "started=yes\n"
                if gone {
                    text += "interrupted=yes\n"
                    warn("the runner of run \(id) is no longer running; the system releases the lock when the reads it started end")
                }
            }
        case .cancel: text += "started=no\ncancelled=yes\n"
        default: text += "started=no\n"
        }
        if !done {
            text += "finished=no\n"
            return emit(text) ? 0 : 1
        }
    }
    // The three files of a finished run are read under the run lock, the lock removal takes:
    // another result of the same run cannot remove one of them between two of these reads.
    enum Snapshot {
        case ok(String, [UInt8], [UInt8])
        case bad(String)
    }
    let snap: Snapshot? = withRunLock(run) { () -> Snapshot in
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
    switch snap {
    case nil:
        warn("the run \(id) could not be locked for reading\(keep)")
        return 1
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
    guard writeAll(1, Array(head.utf8)), writeAll(1, output),
          writeAll(1, Array(tail.utf8)), writeAll(1, messages) else {
        warn("could not write the result of run \(id)\(keep)")
        return 1
    }
    if withRunLock(run, { removeRun(run) }) == nil {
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
    guard let claim = cancelAndRemove(run) else {
        warn("the run \(id) could not be locked; nothing was changed")
        return 1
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
