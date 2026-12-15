import Darwin

/// Checks a run's hand-off files. Returns the path bytes and the pause, or the reason.
public func checkHandoff(path: [UInt8]?, pause: [UInt8]?) -> Result<([UInt8], Int), HandoffError> {
    guard let p = path, p.count >= 2, p.last == 0, !p.dropLast().contains(0) else {
        return .failure(HandoffError("the path file does not hold exactly one path"))
    }
    guard let q = pause, q.last == 10, let s = Optional(String(decoding: q.dropLast(), as: UTF8.self)),
          !q.dropLast().contains(10), let n = parseSeconds(s) else {
        return .failure(HandoffError("the pause file is not one line of 1 to 5 digits"))
    }
    return .success((Array(p.dropLast()), n))
}

public struct HandoffError: Error, Equatable {
    public let reason: String
    init(_ r: String) { reason = r }
}

/// `run RUNFOLDER`: what Terminal runs.
public func runner(_ folder: String) -> Int32 {
    blockHandledSignals(resetIgnored: true)
    ensureStandardDescriptors()
    // The contract: this folder and the runs folder above it are this user's, mode 700,
    // without any ACL. Otherwise nothing is written here at all.
    let dfd = open(folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard dfd >= 0 else {
        // A run cancelled and removed before Terminal started this runner: nothing to do.
        if errno == ENOENT { return 0 }
        warn("cannot open the run folder")
        return 8
    }
    let dir = FD(dfd)
    let ufd = openat(dir.fd, "..", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard ufd >= 0 else { warn("cannot open the runs folder"); return 8 }
    let runsFD = FD(ufd)
    do {
        try checkContract(dir.fd, folder)
        try checkContract(runsFD.fd, "the runs folder")
    } catch let e as ToolError {
        warn(e.message)
        return 8
    } catch { return 8 }

    // Claim the run before writing anything, under the run lock: a cancel that came first
    // wins, and a run whose marker is gone is being removed and is left alone.
    let id = String(folder.split(separator: "/").last ?? "")
    let runsFolder = OpenFolder(fd: runsFD, path: "the runs folder")
    let runHandle = Run(runs: runsFolder, id: id, dir: dir)
    enum ClaimOutcome { case notMine, refused, mine }
    let claimed: ClaimOutcome? = withRunLock(runHandle) { () -> ClaimOutcome in
        guard let m = lstatAt(dir.fd, runMarker), isReg(m) else { return .notMine }
        if readClaim(dir.fd) != .none { return .notMine }
        if symlinkat("runner", dir.fd, "claim") != 0 { return .notMine }
        if readClaim(dir.fd) != .runner { return .notMine }
        // The process id is a new file (createFileAt makes it or fails, and takes away only
        // what it made). No rename is needed: it is read under this same lock.
        guard createFileAt(dir.fd, "pid", Array("\(getpid())\n".utf8), mode: 0o600) else {
            // Still under the run lock, so that nobody sees a claim without a process id
            // while this is being settled: the refusal is published as a result, or, when
            // that cannot be written either, the claim is taken back and the run is as it
            // was before this runner came (a cancel can then remove it). A file that was
            // already there is never written to or removed.
            let line = Array("the runner did not start the download: could not record the runner's process id\n".utf8)
            let madeOutput = createFileAt(dir.fd, "output", line, mode: 0o600)
            let madeMessages = madeOutput && createFileAt(dir.fd, "messages", [], mode: 0o600)
            if madeMessages, createFileAt(dir.fd, "exit_code", Array("8\n".utf8), mode: 0o600) {
                return .refused
            }
            if madeMessages { unlinkat(dir.fd, "messages", 0) }
            if madeOutput { unlinkat(dir.fd, "output", 0) }
            unlinkat(dir.fd, "claim", 0)
            return .refused
        }
        return .mine
    }
    // Without the run lock nothing is claimed or written: a cancel could be removing the run.
    guard let outcome = claimed else {
        warn("cannot lock the run folder; nothing was written and no file is read")
        return 8
    }
    if outcome == .notMine { return 0 }

    @discardableResult
    func publish(_ code: Int32) -> Bool {
        replaceFileAt(dir.fd, "exit_code", Array("\(code)\n".utf8))
    }
    // For a runner that has started no download and cannot say so in a result (a full
    // volume, for example): the files it made, its process id and its claim are taken back
    // under the run lock. The run is then as it was before it was claimed, and a cancel can
    // remove it; left claimed, it could be neither finished nor cancelled.
    func takeBack(_ made: [String]) {
        for n in made { unlinkat(dir.fd, n, 0) }
        unlinkat(dir.fd, "pid", 0)
        unlinkat(dir.fd, "claim", 0)
    }
    // A refusal is published only when its reason was written, so an exit code never comes
    // without an output. Every file is a new one, made under the run lock (readers hold it
    // too, so no rename is needed): what was already there is never written to or removed.
    func refuse(_ code: Int32, _ reason: String) -> Int32 {
        let line = Array("the runner did not start the download: \(reason)\n".utf8)
        _ = withRunLock(runHandle) {
            var made: [String] = []
            for (name, bytes) in [("output", line), ("messages", []), ("exit_code", Array("\(code)\n".utf8))] {
                guard createFileAt(dir.fd, name, bytes, mode: 0o600) else { takeBack(made); return }
                made.append(name)
            }
        }
        return code
    }

    if outcome == .refused { return 8 }

    let lock: FD
    do { lock = try openLock(runsFolder, inheritable: true) } catch let e as ToolError {
        return refuse(8, e.message)
    } catch { return refuse(8, "could not open the lock") }
    var locked = false
    for attempt in 0..<5 {
        if flock(lock.fd, LOCK_EX | LOCK_NB) == 0 { locked = true; break }
        if errno != EWOULDBLOCK { return refuse(8, "could not take the lock") }
        if attempt < 4 { sleepMillis(200) }
    }
    guard locked else {
        return refuse(9, "another Terminal download, or a read it started, is still running; the system releases the lock when they end")
    }
    let holder = Array("\(id) \(getpid())\n".utf8)
    let wrote = holder.withUnsafeBytes { pwrite(lock.fd, $0.baseAddress!, $0.count, 0) }
    guard wrote == holder.count, ftruncate(lock.fd, off_t(holder.count)) == 0 else {
        return refuse(8, "could not record the holder of the lock")
    }

    let handoff = checkHandoff(path: readFileAt(dir.fd, "path", limit: 1 << 20),
                               pause: readFileAt(dir.fd, "pause", limit: 64))
    let target: [UInt8]
    let pause: Int
    switch handoff {
    case .failure(let e): return refuse(8, e.reason)
    case .success(let v): (target, pause) = v
    }
    let targetString = String(decoding: target, as: UTF8.self)
    guard Array(targetString.utf8) == target else { return refuse(8, "the path is not valid UTF-8") }

    let outFD = openat(dir.fd, "output", O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard outFD >= 0 else { _ = withRunLock(runHandle) { takeBack([]) }; return 8 }
    let out = FD(outFD)
    let msgFD = openat(dir.fd, "messages", O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard msgFD >= 0 else { _ = withRunLock(runHandle) { takeBack(["output"]) }; return 8 }
    let msgs = FD(msgFD)

    var env = currentEnvironment()
    env["DROPBOX_FIX_RUN_DIR"] = folder
    env["DROPBOX_FIX_PAUSE"] = "\(pause)"
    env["DROPBOX_FIX_TOOL"] = folder + "/dropbox-run"
    let child: pid_t
    do {
        child = try spawn(SpawnSpec(path: "/bin/bash", argv: ["bash", "./dropbox-fix.sh", "download", targetString],
                                    env: env, cwd: folder, stdout: out.fd, stderr: msgs.fd,
                                    moves: [(lock.fd, 9)], newProcessGroup: true))
    } catch {
        // Nothing was started: the two files made just above go, and it is a refusal.
        let reason = (error as? ToolError)?.message ?? "could not start the download"
        unlinkat(dir.fd, "messages", 0)
        unlinkat(dir.fd, "output", 0)
        return refuse(8, reason)
    }

    // Ctrl-C and closing the window reach this process only (the download runs in its own
    // group, without the terminal): pass each signal on to the download's group.
    var status: Int32 = 0
    while true {
        let r = waitpid(child, &status, WNOHANG)
        if r == child { break }
        if r < 0 && errno != EINTR { status = 127 << 8; break }
        if let s = takePendingSignal() { kill(-child, s) }
        sleepMillis(100)
    }
    let code = decodeStatus(status)
    publish(code)
    // The lock descriptor closes here, but every process of the download that still holds
    // its copy keeps the lock until it ends.
    return code
}
