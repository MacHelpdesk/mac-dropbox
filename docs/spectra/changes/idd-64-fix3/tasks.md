## 1. Fake clock

- [ ] 1.1 In `tests/test_local.sh`, `fake_clock_env`'s trap appends the file's name to `fake_clock_reads` when it sees `read_one`'s `READ_PID=$!`; before a sample it waits until `read_started` lists the file at least as many times as `fake_clock_reads` does (at most `FAKE_START_TICKS` times 0.05 seconds, then `fake_clock_late`); at a sample it reads `SECONDS` back after setting it and leaves `fake_clock_set` when the value is at least 1000 (the fake clock starts there). `fake_clock_ran` fails when `fake_clock_reads` or `fake_clock_set` is missing. A helper `one_stop_line` checks that `$T/stderr` has one stop line in all. Requirement: `each download read is bounded by a timeout`. Verification: without the assignment of `SECONDS` every fake-clock test fails on `fake_clock_ran`; with the dd stub delayed only on a file's second read and a short `FAKE_START_TICKS`, the progress test fails on `fake_clock_ran`.

## 2. Tests

- [ ] 2.1 [after: 1.1] The 14 fake-clock tests with one read use `one_stop_line`. Requirement: `each download read is bounded by a timeout`. Verification: a mutant that prints a second stop line with other seconds fails each of them, and a mutant without the `made` check fails the test tagged `a read that grows and then stops is stopped after the wait`.
- [ ] 2.2 [after: 1.1] The test tagged `hanging read stopped after two seconds` runs on the fake clock and checks two stop lines, each exactly 2 seconds, besides its other checks; the test tagged `progress lines name each read and its result` expects two reads and two stop lines. Requirements: `each download read is bounded by a timeout`, `download reads online-only files until none remain`. Verification: a mutant that stops each read after four seconds fails the first; a mutant without the `made` check fails the second.

## 3. Documents

- [ ] 3.1 [after: 2.2] `CHANGELOG.md` 0.10.4: dated 2026-12-19; which fake-clock tests compare the whole stop line and which its start, that each counts all stop lines, the five wall-time bounds left on the real clock, the per-read wait and `fake_clock_set`. `CLAUDE.md`: the poll sentence (the sum after each read has ended or could not be stopped); the fake clock's per-read wait, `fake_clock_reads`, `fake_clock_set`, `one_stop_line`. `README.md`: test counts and date. Verification: content review.
