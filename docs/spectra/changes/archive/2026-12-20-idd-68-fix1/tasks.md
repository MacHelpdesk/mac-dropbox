## 1. Script

- [x] 1.1 `plugin/scripts/dropbox-fix.sh`: `pgrep`'s error stays on stderr, every failed lookup is reported with its exit status, and the exit status is read in a way that does not depend on `errexit`. Requirement: `probe tells a failed process lookup from no such process`. Verification: the probe tests with exit 3 and 2 count the four lines.

## 2. Tests

- [x] 2.1 [after: 1.1] `tests/test_local.sh`: the `pgrep` stub answers `none` with exit 1; a daemon that is gone during the download and none at the start; each message of `download` is matched by its own words. Requirement: `download paces its reads and stops when fileproviderd restarts`. Verification: the mutants of `fpd_check`, `fpd_pid`, the start of `download` and the swapped messages fail.
- [x] 2.2 [after: 1.1] `tests/test_probe.sh`: messages of the restart tests, a lookup that fails once, the real processes must run and are ended on an interrupt, the exit status of `match`, the values of the knowledge base, the caller's `LC_ALL` is cleared. Requirement: `restart-fileproviderd tells a failed lookup from a daemon that is not running`. Verification: the two mutants of `restart-fileproviderd` and a knowledge base without `unknown` fail.

## 3. Skills and documents

- [x] 3.1 [after: 1.1] `plugin/skills/dropbox-fix/SKILL.md` and `plugin/skills/dropbox-use/SKILL.md`. Requirement: `the skill passes on that a check for a restart did not run`. Verification: the tests that read the two texts.
- [x] 3.2 [after: 2.2] CHANGELOG, README, CLAUDE.md and the header of `tests/test_probe.sh`: what was measured, what only stubs cover, test counts. Verification: content review.
