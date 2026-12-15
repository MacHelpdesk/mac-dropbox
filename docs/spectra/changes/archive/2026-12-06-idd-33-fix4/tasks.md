## 1. Scripts

- [x] 1.1 For "download-via-terminal runs download from a private run folder", replace the chain, owner and character checks with the contract (`contract_dir`, `no_acl`), keep the scan lists in the new run folder, and add the lock check of `lock_held` (exit 9, stale lock removed); tests tagged `any ACL entry is refused`, `a second Terminal download is refused` and `a stale lock is removed` pass, and the tests of the removed checks are deleted.
- [x] 1.2 For "the Terminal runner claims the run and checks what it runs", check the contract before writing anything, leave a claim that is not a symbolic link, take and release `runs/lock`, check only the content of `path` and `pause`, and pass `DROPBOX_FIX_RUN_DIR`; tests tagged `runner writes nothing in a folder outside the contract` and `the runner refuses while another holds the lock` pass.
- [x] 1.3 For "download paces its reads and stops when fileproviderd restarts", "download reads online-only files until none remain" and "each download read is bounded by a timeout", keep `last-read` only for runs of the runner, set `stopped` before the first check, read the pause as decimal, send `dd`'s output to `/dev/null` and take the read time before recording it; tests tagged `a second run waits after the first run's last read`, `a restart while waiting for the pause`, `a pause with a leading zero` and `an unreadable record waits the full pause` pass.
- [x] 1.4 For "a scan that cannot read every file stops download", "terminal-result reports a run by its id" and "terminal-cancel cancels a run that has not started", count list reads, build the result before printing it, report an empty `stopped=` as `unknown`, refuse `messages` that is not a regular file, and keep the marker and claim when a cancel cannot clean up; tests tagged `sorting fails`, `an empty stop reason is unknown`, `messages that are not a file are refused`, `a claim that is a folder` and `a cancel whose cleanup fails stays cancelled` pass, and all of tests/test_local.sh passes (337). [after: 1.1, 1.2, 1.3]

## 2. Skill

- [x] 2.1 For "the skill downloads through Terminal.app when the materialization policy is off or default", state the contract, exit code 9 and the stale lock in the Terminal section, add 9 to row 2 of the ordered table, and give Step 0 its three notes; tests/test_skill_use.sh with the tagged `a second Terminal download and the contract` passes (111). [after: 1.4]

## 3. Docs

- [x] 3.1 README.md, CHANGELOG.md (0.9.0 entry) and CLAUDE.md state the contract, the lock and how a stale lock is cleared, and the test counts; every test suite and scripts/check-privacy.sh pass. [after: 2.1]
