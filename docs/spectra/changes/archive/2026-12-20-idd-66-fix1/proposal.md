## Problem

Verify round 1 of MacHelpdesk/mac-dropbox#66 (issue comment 7870532195) left ten in-scope problems, none blocking; the script is not affected:

- The check of the `%b` reads compares totals: two reads after one pause and none after the next pass it, and so does a second read written as another `now=` line.
- The fake clock sets `SECONDS` before every command, but `SECONDS` goes on counting real time, so a second that ticks before `read_one` reads it makes the tests at the edge of a limit fail on the unchanged script.
- No test has the clock exactly one second past the wait, so a check that waits one second longer passes.
- The `%b` read before the read starts costs no time on the fake clock, so a script that counts it toward the limits passes.
- Marks in separate files do not show order: the jumps are only counted, a missing `READ_PID=$!` ends the script inside the trap, and a read that ends by itself is reported as a command the trap did not see.
- Three sentences do not match the harness.

## Root Cause

The harness grew mark by mark. Each mark is a file that says something happened, not when, and the clock still rests on a variable that bash moves by itself.

## Proposed Solution

- The fake clock unsets `SECONDS`, which makes it a plain variable in bash, and before every command checks that it holds the value set last.
- One log in order (`jump`, `first`, `read`, `pause`, `sample`, `blocks`, `end`) replaces the five mark files; `fake_clock_ran` follows it.
- The `%b` read before the read starts takes `FAKE_SAMPLE_COST` too.
- `a slow stat does not stretch the wait` uses a wait of three seconds, one below the clock at its first check, and says that the slow `stat` before the read does not count. `the blocks are read once after each pause` also names the stop line.

## Non-Goals

- The wall-time bounds of two tests on a busy machine: #69.
- `plugin/` does not change.

## Success Criteria

- Every mutant of this issue fails the test that targets it: the five of the first round, two reads after one pause and none after the next, a sample before the pause, one second more on the wait, the start counted from before the first `%b` read, and a second `now=` read when the first gives nothing.
- With 1.1 seconds between the trap and each reading of the clock, the unchanged script passes.
- `spectra validate idd-66-fix1` passes; all suites and `swift test` pass.

## Impact

- Affected specs: dropbox-local-files
- Affected code:
  - Modified: tests/test_local.sh, CHANGELOG.md, CLAUDE.md, README.md
  - New: none
  - Removed: none
