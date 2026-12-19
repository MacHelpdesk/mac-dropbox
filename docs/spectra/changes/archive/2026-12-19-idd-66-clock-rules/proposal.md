## Problem

MacHelpdesk/mac-dropbox#66: `read_one` in `plugin/scripts/dropbox-fix.sh` has clock rules that no test can be relied on to catch when they break. On `c842468`, five mutants pass all 16 fake-clock tests:

- the upper limit counts as passed when the clock is exactly at it (`-ge` for `-gt`);
- the wait counts as passed when the clock is exactly at it;
- the stop line always takes the clock's seconds;
- the stop line takes the clock's seconds only when it is three or more ahead of the polls;
- the blocks are read twice after each pause.

Verify round 5 of #64 also left four remarks on the fake clock: two sentences say more than the code does, the harness shows one jump of the clock and not one before each read, and its check of `SECONDS` reports a false alarm when the shell is held up for two seconds between setting and reading it.

## Root Cause

The tests use a sample cost of 0 or 3 seconds. With 0 the clock equals the polls, and the polls reach a limit first; with 3 the clock moves four seconds a poll and the limits used (3, 5, 6, 7) are not multiples of four, so the clock is never exactly at a limit and never one or two ahead of the polls. No test counts the `%b` reads of a running read.

## Proposed Solution

- Five Examples under `each download read is bounded by a timeout`, one test each: the clock exactly at the upper limit, exactly at the wait, one second ahead of the polls, two seconds ahead, and one `%b` read after each pause. The requirement text does not change: it already states these rules.
- The `stat` stub records every `%b` read; the fake clock records each jump, and the `%b` reads and samples of each stopped read. `fake_clock_ran` checks one jump for each read and one `%b` read for each sample.
- The check of `SECONDS` allows the seconds `date` saw pass, not a fixed second.
- The comment of `fake_clock_env`, CLAUDE.md, README.md and CHANGELOG.md say what the harness does.

## Non-Goals

- `plugin/` does not change, so the version stays 0.10.4.
- `pgrep` and invalid UTF-8 in process arguments: #68.

## Success Criteria

- Each of the five mutants fails the test that targets it, and the unchanged script passes them all.
- A harness that jumps only before the first read, or that does not see `stop_read`, fails on `fake_clock_ran`; a shell held up for 2.3 seconds between setting and reading `SECONDS` does not.
- `spectra validate idd-66-clock-rules` passes; all suites and `swift test` pass.

## Impact

- Affected specs: dropbox-local-files
- Affected code:
  - Modified: tests/test_local.sh, CHANGELOG.md, CLAUDE.md, README.md
  - New: none
  - Removed: none
