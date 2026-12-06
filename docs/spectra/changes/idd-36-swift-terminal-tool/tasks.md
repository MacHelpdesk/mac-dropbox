## 1. Swift package

- [x] 1.1 For "the dropbox-run package builds and its core is tested with Swift Testing": Package.swift (swift-tools-version 6.0, macOS 13), library `DropboxRunCore`, executable `dropbox-run`, test target `DropboxRunCoreTests` with Swift Testing; `.build/` ignored; `swift build` passes.
- [x] 1.2 Folder checks by descriptor for "download-via-terminal runs download from a private run folder": physical `$HOME`, levels opened with `openat(O_DIRECTORY|O_NOFOLLOW)`, owner/mode/sticky rules, ACL read with `acl_get_fd_np` by tag; Swift tests for "ACL entries are read by tag" with ACLs set through `acl_set_fd_np`.
- [x] 1.3 Run folder, lock (`flock` on `runs/lock`), claim (`symlinkat`), removal by descriptor in the order entries, claim, marker, folder; Swift tests for claim races and removal that keeps claim and marker.
- [x] 1.4 `launch`: copies, `bash -n`, `preflight`, hand-off files, `osascript` with two arguments, timeout, cancel-on-failure, blocked signals checked at fixed points; exit codes 0, 1, 4, 6, 7, 9.
- [x] 1.5 For "the Terminal runner claims the run and checks what it runs": `run`: contract, claim before `pid`, lock with five tries, strict hand-off parsing, refusal only published with its output, `posix_spawn` in a new group with only stdio and the lock inherited, signal forwarding, `exit_code` through rename.
- [x] 1.6 For "terminal-result reports a run by its id" and "terminal-cancel cancels a run that has not started": `result` and `cancel` with the existing output lines; no file outside the run folder.
- [x] 1.7 For "download paces its reads and stops when fileproviderd restarts": `pace wait|mark` with `kern.bootsessionuuid` and `CLOCK_MONOTONIC`; Swift tests for every untrusted record kind and for the shortened wait.

## 2. Bash glue

- [x] 2.1 For "the Terminal route uses a verified dropbox-run tool or none": `dropbox-fix.sh`: tool resolution (`DROPBOX_FIX_TOOL`, pin file, installed binary by SHA-256), exit 10, `install-tool`, `preflight`, wrappers for `download-via-terminal`, `terminal-result`, `terminal-cancel`; `download` calls `pace` only under the runner and leaves `pending` after a read that could not be stopped; the replaced bash functions are deleted.
- [x] 2.2 tests/test_local.sh: build the tool (or take `DROPBOX_FIX_TOOL`), stub `osascript` runs `<tool> run <folder>`; every Example of the changed requirements tagged; the lock-left-behind, SIGKILL-with-a-live-read, interrupt and pacing-time cases; `bash tests/test_local.sh` passes.
- [x] 2.3 CI runs `swift build` and `swift test` before the bash suites with `DROPBOX_FIX_TOOL` set.

## 3. Skill and docs

- [x] 3.1 For "the skill's action lists are closed and place each subcommand", "the skill downloads through Terminal.app when the materialization policy is off or default" and "the verification table records the Terminal.app route as measured": plugin/skills/dropbox-use/SKILL.md: lists (no lock row, `install-tool` asked first), exit 9 and 1 rows, case (e), the `dropbox-run` sentence, the verification row; tests/test_skill_use.sh updated and passing.
- [x] 3.2 README.md, CHANGELOG.md (0.10.0), CLAUDE.md, plugin.json version; removal order and ACL wording match the code; scripts/check-privacy.sh passes; all six bash suites and `swift test` pass.
