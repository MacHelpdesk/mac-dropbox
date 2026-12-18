## Problem

Verify round 3 of MacHelpdesk/mac-dropbox#64 (issue comment 7847608739) left nine in-scope problems, none blocking; the maintainer asked for another fix round:

- Four tests whose Examples say "exactly one stop line" count only the lines that match the expected start, so a second stop line with other seconds passes them. Of the 15 fake-clock tests only progress counts every stop line.
- The test of "hanging read stopped after two seconds" checks only that the whole run ends within 15 seconds; a read stopped after four seconds passes it.
- The fake clock waits for a file name in `read_started`, not for each read: a file's second read is satisfied by the mark of its first.
- The progress test takes its expected count from the run itself, so any number of reads of `hang.pdf` passes.
- `fake_clock_ran` shows that the trap matched the two lines of `read_one`, not that `SECONDS` was replaced: without the assignment the nine tests with no sample cost pass on an idle machine.
- CHANGELOG 0.10.4 counts four wall-time bounds left on the real clock; the same requirement has a fifth. It and CLAUDE.md say every stop line is compared whole; seven tests compare its start.
- The requirement sentence says the `still_online_only_allocated_bytes` sum reads the blocks after a read has ended; for a read that could not be stopped the read may still run.
- README and CHANGELOG date 0.10.4 and the last test run 2026-12-18; they are 2026-12-19.

## Root Cause

Fix round 2 compared the seconds of each stop line but kept counting only the matching lines, and it checked the harness by its marks, not by what the marks stand for.

## Proposed Solution

- A helper `one_stop_line` asserts that stderr has one stop line in all (`stopped` or `could not be stopped`); the 14 fake-clock tests with one read use it.
- The hanging-read test runs on the fake clock and checks two stop lines, each exactly 2 seconds; its Example says so. The progress test expects two reads and two stop lines; its Example says two.
- The fake clock counts the reads `read_one` starts (the trap sees `READ_PID=$!`, `fake_clock_reads`) and before a sample waits until `read_started` has as many starts of that file; at a sample it reads `SECONDS` back and leaves `fake_clock_set` when the value is the fake one. `fake_clock_ran` needs `fake_clock_reads` and `fake_clock_set` too.
- The requirement sentence: the stop line reads the blocks after the read has ended; the sum after each read has ended or could not be stopped.
- CHANGELOG 0.10.4 and CLAUDE.md say which tests compare the whole line and which its start, that every one counts all stop lines, and the five wall-time bounds; the dates become 2026-12-19.

## Non-Goals

- Pinning the clock comparisons of `read_one`: #66.
- `pgrep` and invalid UTF-8 in process arguments: #68.

## Success Criteria

- The new mutants (a second stop line with other seconds, no `made` check, each read stopped after four seconds, no assignment of `SECONDS`, a second read that starts late) fail the tests that target them, and the 22 mutants of the earlier rounds still do.
- `spectra validate idd-64-fix3` passes; all suites and `swift test` pass.

## Impact

- Affected specs: dropbox-local-files
- Affected code:
  - Modified: tests/test_local.sh, CHANGELOG.md, CLAUDE.md, README.md
  - New: none
  - Removed: none
