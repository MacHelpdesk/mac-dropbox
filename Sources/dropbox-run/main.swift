import Darwin
import DropboxRunCore

var raw: [[UInt8]] = []
for i in 0..<Int(CommandLine.argc) {
    if let p = CommandLine.unsafeArgv[i] {
        raw.append(Array(UnsafeBufferPointer(start: UnsafeRawPointer(p).assumingMemoryBound(to: UInt8.self), count: strlen(p))))
    } else {
        raw.append([])
    }
}
exit(dropboxRunMain(raw))
