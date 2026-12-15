## 1. Code

- [x] 1.1 For "the Terminal route uses a verified dropbox-run tool or none", "download-via-terminal runs download from a private run folder", "the Terminal runner claims the run and checks what it runs", "terminal-result reports a run by its id" and "terminal-cancel cancels a run that has not started": the fixes of round 3 in `Sources/DropboxRunCore`, `Sources/dropbox-run` and `plugin/scripts/dropbox-fix.sh`.
- [x] 1.2 For "the Terminal route uses a verified dropbox-run tool or none": `run_tool` keeps the wrapper's traps and the cleanup of the private copy until the `exec`.

## 2. Tests

- [x] 2.1 `tests/DropboxRunCoreTests`: the order of removal, a flag on the runs folder, a claim that cannot be read, a long stop value, which `osascript` is started.
- [x] 2.2 `tests/test_local.sh`: `DROPBOX_FIX_OSASCRIPT` names the stand-in; the wrapper tests are rewritten for `exec`; a test for every Example added to `dropbox-local-files` that is not a Swift test; for "download paces its reads and stops when fileproviderd restarts", the `pace wait` case of a run folder outside the contract starts from a record that gives 0; the test of the read left behind checks that the listing of the group sees the read.
- [x] 2.3 `tests/test_skill_use.sh`: the three exit-code tables, Finder case 5, what can be read again, the verification row.

## 3. Skill and documents

- [x] 3.1 For "the skill downloads through Terminal.app when the materialization policy is off or default" and "the verification table records the Terminal.app route as measured": `plugin/skills/dropbox-use/SKILL.md`.
- [x] 3.2 README, CHANGELOG and CLAUDE.md: the script table, the verification tables and the test counts.
