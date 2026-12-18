## Problem

The first verify round of MacHelpdesk/mac-dropbox#56 (issue comment 7833587473) found fourteen in-scope problems in the two earlier changes (`idd-56-read-progress`, `idd-56-fix0`):

- The stderr line of a read that could not be stopped now carries the seconds it ran and the limit that stopped it, but no requirement states that form, and no test reaches the path of a read that survives TERM and KILL.
- After a slow `stat`, both stop conditions can hold at the same check. `read_one` then always reports no growth, even when the upper limit came first, while the requirement says whichever comes first.
- Several tests tagged with Examples do not exercise them: the test for a read that grows and then stops passes when growth tracking is removed; the test for a partly downloaded file drops the `online_only_file=` lines before comparing, so the order the Example states is not checked; the upper-limit tests pin one exact second where the Examples allow a range.
- Clauses of the requirement have no test at all: the clock-based no-growth check (removing it changes no test result), leading zeros and an empty value in `DROPBOX_FIX_READ_MAX`, and a `%b` that is not a whole number.
- The skill's Terminal waiting rule gained a note on how long a growing read can last, with no requirement behind it, and it does not say that the Terminal route cannot change the limits.
- Documents claim more than was measured (`online_only_allocated_bytes` greater than 0 "means a file is half downloaded"), carry an unmeasured line in a sample output and stale test counts, and do not say that the clock-based limits wait for `stat` to return and count the time the Mac is asleep.

## Root Cause

The tests of the two earlier changes were written against the code as it was, not against what each Example states, and the requirement text did not follow every output the code was changed to print.

## Proposed Solution

- `read_one`: when both conditions hold at the same check, compare the two deadlines on the clock and report the one that came first; the same second counts as no growth.
- Requirement `each download read is bounded by a timeout`: state the line of a read that could not be stopped, the rule for both conditions at one check, that the checks run between `stat` calls (#59), that the clock counts time asleep (#61), and that an empty `DROPBOX_FIX_READ_MAX` is a usage error. Tighten the Example for a read that grows and then stops (the stop line reports 4 to 6 seconds). New Examples: a slow `stat` with no growth, both limits passed, leading zeros, an empty upper limit, a `%b` that is not a whole number, a read that cannot be stopped.
- Tests: a `%b` stub that prints a value that is not a whole number; a `BASH_ENV` file that makes `kill` report a read as still running after TERM and KILL; the upper-limit tests check a range of seconds; the partly-downloaded test compares the whole stdout.
- Skill: a requirement and an Example for the Terminal waiting rule, which also says that the Terminal route always runs with the default limits; the Step 2 row for `online_only_allocated_bytes` says what the value shows without claiming a half-finished download.
- README and CHANGELOG: the same wording, the sample line marked as an illustration, current test counts, and the limits' caveats.

## Non-Goals

- Bounding `stat` itself (#59), validating `DROPBOX_FIX_READ_WAIT` (#60), excluding time asleep from the clock (#61), merging the `%b` read into the scan's `stat` (#62).
- Measuring on a real Mac whether allocated blocks grow during a read (#57).

## Success Criteria

- `bash tests/test_local.sh` passes, including the new Examples; the Example for both limits passed fails before the change to `read_one`.
- `bash tests/test_skill_use.sh` passes, including the Example for the Terminal waiting rule.
- `spectra validate idd-56-fix1` passes.

## Impact

- Affected specs: dropbox-local-files, dropbox-use-skill
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
  - New: none
  - Removed: none
