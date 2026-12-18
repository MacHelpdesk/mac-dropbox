## Problem

Verify round 1 of MacHelpdesk/mac-dropbox#64 (issue comment 7842564787) found fifteen in-scope problems in `idd-64-stat-terminal-tests`, none blocking:

- The new sentence of `each download read is bounded by a timeout` says the blocks are not read once the read has ended; the stop line and the sums read them after a read by design, and a read can end between the check and the sample.
- The fake clock leaves a mark only when it sees the sample, so a rewritten `sleep 1` in `read_one` fails the tests as a wrong limit, not as a hook that never ran; and the first sample can come before the `dd` stub has recorded that its read started.
- The test of a read that ends during the pause does not make the read end during the pause; a read that ended before the loop began passes without the fix.
- The seconds of the upper-limit tests are ranges that accept a wrong limit (`08` read as 9, a limit raised to the wait plus one); the two tests of a read that cannot be stopped accept seconds that include stopping it.
- The tests of a `%b` that is not a whole number cannot tell "this file adds 0" from "the sum is reset", and do not look at stderr.
- The stub's read marks are kept per file name, not per read; three tests still use `[456]s`.
- The Terminal rule says limits the user has "set" apply, where only exported ones reach the runner, and it does not say this was read from the code. CHANGELOG 0.10.3 dates the quarter wrongly and 0.10.4 does not mention the fast-failure side effect; the archive step dropped the final newline of both main specs.

## Root Cause

The tests of the first change relied on the real clock and on process start-up order in places where the Example names an exact second or an order of events, and the spec sentence described the intent of the poll in the words of an absolute rule.

## Proposed Solution

- Requirement `each download read is bounded by a timeout`: the poll checks the read after each pause and skips that sample when it has ended; the sentence says that a read ending between the check and the sample is still sampled once, and that the stop line and the sums read the blocks after a read by design.
- Fake clock: one mark for `read_one`'s `sleep 1` (only inside `read_one`, since `stop_read` also sleeps) and one for its sample; the sample first waits, with a bound, until the read has started; the seconds a sample adds can be set to 0. The three upper-limit Examples and the two Examples of a read that cannot be stopped use it and state exact seconds.
- The test of a read that ends during the pause holds the `dd` stub until `read_one`'s first pause begins and lets `read_one` go on only once the read has ended.
- The two `%b` Examples add `good.pdf` with three allocated blocks, ahead of `odd.pdf`, and check that the sum keeps it and that stderr has no arithmetic error.
- The `dd` stub clears a file's end mark when a new read of it starts; the stub comment says growth counts once the file's first read has started. The three remaining `[456]s` checks compare numbers.
- Requirement `the skill's Terminal waiting rule states how long a growing read can last`: exported limits, read from the code and not measured on a real Terminal.
- CHANGELOG: the quarter was measured after the second run (540 s) was interrupted; 0.10.4 mentions the fast-failure side effect and names the tests whose seconds are compared as numbers. Both main specs end with a newline again.
- Two Examples of the first change were rewritten in place on purpose: the stop-line Example widened to a range of seconds, and the Example of a read that cannot be stopped made to grow twice so its seconds differ from the wait. A read that never grew takes the same code path; the stop-line Example covers that read, and none covers it together with a read that cannot be stopped.

## Non-Goals

- Bounding `stat` itself (#59), validating `DROPBOX_FIX_READ_WAIT` (#60), the clock and sleep (#61), the scan's `%b` read (#62), measuring on a real Mac (#57).

## Success Criteria

- `bash tests/test_local.sh` and `bash tests/test_skill_use.sh` pass; each changed test fails on the mutation its task names.
- `spectra validate idd-64-fix1` passes.

## Impact

- Affected specs: dropbox-local-files, dropbox-use-skill
- Affected code:
  - Modified: tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
  - New: none
  - Removed: none
