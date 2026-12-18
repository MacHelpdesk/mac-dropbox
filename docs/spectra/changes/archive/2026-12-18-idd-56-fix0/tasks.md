## 1. Test stubs

- [x] 1.1 In `tests/test_local.sh`, the `stat` stub counts a file listed in `$STUB_STATE/grow` as growing only at `%b` reads (not at every `stat`), caps its growth at the number given in `$STUB_STATE/grow_max` (`name<TAB>count` lines, no cap without a line), and sleeps three seconds at a `%b` read of a file listed in `$STUB_STATE/slow_stat` once `$STUB_STATE/reading` exists, which the `dd` stub creates when a read that never returns starts. Verification: the existing tests of `tests/test_local.sh` still pass with the changed stub.

## 2. Tests first

- [x] 2.1 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a read that grows and then stops is stopped after the wait`, for the requirement `each download read is bounded by a timeout`. Verification: it fails when `read_one` stops updating its last block count, and passes with 3.1.
- [x] 2.2 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a slow stat does not stretch the upper limit`. Verification: it fails before 3.1 (the read is stopped after three polls, `stopped after 3s`) and passes after.
- [x] 2.3 Add the test tagged `spec-example: dropbox-use-skill / the timeouts paragraph asks before a larger limit` to `tests/test_skill_use.sh`, for the requirement `the skill explains a run that ends with files still online-only and no stop reason`. Verification: it fails before 4.1 and passes after.
- [x] 2.4 Add the test tagged `spec-example: dropbox-use-skill / the verification table records the measured allocated bytes` to `tests/test_skill_use.sh`. Verification: it fails before 4.1 and passes after.

## 3. dropbox-fix.sh

- [x] 3.1 [after: 2.2] `read_one` also measures, on the shell's clock (`SECONDS`), the time since the read started and since the blocks last grew, and stops the read once that time has passed `DROPBOX_FIX_READ_WAIT` or `DROPBOX_FIX_READ_MAX`; the reported seconds are the clock's count when it is more than one larger than the number of polls. The line that records `READ_PID=$!` keeps its text. Verification: 2.1 and 2.2 pass; the existing tests tagged `hanging read stopped after two seconds`, `a stopped read names the limit and the allocated bytes`, `a growing file is stopped at DROPBOX_FIX_READ_MAX` and `a signal while a read is being started` still pass.

## 4. Skill and documents

- [x] 4.1 [after: 2.4] In `plugin/skills/dropbox-use/SKILL.md`: the `stopped=timeouts` paragraph says raising `DROPBOX_FIX_READ_WAIT` or `DROPBOX_FIX_READ_MAX` needs asking first; the Terminal section's wait budget notes that a read that keeps growing can take up to about 3600 seconds (without naming the variables there); the verification table gets the row for the measured `online_only_allocated_bytes`. `README.md` gets the same verification row. `CHANGELOG.md` 0.10.3 states the runner's environment correctly and lists the clock-based limits. Verification: 2.3 and 2.4 pass; `bash tests/test_skill_use.sh` passes; content review of README and CHANGELOG.
