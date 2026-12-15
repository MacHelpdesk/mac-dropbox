## 1. Code

- [x] 1.1 For "terminal-result reports a run by its id", "terminal-cancel cancels a run that has not started", "download-via-terminal runs download from a private run folder", "the Terminal runner claims the run and checks what it runs", "the Terminal route uses a verified dropbox-run tool or none" and "both subcommands accept only paths inside a Dropbox folder under CloudStorage": the fixes of round 4 in `Sources/` and `plugin/scripts/dropbox-fix.sh`.

## 2. Tests

- [x] 2.1 `tests/test_local.sh`: a test for every Example added to `dropbox-local-files`; fixtures of a started run hold a process id; for "download paces its reads and stops when fileproviderd restarts", the Example of the interrupted cancel; the flooding scan records both pids and its child ignores SIGPIPE; the pre-exec signal cases have a time limit.
- [x] 2.2 `tests/test_skill_use.sh`: the rows and lines added to the skill.

## 3. Skill and documents

- [x] 3.1 For "the skill downloads through Terminal.app when the materialization policy is off or default" and "the verification table records the Terminal.app route as measured": `plugin/skills/dropbox-use/SKILL.md`.
- [x] 3.2 README, CHANGELOG and CLAUDE.md: the script table, the verification tables and the test counts.
