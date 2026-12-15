## 1. Code and Swift tests

- [x] 1.1 For "download-via-terminal runs download from a private run folder", "the Terminal runner claims the run and checks what it runs", "terminal-result reports a run by its id", "terminal-cancel cancels a run that has not started", "download paces its reads and stops when fileproviderd restarts" and "the Terminal route uses a verified dropbox-run tool or none": the fixes of round 2 in `Sources/DropboxRunCore` and `plugin/scripts/dropbox-fix.sh`, with their Swift tests.
- [x] 1.2 For "the Terminal route uses a verified dropbox-run tool or none": the wrapper sends a signal only once the child is the tool (`tool_is_running`).

## 2. Bash tests

- [x] 2.1 `tests/test_local.sh`: a test for every Example added to `dropbox-local-files` that is not a Swift test; the test of the read left behind waits for whole pid lines and ends every holder of the lock but the read; the checks of the private copy look under the install folder.
- [x] 2.2 `tests/test_skill_use.sh`: the exit 1 row, the `interrupted=yes` line and the round 2 row of the verification table.

## 3. Skill and documents

- [x] 3.1 For "the skill downloads through Terminal.app when the materialization policy is off or default" and "the verification table records the Terminal.app route as measured": `plugin/skills/dropbox-use/SKILL.md`.
- [x] 3.2 README, CHANGELOG and CLAUDE.md: the script table, the verification tables and the test counts.

## 4. Hook wording changed at the merge

- [x] 4.1 For "a Dropbox working directory gets one reminder on a prompt that does not name Dropbox" and "a Bash command or Read in a Dropbox folder gets one reminder and is never refused": record the wording that names the Terminal route, changed in the spec when `main` was merged in; `plugin/scripts/hint.js` and `tests/test_hooks.sh` already match it.
