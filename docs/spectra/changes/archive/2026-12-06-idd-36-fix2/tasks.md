## 1. Tool

- [x] 1.1 For "download-via-terminal runs download from a private run folder": byte split, 0700 after mkdirat, standard descriptors, signals after a child ends, script not sent; tests "a broken pipe on standard output", "a restrictive umask", "a name that starts with a combining mark is a level of its own".
- [x] 1.2 For "the Terminal runner claims the run and checks what it runs" and "terminal-cancel cancels a run that has not started": run lock with the marker check, lock descriptor 9, checked spawn settings, refusals published only with their reason, lookup errors keep the run; Swift test "the run lock excludes a second holder of the run folder"; the read-left-behind test kills the download's shell too.
- [x] 1.3 For "terminal-result reports a run by its id" and "download paces its reads and stops when fileproviderd restarts": no size limit, lookup errors, `pace mark` stops on a lookup error; test "the tool shortens the wait after a recent record".
- [x] 1.4 For "the Terminal route uses a verified dropbox-run tool or none": the trust decision in the requirement, README and the skill.

## 2. Skill and docs

- [x] 2.1 For "the skill downloads through Terminal.app when the materialization policy is off or default" and "the verification table records the Terminal.app route as measured": exit 10 without a pin is Finder case 5, a successful `install-tool` runs the route again, the trust row; README status line; CHANGELOG; Package.swift back to tools 6.0; all suites pass.
