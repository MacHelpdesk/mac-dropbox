## 1. Fake clock

- [x] 1.1 In `tests/test_local.sh`, the `stat` stub appends the file's name to `$STUB_STATE/b_reads` at every `%b` read. `fake_clock_env` adds a line to `fake_clock_jumps` at each jump, and at `read_one`'s `stop_read` a line to `fake_clock_b_reads` with the `%b` reads since this read was started, its samples and the file's name; at a sample it accepts a `SECONDS` above the value just set by no more than the seconds `/bin/date` saw pass. `fake_clock_ran` fails when `fake_clock_b_reads` is missing or the jumps and reads differ in number, and checks that every stopped read has one `%b` read per sample. Requirement: `each download read is bounded by a timeout`. Verification: a harness that jumps only before the first read fails the test tagged `hanging read stopped after two seconds`; one that does not see `stop_read` fails on `fake_clock_ran`; with 2.3 seconds between setting and reading `SECONDS` the test tagged `a slow stat does not stretch the wait` passes.

## 2. Tests

- [x] 2.1 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a clock exactly at the upper limit has not passed it`. Requirement: `each download read is bounded by a timeout`. Verification: fails on a copy of the script with `[ "$elapsed" -ge "$READ_MAX" ]`.
- [x] 2.2 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a clock exactly at the wait has not passed it`. Requirement: `each download read is bounded by a timeout`. Verification: fails on a copy with `[ $((SECONDS - grew_at)) -ge "$READ_WAIT" ]`.
- [x] 2.3 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a clock one second ahead of the polls reports the polls`. Requirement: `each download read is bounded by a timeout`. Verification: fails on a copy that always sets `READ_TOOK=$elapsed`.
- [x] 2.4 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a clock two seconds ahead of the polls reports the clock`. Requirement: `each download read is bounded by a timeout`. Verification: fails on a copy that compares with `waited + 2`.
- [x] 2.5 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / the blocks are read once after each pause`. Requirement: `each download read is bounded by a timeout`. Verification: fails on a copy with a second `blocks_of "$1"` after the sample.

## 3. Documents

- [x] 3.1 [after: 2.5] `CLAUDE.md`: the paragraph on the `BASH_ENV` tests says what the fake clock records and checks, in words that match the code. `CHANGELOG.md`: an entry without a version, since `plugin/` does not change. `README.md`: test counts. Verification: content review.
