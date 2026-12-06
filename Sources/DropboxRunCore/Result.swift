import Darwin

/// The stop reasons `download` prints; any other value is reported as unknown.
let knownStops: Set<String> = ["timeouts", "fast_failures", "fileproviderd_restarted", "read_not_stopped"]

/// The first `stopped=` line of a download's output, mapped to a known reason or `unknown`;
/// nil when there is none. `download` prints it on its own line before any file name, and
/// file names in its output have control characters replaced, so a file name cannot make one.
public func stopReason(in output: [UInt8]) -> String? {
    for line in output.split(separator: 10, omittingEmptySubsequences: false) {
        if line.starts(with: Array("stopped=".utf8)) {
            let v = String(decoding: line.dropFirst(8), as: UTF8.self)
            return knownStops.contains(v) ? v : "unknown"
        }
    }
    return nil
}

/// An exit status file: digits, optionally followed by newlines.
public func parseExitCode(_ bytes: [UInt8]) -> Int? {
    var b = bytes[...]
    while b.last == 10 { b = b.dropLast() }
    guard !b.isEmpty, b.count <= 5, b.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
    return Int(String(decoding: b, as: UTF8.self))
}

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
    func exists(_ name: String) -> Bool { lstatAt(d, name) != nil }
    var waited = 0
    while !exists("exit_code") && waited < wait && readClaim(d) != .cancel {
        sleep(1)
        waited += 1
        if lstatAt(run.runs.fd.fd, run.id) == nil {
            warn("run \(id) was removed while waiting for it")
            return 1
        }
    }
    func emit(_ text: String) -> Bool { writeAll(1, Array(text.utf8)) }
    if !exists("exit_code") {
        var text = ""
        switch readClaim(d) {
        case .runner:
            text += "started=yes\n"
            if let p = readFileAt(d, "pid", limit: 32), let pid = parseExitCode(p), pid > 0,
               kill(pid_t(pid), 0) != 0, errno == ESRCH {
                text += "interrupted=yes\n"
                warn("the runner of run \(id) is no longer running; the system releases the lock when the reads it started end")
            }
        case .cancel: text += "started=no\ncancelled=yes\n"
        default: text += "started=no\n"
        }
        text += "finished=no\n"
        return emit(text) ? 0 : 1
    }
    let keep = "; the run folder is kept"
    guard let st = lstatAt(d, "exit_code"), isReg(st) else {
        warn("the exit status of run \(id) is not a regular file\(keep)")
        return 1
    }
    guard let codeBytes = readFileAt(d, "exit_code", limit: 64) else {
        warn("cannot read the exit status of run \(id)\(keep)")
        return 1
    }
    guard let code = parseExitCode(codeBytes) else {
        warn("the exit status of run \(id) is not a number\(keep)")
        return 1
    }
    guard let ost = lstatAt(d, "output"), isReg(ost), let output = readFileAt(d, "output", limit: Int.max) else {
        warn("the output of run \(id) is missing or cannot be read\(keep)")
        return 1
    }
    var messages: [UInt8] = []
    if lstatAt(d, "messages") == nil && errno != ENOENT {
        warn("cannot check the messages of run \(id)\(keep)")
        return 1
    }
    if let mst = lstatAt(d, "messages") {
        guard isReg(mst), let m = readFileAt(d, "messages", limit: Int.max) else {
            warn("the messages of run \(id) are not a regular file or cannot be read\(keep)")
            return 1
        }
        messages = m
    }
    var head = "started=yes\nfinished=yes\nexit_code=\(code)\n"
    if let s = stopReason(in: output) { head += "stopped=\(s)\n" }
    head += "--- download output ---\n"
    var all = Array(head.utf8) + output
    if !output.isEmpty && output.last != 10 { all.append(10) }
    all += Array("--- download messages ---\n".utf8) + messages
    guard writeAll(1, all) else {
        warn("could not write the result of run \(id)\(keep)")
        return 1
    }
    withRunLock(run) { _ = removeRun(run) }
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
    switch cancelAndRemove(run) {
    case .cancel:
        return writeAll(1, Array("cancelled=yes\n".utf8)) ? 0 : 1
    case .runner:
        return writeAll(1, Array("cancelled=no\nstarted=yes\n".utf8)) ? 0 : 1
    default:
        warn("the run \(id) has a claim that is not runner or cancel; nothing was changed")
        return 1
    }
}
