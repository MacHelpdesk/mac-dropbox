import Darwin

let usageText = """
usage: dropbox-run launch --script FILE --iopolicy FILE --pause N --osa-wait N -- PATH
       dropbox-run run RUNFOLDER
       dropbox-run result RUN_ID [SECONDS]
       dropbox-run cancel RUN_ID
       dropbox-run pace wait PAUSE
       dropbox-run pace mark pending|done
dropbox-run is called by dropbox-fix.sh (download-via-terminal, terminal-result,
terminal-cancel, download); see that script for what each one does.
"""

func usage() -> Int32 {
    warn(usageText)
    return 64
}

/// The entry point. `rawArgs` are the raw argument bytes, so that a path reaches the tool
/// byte for byte.
public func dropboxRunMain(_ rawArgs: [[UInt8]]) -> Int32 {
    let args = rawArgs.map { String(decoding: $0, as: UTF8.self) }
    guard args.count >= 2 else { return usage() }
    // What the tool creates is this user's alone, whatever umask it was started with: with a
    // umask that takes the owner's own bits away, a folder just made could not be opened and
    // a lock file just made could not be opened again. Nothing that exists is changed.
    umask(0o077)
    switch args[1] {
    case "launch":
        var script: String?, iopolicy: String?, pause: Int?, osaWait: Int?
        var i = 2
        while i < args.count {
            let a = args[i]
            if a == "--" { break }
            guard i + 1 < args.count else { return usage() }
            switch a {
            case "--script": script = args[i + 1]
            case "--iopolicy": iopolicy = args[i + 1]
            case "--pause": pause = parseSeconds(args[i + 1])
            case "--osa-wait": osaWait = parseSeconds(args[i + 1])
            default: return usage()
            }
            i += 2
        }
        guard i + 2 == args.count, let script, let iopolicy, let pause, let osaWait,
              !rawArgs[i + 1].isEmpty else { return usage() }
        return launch(LaunchOptions(script: script, iopolicy: iopolicy, pause: pause, osaWait: osaWait, path: rawArgs[i + 1]))
    case "run":
        guard args.count == 3, args[2].hasPrefix("/") else { return usage() }
        return runner(args[2])
    case "result":
        guard args.count == 3 || args.count == 4, isRunID(args[2]) else { return usage() }
        var wait = 0
        if args.count == 4 {
            guard let w = parseSeconds(args[3]) else { return usage() }
            wait = w
        }
        return result(args[2], wait: wait)
    case "cancel":
        guard args.count == 3, isRunID(args[2]) else { return usage() }
        return cancel(args[2])
    case "pace":
        // pace looks for no signal: the hold that main set is lifted, so a signal ends it.
        unblockHandledSignals()
        guard args.count == 4 else { return usage() }
        switch args[2] {
        case "wait":
            guard let p = parseSeconds(args[3]) else { return usage() }
            return writeAll(1, Array((paceWait(p) + "\n").utf8)) ? 0 : 1
        case "mark":
            guard let st = PaceState(rawValue: args[3]) else { return usage() }
            do { try paceMark(st) } catch let e as ToolError {
                warn(e.message)
                return e.code
            } catch { return 1 }
            return 0
        default: return usage()
        }
    default:
        return usage()
    }
}
