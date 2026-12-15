## 1. Code

- [x] 1.1 For "terminal-result reports a run by its id", "the Terminal runner claims the run and checks what it runs", "download-via-terminal runs download from a private run folder", "the Terminal route uses a verified dropbox-run tool or none", "each download read is bounded by a timeout", "download paces its reads and stops when fileproviderd restarts" and "both subcommands accept only paths inside a Dropbox folder under CloudStorage": the fixes of round 5 in `Sources/` and `plugin/scripts/dropbox-fix.sh`.

## 2. Tests

- [x] 2.1 `tests/DropboxRunCoreTests`: for "terminal-cancel cancels a run that has not started", a signal that is waiting when the run lock is taken.
- [x] 2.2 `tests/test_local.sh`: a test for every other Example added to `dropbox-local-files`; the scan whose leader has ended is tested with the leader a zombie; the flooding scan prints only once its pids are recorded; the helper tests send nothing unless the helper is running; the build folder of the link test is named `tool.build`.
- [x] 2.3 `tests/test_skill_use.sh`: the rows and lines added to the skill.

## 3. Skill and documents

- [x] 3.1 For "the skill downloads through Terminal.app when the materialization policy is off or default" and "the verification table records the Terminal.app route as measured": `plugin/skills/dropbox-use/SKILL.md`.
- [x] 3.2 README, CHANGELOG and CLAUDE.md: the script table, the verification tables and the test counts.
