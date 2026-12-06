## 1. Scripts

- [x] 1.1 For "download-via-terminal runs download from a private run folder", rewrite `run_root` to check from / down (`ancestor_ok` by user id, `acl_deny_only`, `mode_700`, concurrent creation accepted, physical path equal to the checked one), add `lock_state` and `refuse_if_locked` (checked before the run and before `osascript`, never removing a lock), register the run for cleanup as soon as it exists, keep `osa.err` in the run folder and check the `run_id=` line; tests tagged `a lock left behind is refused, not removed`, `a lock taken during the scan is seen before Terminal`, `a runs folder with the sticky bit is refused` and `a run id that cannot be printed` pass.
- [x] 1.2 For "the Terminal runner claims the run and checks what it runs", check both folders with the exact mode, write `pid` before the claim, never write through an existing claim, take the lock without taking over, release it before publishing; test tagged `the runner releases the lock before its result` passes.
- [x] 1.3 For "download paces its reads and stops when fileproviderd restarts" and "a scan that cannot read every file stops download", replace the record handling with `mark_last_read` (`pending`, the time, removal on failure) and the trusted-record rule of `wait_since_last_read`, read lists on fd 3 with the partial-entry check, and give `sort` the scan folder; tests tagged `no record waits the whole pause`, `a record in the future waits the whole pause`, `a record that cannot be written is removed` and `a list entry without its NUL is a scan error` pass.
- [x] 1.4 For "terminal-result reports a run by its id" and "terminal-cancel cancels a run that has not started", check every write of the result, find `stopped=` in the shell, read claims back exactly, and remove the claim before the marker; test tagged `a result that cannot be written keeps the run` passes and all of tests/test_local.sh passes (372). [after: 1.1, 1.2, 1.3]

## 2. Skill

- [x] 2.1 For "the skill's action lists are closed and place each subcommand" and "the skill downloads through Terminal.app when the materialization policy is off or default", add clearing a lock left behind to the done-only-by-the-user list, rewrite the lock, exit 9, interrupted and pause text, and remove the cross-run wait from the direct download; tests/test_skill_use.sh passes (116). [after: 1.4]

## 3. Docs

- [x] 3.1 README.md, CHANGELOG.md and CLAUDE.md describe the lock without automatic removal and its manual clearing, the trusted-record rule and the checks from / down; every test suite and scripts/check-privacy.sh pass. [after: 2.1]
