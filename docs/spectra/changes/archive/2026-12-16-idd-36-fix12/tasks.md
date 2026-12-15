## 1. Code

- [x] 1.1 For "download reports files still online-only when its retries end", "download-via-terminal runs download from a private run folder", "the Terminal runner claims the run and checks what it runs", "terminal-result reports a run by its id": the fixes of round 7 in `Sources/` and `plugin/scripts/dropbox-fix.sh`.

## 2. Tests

- [x] 2.1 `tests/DropboxRunCoreTests`: the try after the limit and the signal before it, both at a fixed point of the wait; the paths a shell may read differently.
- [x] 2.2 `tests/test_local.sh`: an interruption while printing, the temporary names, a runner that cannot open its files, the home folder's path with nothing to download, the progress line, a reader that has gone away.
- [x] 2.3 `tests/test_skill_use.sh`: the rows added to the skill.

## 3. Skill and documents

- [x] 3.1 For "the skill downloads through Terminal.app when the materialization policy is off or default", "the verification table records the Terminal.app route as measured": `plugin/skills/dropbox-use/SKILL.md`.
- [x] 3.2 README, CHANGELOG and CLAUDE.md.
