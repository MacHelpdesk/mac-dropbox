import Darwin

/// The pacing record `last-read` in the runs folder: one line
/// `mac-dropbox-pace 1 <boot session uuid> <CLOCK_MONOTONIC ns> <pending|done>`.
/// The clock keeps counting during sleep and is not moved by setting the wall clock; it
/// starts again at each boot, which is why the boot session is part of the record.
public enum PaceState: String { case pending, done }

public struct PaceRecord: Equatable {
    public let boot: String
    public let nanos: UInt64
    public let state: PaceState

    public init(boot: String, nanos: UInt64, state: PaceState) {
        self.boot = boot
        self.nanos = nanos
        self.state = state
    }

    public var line: String { "mac-dropbox-pace 1 \(boot) \(nanos) \(state.rawValue)\n" }

    /// Parses exactly one record line; anything else is nil.
    public static func parse(_ bytes: [UInt8]) -> PaceRecord? {
        guard bytes.count <= 256, bytes.last == 10 else { return nil }
        let body = bytes.dropLast()
        guard !body.contains(10) else { return nil }
        let text = String(decoding: body, as: UTF8.self)
        let f = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard f.count == 5, f[0] == "mac-dropbox-pace", f[1] == "1", !f[2].isEmpty,
              f[2].utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 70) || $0 == 45 }),
              (1...20).contains(f[3].utf8.count), f[3].utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
              let n = UInt64(f[3]), let st = PaceState(rawValue: f[4])
        else { return nil }
        return PaceRecord(boot: f[2], nanos: n, state: st)
    }
}

/// The boot session uuid (kern.bootsessionuuid), or nil when it cannot be read.
public func bootSession() -> String? {
    var size = 0
    guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0, size < 128 else { return nil }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname("kern.bootsessionuuid", &buf, &size, nil, 0) == 0 else { return nil }
    let s = String(decoding: buf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    return s.isEmpty ? nil : s
}

/// Seconds still to wait: the pause minus the time since a `done` record of this boot
/// session, rounded up and kept between 0 and the pause; the whole pause for any record
/// that is not that (none, `pending`, another boot, a time ahead of the clock).
public func secondsLeft(record: PaceRecord?, pause: Int, boot: String?, now: UInt64) -> Int {
    guard let r = record, r.state == .done, let b = boot, r.boot == b, r.nanos <= now else { return pause }
    let total = UInt64(pause) * 1_000_000_000
    let since = now - r.nanos
    if since >= total { return 0 }
    let left = total - since
    return min(pause, Int((left + 999_999_999) / 1_000_000_000))
}

/// The runs folder of a run, found as the parent of DROPBOX_FIX_RUN_DIR and checked by
/// descriptor against the contract.
func paceRunsFolder() throws -> OpenFolder {
    guard let p = getenv("DROPBOX_FIX_RUN_DIR").map({ String(cString: $0) }), !p.isEmpty else {
        throw ToolError(1, "DROPBOX_FIX_RUN_DIR is not set")
    }
    let fd = open(p, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { throw ToolError(1, "cannot open the run folder") }
    let run = FD(fd)
    try checkContract(run.fd, p)
    let up = openat(run.fd, "..", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard up >= 0 else { throw ToolError(1, "cannot open the runs folder") }
    let runs = FD(up)
    let path = String(p[..<(p.lastIndex(of: "/") ?? p.endIndex)])
    try checkContract(runs.fd, path)
    return OpenFolder(fd: runs, path: path)
}

/// `pace wait PAUSE`: prints the seconds to wait before the first read of this run.
public func paceWait(_ pause: Int) -> String {
    guard let runs = try? paceRunsFolder() else { return "\(pause)" }
    let rec = readFileAt(runs.fd.fd, "last-read", limit: 256).flatMap(PaceRecord.parse)
    return "\(secondsLeft(record: rec, pause: pause, boot: bootSession(), now: monotonicNanos()))"
}

/// `pace mark STATE`: writes the record. When it cannot be written the old record is
/// removed, so the next run waits the whole pause; when that fails too, the error ends the
/// download.
public func paceMark(_ state: PaceState) throws {
    let runs: OpenFolder
    do {
        runs = try paceRunsFolder()
    } catch let e as ToolError {
        throw ToolError(1, "the time of the reads could not be recorded nor the old record removed (\(e.message)); stopping, the result is unknown")
    }
    if let boot = bootSession() {
        let rec = PaceRecord(boot: boot, nanos: monotonicNanos(), state: state)
        if replaceFileAt(runs.fd.fd, "last-read", Array(rec.line.utf8)) { return }
    }
    // Only "no such file" means there is no old record; any other failure to look leaves it
    // possibly in place, and the download must not go on trusting it.
    let found = lstatAt(runs.fd.fd, "last-read")
    if found == nil && errno != ENOENT {
        throw ToolError(1, "the time of the reads could not be recorded, and whether the old record (\(runs.path)/last-read) is still there cannot be checked; stopping, the result is unknown")
    }
    if let st = found {
        // Anything that is not a folder can be unlinked (a FIFO, a socket, a link); a folder in
        // its place cannot be told from a record that is still there, so it stops the download.
        if isDir(st) || unlinkat(runs.fd.fd, "last-read", 0) != 0 {
            throw ToolError(1, "the time of the reads could not be recorded nor the old record (\(runs.path)/last-read) removed; stopping, the result is unknown")
        }
    }
    warn("the time of the reads could not be recorded; the next run will wait the full pause")
}
