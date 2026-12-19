## 1. Skill

- [x] 1.1 `plugin/skills/dropbox-fix/SKILL.md`: Step 1 keeps the signals in a file, Step 2 runs `match` on it and says when an entry could not be judged. Requirement: `probe tells a failed process lookup from no such process`. Verification: the test that reads both steps.

## 2. Tests

- [x] 2.1 [after: 1.1] `tests/test_probe.sh`: `match` on the saved signals and without a file, `pgrep`'s own error after the signal. Requirements: `probe tells a failed process lookup from no such process`, `restart-fileproviderd tells a failed lookup from a daemon that is not running`. Verification: a `match` that drops the stderr of its probe fails.
- [x] 2.2 `tests/test_local.sh`: `pgrep`'s own error at the start of a download. Requirement: `download paces its reads and stops when fileproviderd restarts`. Verification: a lookup whose stderr is dropped fails.

## 3. Documents

- [x] 3.1 [after: 2.2] CHANGELOG, CLAUDE.md, README, the table of `dropbox-use`. Verification: content review.
