import Darwin

/// A failure that ends a subcommand with an exit code and a message for stderr.
public struct ToolError: Error, Equatable {
    public let code: Int32
    public let message: String
    public init(_ code: Int32, _ message: String) {
        self.code = code
        self.message = message
    }
}

/// The text of an errno value.
func errnoText(_ e: Int32) -> String { String(cString: strerror(e)) }

/// An open file descriptor, closed when the last reference goes away.
public final class FD {
    public let fd: Int32
    public init(_ fd: Int32) { self.fd = fd }
    deinit { if fd >= 0 { close(fd) } }
}

/// Writes a line to stderr. Errors are ignored: stderr is the last place to report anything.
public func warn(_ text: String) {
    let line = text.hasSuffix("\n") ? text : text + "\n"
    _ = writeAll(2, Array(line.utf8))
}

/// Writes every byte, retrying on EINTR. Returns false on any other failure.
@discardableResult
public func writeAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
    var off = 0
    while off < bytes.count {
        let n = bytes.withUnsafeBytes { buf in
            write(fd, buf.baseAddress! + off, bytes.count - off)
        }
        if n < 0 {
            if errno == EINTR { continue }
            return false
        }
        off += n
    }
    return true
}

/// Prints with the handled signals let through with their default action, so that a signal
/// ends the process at once wherever it is in the printing, a write into a pipe nobody reads
/// included. One that is already waiting ends it before the first byte. The private copy of
/// this tool is removed first, because a process ended that way removes nothing. The signals
/// are held again afterwards.
func printInterruptibly(_ body: () -> Bool) -> Bool {
    removeOwnCopy()
    unblockHandledSignals()
    defer { blockHandledSignals() }
    return body()
}

/// Reads a descriptor to its end, up to `limit` bytes. Returns nil on error or when longer.
func readAll(_ fd: Int32, limit: Int) -> [UInt8]? {
    var out: [UInt8] = []
    // One allocation for a regular file, instead of growing (and copying) as it is read.
    if let st = fstatOf(fd), isReg(st), st.st_size > 0, Int(st.st_size) <= limit {
        out.reserveCapacity(Int(st.st_size))
    }
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buf.withUnsafeMutableBytes { read(fd, $0.baseAddress!, $0.count) }
        if n < 0 {
            if errno == EINTR { continue }
            return nil
        }
        if n == 0 { return out }
        out.append(contentsOf: buf[0..<n])
        if out.count > limit { return nil }
    }
}

func fstatOf(_ fd: Int32) -> stat? {
    var st = stat()
    return fstat(fd, &st) == 0 ? st : nil
}

/// lstat of a name relative to a folder descriptor; nil with errno set when it fails.
func lstatAt(_ dir: Int32, _ name: String) -> stat? {
    var st = stat()
    return fstatat(dir, name, &st, AT_SYMLINK_NOFOLLOW) == 0 ? st : nil
}

/// What looking a name up gave. Only "no such file" means the name is absent: any other
/// failure leaves it unknown, and what is unknown is never treated as absent.
enum Lookup {
    case found(stat)
    case absent
    case failed(Int32)
}

func lookupAt(_ dir: Int32, _ name: String) -> Lookup {
    var st = stat()
    if fstatat(dir, name, &st, AT_SYMLINK_NOFOLLOW) == 0 { return .found(st) }
    return errno == ENOENT ? .absent : .failed(errno)
}

/// Whether a path names a folder itself (not a link to one).
func lstatIsDir(_ path: String) -> Bool {
    var st = stat()
    return lstat(path, &st) == 0 && isDir(st)
}

func isDir(_ st: stat) -> Bool { (st.st_mode & S_IFMT) == S_IFDIR }
func isReg(_ st: stat) -> Bool { (st.st_mode & S_IFMT) == S_IFREG }
func isLink(_ st: stat) -> Bool { (st.st_mode & S_IFMT) == S_IFLNK }

/// Reads a regular file (not a link) relative to a folder descriptor.
/// Returns nil when it is missing, not a regular file, unreadable or longer than `limit`.
func readFileAt(_ dir: Int32, _ name: String, limit: Int = 64 << 20) -> [UInt8]? {
    let fd = openat(dir, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
    if fd < 0 { return nil }
    let h = FD(fd)
    guard let st = fstatOf(h.fd), isReg(st) else { return nil }
    return readAll(h.fd, limit: limit)
}

/// Creates a new file relative to a folder descriptor (it must not exist), writes the
/// bytes and sets the mode. Returns false on any failure; a file it created is removed.
func createFileAt(_ dir: Int32, _ name: String, _ bytes: [UInt8], mode: mode_t) -> Bool {
    let fd = openat(dir, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    if fd < 0 { return false }
    let ok = writeAll(fd, bytes) && fchmod(fd, mode) == 0
    let closed = close(fd) == 0
    if !(ok && closed) {
        unlinkat(dir, name, 0)
        return false
    }
    return true
}

/// Writes `name` by writing `name.tmp` and renaming it over `name` within the folder.
/// A folder (or anything else that is not a file) in either place makes it fail.
func replaceFileAt(_ dir: Int32, _ name: String, _ bytes: [UInt8]) -> Bool {
    let tmp = name + ".tmp"
    if let st = lstatAt(dir, tmp), !isReg(st) { return false }
    let fd = openat(dir, tmp, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o600)
    if fd < 0 { return false }
    let ok = writeAll(fd, bytes)
    let closed = close(fd) == 0
    if !(ok && closed) {
        unlinkat(dir, tmp, 0)
        return false
    }
    if let st = lstatAt(dir, name), !isReg(st) {
        unlinkat(dir, tmp, 0)
        return false
    }
    if renameat(dir, tmp, dir, name) != 0 {
        unlinkat(dir, tmp, 0)
        return false
    }
    return true
}

/// The time of CLOCK_MONOTONIC in nanoseconds: it keeps counting during sleep and does
/// not move when the wall clock is set.
func monotonicNanos() -> UInt64 { clock_gettime_nsec_np(CLOCK_MONOTONIC) }

/// Opens /dev/null on any of the descriptors 0, 1 and 2 that is closed, so that no file this
/// process opens later can land on a standard descriptor and be overwritten when a child's
/// standard streams are set up. It is opened read-only, so that a write to a standard
/// stream that was closed still fails, as it did before (a run id that cannot be printed).
public func ensureStandardDescriptors() {
    for fd in Int32(0)...2 where fcntl(fd, F_GETFD) == -1 {
        let n = open("/dev/null", O_RDONLY)
        if n >= 0 && n != fd { close(n) }
    }
}

/// Sleeps for a number of milliseconds.
func sleepMillis(_ ms: Int) { usleep(useconds_t(ms * 1000)) }

/// The decoded status of a waited-for child: its exit code, or 128 plus the signal.
func decodeStatus(_ status: Int32) -> Int32 {
    let sig = status & 0x7f
    if sig == 0 { return (status >> 8) & 0xff }
    return 128 + sig
}

/// 0 to 99999 written as 1 to 5 digits, as the bash side checks them.
public func parseSeconds(_ s: String) -> Int? {
    guard (1...5).contains(s.utf8.count), s.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
    return Int(s)
}

/// A process id written as 1 to 10 digits that fits pid_t and is above 0, optionally
/// followed by newlines.
public func parsePID(_ bytes: [UInt8]) -> pid_t? {
    var b = bytes[...]
    while b.last == 10 { b = b.dropLast() }
    guard (1...10).contains(b.count), b.allSatisfy({ $0 >= 48 && $0 <= 57 }),
          let n = Int64(String(decoding: b, as: UTF8.self)), n > 0, n <= Int64(pid_t.max) else { return nil }
    return pid_t(n)
}

/// Removes the private copy this tool was started from, when DROPBOX_FIX_TOOL_COPY_DIR
/// names the folder that holds this very executable and that folder is a `tool.` folder.
/// Anything else is left alone. A tool that is killed leaves its copy behind.
public func removeOwnCopy() {
    // No trailing slash: with one, lstat would look through a link to the folder behind it.
    guard let d = getenv("DROPBOX_FIX_TOOL_COPY_DIR").map({ String(cString: $0) }), d.hasPrefix("/"),
          !d.hasSuffix("/"),
          let name = d.split(separator: "/").last, name.hasPrefix("tool."),
          let realDir = realpath(d, nil) else { return }
    let dir = String(cString: realDir)
    free(realDir)
    // The folder itself, not a link to it, is a `tool.` folder: a link named tool.x to a
    // build folder is not a private copy.
    guard let realName = dir.split(separator: "/").last, realName.hasPrefix("tool."),
          lstatIsDir(d) else { return }
    guard let me = selfExecutable(), me == dir + "/dropbox-run" else { return }
    let fd = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { return }
    let h = FD(fd)
    guard let st = fstatOf(h.fd), st.st_uid == getuid() else { return }
    unlinkat(h.fd, "dropbox-run", 0)
    rmdir(dir)
}

/// 8 ASCII letters or digits.
public func isRunID(_ s: String) -> Bool {
    s.utf8.count == 8 && s.utf8.allSatisfy { c in
        (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
    }
}
