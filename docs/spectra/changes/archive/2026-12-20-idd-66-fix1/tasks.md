## 1. Fake clock

- [x] 1.1 In `tests/test_local.sh`, `fake_clock_env` unsets `SECONDS`, sets it to 1000, checks before every command that it holds the value set last (`fake_clock_off` otherwise), charges `FAKE_SAMPLE_COST` for the `%b` read before the read starts too, and writes `jump`, `first`, `read`, `pause`, `sample` and `end` in order to `fake_clock_log`, to which the `stat` stub adds `blocks` at every `%b` read. `fake_clock_ran` names the lines the trap did not see, and follows the log: one jump before each read, and after each pause one sample with one `%b` read, or the end of the read. Requirement: `each download read is bounded by a timeout`. Verification: without `unset SECONDS`, without setting the clock, or with a jump before the first read only, a fake-clock test fails on these two checks; with 1.1 seconds between the trap and each reading of the clock, the test tagged `a clock exactly at the upper limit has not passed it` passes.

## 2. Tests

- [x] 2.1 [after: 1.1] The test tagged `spec-example: dropbox-local-files / a slow stat does not stretch the wait` uses `DROPBOX_FIX_READ_WAIT=3`. Requirement: `each download read is bounded by a timeout`. Verification: fails on a copy of the script that compares with `READ_WAIT + 1`, and on one that takes `t0=$SECONDS` before its first `%b` read.
- [x] 2.2 [after: 1.1] The test tagged `spec-example: dropbox-local-files / the blocks are read once after each pause` compares the order of the log from the start of the read to its end, and the stop line. Requirement: `each download read is bounded by a timeout`. Verification: fails on a copy that reads twice after one pause and not after the next, and on one that samples before the pause.

## 3. Documents

- [x] 3.1 [after: 2.2] The comments of `tests/test_local.sh`, `CLAUDE.md` (the `BASH_ENV` paragraph), `CHANGELOG.md` (the entry without a version) and `README.md` (test counts) match the harness. Verification: content review.
