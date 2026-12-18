## Problem

The second verify round of MacHelpdesk/mac-dropbox#56 (issue comment 7834730805) left nine in-scope findings, now MacHelpdesk/mac-dropbox#64:

- `read_one` checks that the read is running, pauses one second and then samples `%b` without checking again. A read that ends during the pause gets one more `stat` (five runs out of five with a read of about half a second), so a `stat` that hangs (#59) also holds up a read that has already ended.
- The skill's Terminal waiting rule and its requirement say that the Terminal route always runs with the default limits. The runner passes the environment of the shell Terminal opens (`Runner.swift`, `currentEnvironment()`), so limits the user sets in their own shell startup files apply there.
- Three tests do not tell right from wrong: the test of a read that cannot be stopped passes when the line always says no growth or prints `DROPBOX_FIX_READ_WAIT` as the seconds; the test of both limits passed reaches that branch only because the stat stub counts the scan's `%b` read as growth (with that read removed, as #62 proposes, deleting the branch passes); the test of `DROPBOX_FIX_READ_MAX=08` stops on no growth after two seconds and passes when the upper limit is ignored.
- No test for `DROPBOX_FIX_READ_MAX=0`, nor for the two sums of allocated bytes when `%b` is not a whole number.
- Two tests assert seconds at the very edge of their Example (exactly 2, or 3 to 6 where the Example says three or more).
- CHANGELOG 0.10.3 says a read stops on no growth after the Mac wakes; when the sleep also passed the upper limit, the stop names the limit that came first. README and the skill's verification table call the measured file half downloaded and do not say when the 88 MiB was measured.

## Root Cause

The stat stub counts every `%b` read as growth, including the reads before the read starts, so tests depend on how many such reads the script makes. The tests of the stop lines use values where the expected seconds equal the wait. Tests of the clock-based rule for both limits use the real clock, which cannot hit an exact second. The wording of the Terminal rule was written from what Claude can change, not from what the runner passes.

## Proposed Solution

- `read_one`: after the one-second pause, leave the loop when the read has ended, before sampling `%b`.
- Stubs: growth is counted only once the file's own read has started (a list of files whose read started, written by the `dd` stub for every read); `slow_stat` uses the same list. New knobs: a read that ends after about half a second, and a count of `%b` reads of a file after its read ended.
- A `BASH_ENV` file sets a fake clock through a DEBUG trap: each one-second pause adds one second to `SECONDS`, each `%b` sample three. The three Examples for both limits passed (upper limit first, wait first, same second) use it, so their seconds are exact.
- Tests of the stop lines use values where the expected seconds differ from the wait and from the upper limit, and compare the seconds as numbers with a lower bound from the Example and room above.
- Requirement `each download read is bounded by a timeout`: no sample after the read has ended; Examples adjusted to the new stub and new ones for a read that ends during the pause, the upper-limit form of a read that cannot be stopped, an upper limit of 0, and the wait or the same second coming first. Requirement `local-status reports online-only files by the dataless flag`: an Example for a `%b` that is not a whole number.
- Skill: the Terminal waiting rule says the route usually runs with the default limits, that Claude cannot change them, and that limits set in the user's own shell startup files apply.
- README, the skill's verification table, CHANGELOG (0.10.3 corrected, 0.10.4 added), CLAUDE.md (the fake clock among the DEBUG-trap tests), version 0.10.4.

## Non-Goals

- Bounding `stat` itself (#59), validating `DROPBOX_FIX_READ_WAIT` (#60), excluding time asleep from the clock (#61), removing the scan's `%b` read (#62), measuring on a real Mac whether allocated blocks grow during a read (#57).
- The terminal-route subcommands are being renamed in MacHelpdesk/mac-dropbox#50; nothing here names them in new text.

## Success Criteria

- `bash tests/test_local.sh` and `bash tests/test_skill_use.sh` pass, including the new Examples; the new or changed tests fail on the mutations listed in each task.
- `spectra validate idd-64-stat-terminal-tests` passes.

## Impact

- Affected specs: dropbox-local-files, dropbox-use-skill
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md, plugin/.claude-plugin/plugin.json
  - New: none
  - Removed: none
