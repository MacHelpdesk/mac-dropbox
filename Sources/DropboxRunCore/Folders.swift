import Darwin

/// What the extended ACL of a file says, read through its descriptor.
public enum AclKind: Equatable, Sendable {
    case none          // no entry at all
    case denyOnly      // one or more entries, every one of them a deny entry
    case allows        // an allow entry, or an entry of another kind
    case unreadable    // the ACL could not be read
}

/// Reads the extended ACL of an open file with acl_get_fd_np and classifies its entries by
/// their tag. Nothing is parsed from text, and every failure counts as unreadable.
public func aclKind(fd: Int32) -> AclKind {
    errno = 0
    guard let acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) else {
        // A file without an ACL gives ENOENT.
        return errno == ENOENT ? .none : .unreadable
    }
    defer { acl_free(UnsafeMutableRawPointer(acl)) }
    var entry: acl_entry_t?
    var which = ACL_FIRST_ENTRY.rawValue
    var count = 0
    var onlyDeny = true
    while true {
        errno = 0
        if acl_get_entry(acl, Int32(which), &entry) != 0 {
            // The end of the list is EINVAL; anything else is a read error.
            if errno != EINVAL { return .unreadable }
            break
        }
        which = ACL_NEXT_ENTRY.rawValue
        count += 1
        var tag = ACL_UNDEFINED_TAG
        if acl_get_tag_type(entry, &tag) != 0 { return .unreadable }
        if tag != ACL_EXTENDED_DENY { onlyDeny = false }
    }
    if count == 0 { return .none }
    return onlyDeny ? .denyOnly : .allows
}

/// A folder opened by descriptor together with the path it was reached by (for messages
/// and for handing on; it is never looked up again by that path).
public struct OpenFolder {
    public let fd: FD
    public let path: String
}

/// Checks a folder on the way to the runs folder: a folder owned (by user id) by this user
/// or root, not writable by group or others unless sticky, and with no ACL entry other
/// than deny entries.
public func checkWayLevel(_ fd: Int32, _ path: String) throws {
    guard let st = fstatOf(fd), isDir(st) else {
        throw ToolError(1, "\(path) is not a folder; Terminal was not asked")
    }
    guard st.st_uid == getuid() || st.st_uid == 0 else {
        throw ToolError(1, "\(path) can be changed by another account (it is owned by another account); Terminal was not asked")
    }
    let perm = st.st_mode & 0o7777
    if perm & 0o022 != 0 && perm & 0o1000 == 0 {
        throw ToolError(1, "\(path) can be changed by another account (group or others may write and the sticky bit is not set); Terminal was not asked")
    }
    switch aclKind(fd: fd) {
    case .none, .denyOnly:
        return
    case .allows:
        throw ToolError(1, "\(path) can be changed by another account (an ACL entry allows something); Terminal was not asked")
    case .unreadable:
        throw ToolError(1, "the ACL of \(path) cannot be read; Terminal was not asked")
    }
}

/// Checks the contract of the runs folder and of a run folder: a folder of this user, whole
/// mode exactly 0700, no ACL entry at all.
public func checkContract(_ fd: Int32, _ path: String) throws {
    guard let st = fstatOf(fd), isDir(st), st.st_uid == getuid(), st.st_mode & 0o7777 == 0o700 else {
        throw ToolError(1, "\(path) is not a folder of this user with mode exactly 700 (it is not changed); Terminal was not asked")
    }
    guard aclKind(fd: fd) == .none else {
        throw ToolError(1, "\(path) has an ACL entry, or its ACL cannot be read (it is not changed); Terminal was not asked")
    }
}

/// Opens `name` inside `dir` as a folder without following a symbolic link.
func openFolderAt(_ dir: Int32, _ name: String, _ path: String) throws -> FD {
    if let st = lstatAt(dir, name), isLink(st) {
        throw ToolError(1, "\(path) is a symbolic link; the runs folder must be reached through real folders. Terminal was not asked")
    }
    let fd = openat(dir, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    if fd < 0 {
        let e = errno
        if e == ENOENT { throw ToolError(1, "there is no \(path)") }
        if e == ELOOP { throw ToolError(1, "\(path) is a symbolic link; the runs folder must be reached through real folders. Terminal was not asked") }
        throw ToolError(1, "cannot open \(path): \(errnoText(e))")
    }
    return FD(fd)
}

/// The levels below the home folder that lead to the runs folder.
public let runsLevels = [".local", "state", "mac-dropbox", "runs"]

/// Opens $HOME/.local/state/mac-dropbox/runs from / down by descriptor. The home folder is
/// resolved to its physical path once; every level of that path and below it is opened
/// relative to the level above, without following links, and checked through its own
/// descriptor before the next is opened or created. With `create`, a missing level below
/// the home folder is made with mode 700; without it, a missing level is an error and
/// nothing is created or changed.
public func openRunsFolder(create: Bool, home: String? = nil) throws -> OpenFolder {
    guard let h = home ?? getenv("HOME").map({ String(cString: $0) }), !h.isEmpty else {
        throw ToolError(1, "HOME is not set")
    }
    guard let real = realpath(h, nil) else {
        throw ToolError(1, "cannot enter the home folder")
    }
    let phys = String(cString: real)
    free(real)
    let rootFD = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard rootFD >= 0 else { throw ToolError(1, "cannot open /") }
    var cur = FD(rootFD)
    try checkWayLevel(cur.fd, "/")
    var path = ""
    // Split on the byte "/", not on characters: a name that starts with a combining mark
    // would otherwise join the slash before it and two levels would be looked up at once.
    let parts = Array(phys.utf8).split(separator: 0x2F, omittingEmptySubsequences: true)
        .map { String(decoding: $0, as: UTF8.self) }
    for part in parts {
        path += "/" + part
        let next = try openFolderAt(cur.fd, part, path)
        try checkWayLevel(next.fd, path)
        cur = next
    }
    for level in runsLevels {
        path += "/" + level
        var made = false
        if create, lstatAt(cur.fd, level) == nil, errno == ENOENT {
            // Another launcher may create it at the same moment: then it exists and is checked.
            if mkdirat(cur.fd, level, 0o700) == 0 {
                made = true
            } else if errno != EEXIST {
                throw ToolError(1, "could not create \(path): \(errnoText(errno))")
            }
        }
        let next = try openFolderAt(cur.fd, level, path)
        // mkdirat applies the umask; a folder made here gets exactly 0700 whatever it is.
        if made && fchmod(next.fd, 0o700) != 0 {
            throw ToolError(1, "could not set the mode of \(path)")
        }
        if level == "runs" {
            try checkContract(next.fd, path)
        } else {
            try checkWayLevel(next.fd, path)
        }
        cur = next
    }
    return OpenFolder(fd: cur, path: path)
}
