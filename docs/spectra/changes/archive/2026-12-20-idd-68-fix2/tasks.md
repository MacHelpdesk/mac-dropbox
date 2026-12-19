## 1. Script

- [x] 1.1 `plugin/scripts/dropbox-fix.sh`: the line for a failed lookup names the signal; the header says which failed lookup skips every check. Requirement: `probe tells a failed process lookup from no such process`. Verification: the probe tests compare the four lines.

## 2. Skills

- [x] 2.1 [after: 1.1] `plugin/skills/dropbox-fix/SKILL.md`: Step 2 goes by the stderr of `match`; Step 4 ends when the lookup keeps failing. Requirement: `probe tells a failed process lookup from no such process`. Verification: the tests that read Step 2 and the exit codes.
- [x] 2.2 `plugin/skills/dropbox-use/SKILL.md`: the warning by the start of its line, its two endings. Requirement: `the skill passes on that a check for a restart did not run`. Verification: the test that reads both sections.

## 3. Tests

- [x] 3.1 [after: 1.1] `tests/test_probe.sh`: the orders of failing lookups during a restart, two pids, exit status 2, stderr on its own, real processes that must be ready. Requirement: `restart-fileproviderd tells a failed lookup from a daemon that is not running`. Verification: the mutants of the restart.
- [x] 3.2 [after: 1.1] `tests/test_local.sh`: exit status 2 at the start, `pgrep`'s own error, whole messages, the last lookup of the hook in its failure message. Requirement: `download paces its reads and stops when fileproviderd restarts`. Verification: the mutants of `fpd_pid` and `fpd_check`.

## 4. Documents

- [x] 4.1 [after: 3.2] CHANGELOG, README and the tables of both skills: what was run with a `pgrep` that really fails, what only stubs cover, test counts. Verification: content review.
