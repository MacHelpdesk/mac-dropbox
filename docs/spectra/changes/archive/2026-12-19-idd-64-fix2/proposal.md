## Problem

Verify round 2 of MacHelpdesk/mac-dropbox#64 (issue comment 7844684799) left seven in-scope problems, none blocking:

- Seven tests of `download` still check the seconds of a stop line on the real clock (progress, stop line, upper limit, grows then stalls, the two slow-stat tests, `%b` that is not a whole number). Their ranges accept wrong limits on a fast machine and may fail on a busy one; the two slow-stat tests do not prove a single poll, because the first sample can come before the read has started. This is issue item 8 again: round 1 named three of them, round 2 named the next.
- The fake clock's wait for a started read leaves its success mark when the wait runs out, and it waits for any read, not the read of the file being sampled.
- The test of a read that ends during the pause ends the read before `read_one`'s `sleep 1` runs, while its Example, the CHANGELOG and CLAUDE.md say the read ends after the pause has begun.
- The sentence added in round 1 says "the sums of allocated bytes below"; both sums are specified above it, and only `still_online_only_allocated_bytes` is read after a read has ended. CLAUDE.md says "two sums".
- `secs_of` reads only the first matching line, so a repeated stop line would pass.

## Root Cause

Round 1 moved only the tests it named to the fake clock and kept the rest on the real clock with ranges, so the same kind of assertion came back each round.

## Proposed Solution

- Move every remaining stop-line seconds check of `download` to the fake clock and compare the exact line and the number of lines. Real-clock checks that stay are wall-time bounds on how long a run takes (`took`), not the seconds of a stop line.
- The fake clock waits for the read of the file being sampled (`read_one`'s `$1`), leaves `fake_clock_late` when the wait runs out (`fake_clock_ran` then fails), and records every sample. The two slow-stat Examples run on the fake clock with a sample cost of three seconds and check exactly one sample.
- The progress Example expects one exact stop line for each read of `hang.pdf` (pass 2 reads it again).
- The Example of a read that ends during the pause, the test, the CHANGELOG and CLAUDE.md say the same thing: the read ends after `read_one`'s loop has seen it running and before its first pause.
- The requirement sentence names the stop line of a stopped read and the `still_online_only_allocated_bytes` sum.
- `secs_of`, `in_range` and the stub's `slow_stat` are removed; nothing uses them any more. The stub comment says which reads record their end (a read past the hang branch, also when TERM ends it, not when KILL does).

## Non-Goals

- Pinning the clock comparisons of `read_one` (`-gt` against `-ge`, the clock used only when it is more than one larger): #66.
- Bounding `stat` itself (#59), validating `DROPBOX_FIX_READ_WAIT` (#60), the clock and sleep (#61), the scan's `%b` read (#62), measuring on a real Mac (#57).

## Success Criteria

- `bash tests/test_local.sh` and the other suites pass; the 22 mutants of the earlier rounds all still fail the tests that target them.
- `spectra validate idd-64-fix2` passes.

## Impact

- Affected specs: dropbox-local-files
- Affected code:
  - Modified: tests/test_local.sh, CHANGELOG.md, CLAUDE.md, README.md
  - New: none
  - Removed: none
