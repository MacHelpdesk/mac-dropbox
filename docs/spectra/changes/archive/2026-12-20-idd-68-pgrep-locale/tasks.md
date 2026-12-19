## 1. Lookups

- [x] 1.1 `plugin/scripts/dropbox-fix.sh`: `pgrep_mine` (this user, `LC_ALL=C`, exit status kept) is the only place that runs `pgrep`; `state_of` prints `unknown` for an exit status other than 0 or 1 and the stray count becomes `unknown`. Requirement: `probe tells a failed process lookup from no such process`. Verification: the probe tests with a `pgrep` that exits 3 and 2, and the test with the system's `pgrep` and two real processes, fail on the unchanged script and pass.
- [x] 1.2 [after: 1.1] `fpd_pid` returns 1 for none and 2 for a failed lookup; `fpd_check` and the lookup at the start of `download` say so on stderr and go on. Requirement: `download paces its reads and stops when fileproviderd restarts`. Verification: the three download tests with a failing lookup.
- [x] 1.3 [after: 1.2] `restart-fileproviderd` uses `fpd_pid`: nothing is signalled when the first lookup failed (exit 1), and a failed last lookup is reported as not known (exit 2). Requirement: `restart-fileproviderd tells a failed lookup from a daemon that is not running`. Verification: the two restart tests.

## 2. Knowledge base and documents

- [x] 2.1 [after: 1.1] `plugin/data/problems.json` lists `unknown` for the three process signals and says what it means; `plugin/skills/dropbox-fix/SKILL.md` has one paragraph on it. Requirement: `probe tells a failed process lookup from no such process`. Verification: `dropbox-fix.sh validate`; the test of the paragraph.
- [x] 2.2 [after: 2.1] `plugin.json` 0.10.5; CHANGELOG, README (version, table, test counts) and CLAUDE.md (the rule on `pgrep_mine`). Verification: content review, `scripts/check-version-bump.sh`.

## 3. Tests

- [x] 3.1 [after: 1.3] `tests/test_local.sh`: `pids_of` replaces every lookup with the system's `pgrep`; the stub can fail and records a call in another locale. `tests/test_probe.sh`: the stub likewise. Requirement: `download paces its reads and stops when fileproviderd restarts`. Verification: both suites pass.
