## 1. Code

- [x] 1.1 For "terminal-result reports a run by its id", "the Terminal runner claims the run and checks what it runs", "download-via-terminal runs download from a private run folder" and "both subcommands accept only paths inside a Dropbox folder under CloudStorage": the fixes of round 6 in `Sources/` and `plugin/scripts/dropbox-fix.sh`; the comment in `find_tool` says which exit codes remove nothing but their own copy.

## 2. Tests

- [x] 2.1 `tests/DropboxRunCoreTests`: a try that takes the run lock after the limit.
- [x] 2.2 `tests/test_local.sh`: a result into a full pipe, the runner's rollback, the backslash, `xpg_echo`; the scan whose leader has ended waits for the child before the leader ends and says what a pass shows; the launch with nothing to download sends its signal once the scan's shell has ended; the lock that is let go after the signal is named for what it shows.
- [x] 2.3 `tests/test_skill_use.sh`: the rows and lines added to the skill; no interruption row of `terminal-cancel` without a condition.

## 3. Skill and documents

- [x] 3.1 For "the skill downloads through Terminal.app when the materialization policy is off or default" and "the verification table records the Terminal.app route as measured": `plugin/skills/dropbox-use/SKILL.md`.
- [x] 3.2 README, CHANGELOG and CLAUDE.md: the verification tables and the test counts.
