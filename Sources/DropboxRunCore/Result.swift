import Darwin

/// The stop reasons `download` prints; any other value is reported as unknown.
let knownStops: Set<String> = ["timeouts", "fast_failures", "fileproviderd_restarted", "read_not_stopped"]

/// The first `stopped=` line of a download's output, mapped to a known reason or `unknown`;
/// nil when there is none. `download` prints it on its own line before any file name, and
/// file names in its output have control characters replaced, so a file name cannot make one.
public func stopReason(in output: [UInt8]) -> String? {
    // Walks the bytes once and looks only at the starts of lines: no copy of the output and
    // no list of its lines is made, however large it is.
    let key = Array("stopped=".utf8)
    var start = 0
    let n = output.count
    while start < n {
        var end = start
        while end < n && output[end] != 10 { end += 1 }
        if end - start >= key.count && output[start..<(start + key.count)].elementsEqual(key) {
            let v = String(decoding: output[(start + key.count)..<end], as: UTF8.self)
            return knownStops.contains(v) ? v : "unknown"
        }
        start = end + 1
    }
    return nil
}

/// An exit status file: one or more digits, optionally followed by newlines. The digits are
/// returned as they are written: the status is printed, never used as a number, so it has no
/// limit on its length other than that of the file read.
public func parseExitCode(_ bytes: [UInt8]) -> String? {
    var b = bytes[...]
    while b.last == 10 { b = b.dropLast() }
    guard !b.isEmpty, b.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
    return String(decoding: b, as: UTF8.self)
}

/// The largest exit status file that is read: far above any status, small enough to hold.
let exitCodeFileLimit = 4096

/// `result ID [SECONDS]`.
public func result(_ id: String, wait: Int) -> Int32 {
    signal(SIGPIPE, SIG_IGN)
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
    var waited = 0
    var status: stat? = nil
    waiting: while true {
        switch lookupAt(d, "exit_code") {
        case .found(let st): status = st; break waiting
        case .failed: return cannotCheck("the exit status")
        case .absent: break
        }
        if waited >= wait || readClaim(d) == .cancel { break }
        sleep(1)
        waited += 1
        switch lookupAt(run.runs.fd.fd, run.id) {
        case .found: break
        case .absent:
            warn("run \(id) was removed while waiting for it")
            return 1
        case .failed: return cannotCheck("the folder")
        }
    }
    func emit(_ text: String) -> Bool { writeAll(1, Array(text.utf8)) }
    guard let st = status else {
        var text = ""
        switch readClaim(d) {
        case .runner:
            text += "started=yes\n"
            if let p = readFileAt(d, "pid", limit: 32), let pid = parsePID(p),
               kill(pid, 0) != 0, errno == ESRCH {
                text += "interrupted=yes\n"
                warn("the runner of run \(id) is no longer running; the system releases the lock when the reads it started end")
            }
        case .cancel: text += "started=no\ncancelled=yes\n"
        default: text += "started=no\n"
        }
        text += "finished=no\n"
        return emit(text) ? 0 : 1
    }
    guard isReg(st) else {
        warn("the exit status of run \(id) is not a regular file\(keep)")
        return 1
    }
    guard let codeBytes = readFileAt(d, "exit_code", limit: exitCodeFileLimit) else {
        warn("cannot read the exit status of run \(id)\(keep)")
        return 1
    }
    guard let code = parseExitCode(codeBytes) else {
        warn("the exit status of run \(id) is not a number\(keep)")
        return 1
    }
    let output: [UInt8]
    switch lookupAt(d, "output") {
    case .failed: return cannotCheck("the output")
    case .absent:
        warn("the output of run \(id) is missing\(keep)")
        return 1
    case .found(let ost):
        guard isReg(ost), let o = readFileAt(d, "output", limit: Int.max) else {
            warn("the output of run \(id) is not a regular file or cannot be read\(keep)")
            return 1
        }
        output = o
    }
    var messages: [UInt8] = []
    switch lookupAt(d, "messages") {
    case .failed: return cannotCheck("the messages")
    case .absent: break
    case .found(let mst):
        guard isReg(mst), let m = readFileAt(d, "messages", limit: Int.max) else {
            warn("the messages of run \(id) are not a regular file or cannot be read\(keep)")
            return 1
        }
        messages = m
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
    signal(SIGPIPE, SIG_IGN)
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
