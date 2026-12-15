import Darwin
import DropboxRunCore

// The first thing the tool does: from here INT, TERM and HUP are held until a subcommand
// looks for them, so one that arrives during start-up does not end the tool before it has
// removed its own copy. A signal that arrives before this line (while the executable is
// being loaded) still ends it; dropbox-fix.sh removes a copy left that way a day later.
blockHandledSignals(resetIgnored: true)
var raw: [[UInt8]] = []
for i in 0..<Int(CommandLine.argc) {
    if let p = CommandLine.unsafeArgv[i] {
        raw.append(Array(UnsafeBufferPointer(start: UnsafeRawPointer(p).assumingMemoryBound(to: UInt8.self), count: strlen(p))))
    } else {
        raw.append([])
    }
}
let code = dropboxRunMain(raw)
// dropbox-fix.sh starts this tool with exec from a private, checked copy: the tool removes
// that copy when it ends, because no shell is left to do it.
removeOwnCopy()
exit(code)
