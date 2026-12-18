## Problem

The first change for MacHelpdesk/mac-dropbox#56 (`idd-56-read-progress`) counts both read limits in one-second polls, and each poll now also runs a synchronous `stat`. When `stat` is slow, every poll takes longer than a second, so `DROPBOX_FIX_READ_MAX` (3600 "seconds") and the offline stop after three timeouts (about 15 minutes) stretch in proportion. Its tests also cover only a file that always grows and one that never grows; the new branch — a read stopped `DROPBOX_FIX_READ_WAIT` seconds after its last growth — has no test that fails when it breaks.

In the dropbox-use skill, the `stopped=timeouts` paragraph still says the limit may be raised and the run repeated, without the ask-first rule the new paragraph sets for the same act, and the Terminal section's wait budget is derived from the old fixed 300-second read limit. The first change also said that the Terminal runner passes only `DROPBOX_FIX_RUN_DIR` and `DROPBOX_FIX_PAUSE`: the runner inherits its own environment and sets those two and `DROPBOX_FIX_TOOL`; it runs in a new Terminal shell (`do script`), so variables set on Claude's side do not reach it.

## Root Cause

`read_one` compares `waited` (the number of polls) with both limits and never reads the clock. The tests for the change were written for the two ends of the growth behaviour only.

## Proposed Solution

- `read_one` also measures the time since the read started and since the blocks last grew with the shell's clock (`SECONDS`), and stops the read when that time has passed a limit, whichever measure gets there first. The reported seconds are the poll count, or the clock when it is more than a second larger. With a fast `stat` the poll count reaches a limit first, so the existing exact progress lines do not change.
- New Examples: a read whose blocks grow and then stop is stopped `DROPBOX_FIX_READ_WAIT` seconds after the last growth; a read whose `stat` is slow is stopped at the upper limit after its first poll instead of after `DROPBOX_FIX_READ_MAX` polls.
- Skill: the `stopped=timeouts` paragraph says raising either limit needs the user's consent asked anew; the Terminal wait budget notes that a read that keeps growing can take up to about 3600 seconds, after which the wait ends first; the verification table records that `local-status` printed `online_only_allocated_bytes=226492416` (442,368 blocks × 512, as `stat` showed) on a partly downloaded online-only file on 2026-12-18, which measures the field and not growth during a read.
- CHANGELOG states the runner's environment correctly.

## Non-Goals

- Bounding the `stat` call itself (a `stat` that never returns): MacHelpdesk/mac-dropbox#59.
- Checking the format of `DROPBOX_FIX_READ_WAIT`: MacHelpdesk/mac-dropbox#60.
- Changing the archived proposal of `idd-56-read-progress`; this proposal records the correction.

## Success Criteria

- `bash tests/test_local.sh` passes, including the Examples tagged `spec-example: dropbox-local-files / a read that grows and then stops is stopped after the wait` and `spec-example: dropbox-local-files / a slow stat does not stretch the upper limit`; both fail before the change to `read_one` (the first fails when `read_one` stops updating its last block count).
- `bash tests/test_skill_use.sh` passes, including the Examples for the timeouts paragraph and the measured verification row.
- `spectra validate idd-56-fix0` passes.

## Impact

- Affected specs: dropbox-local-files, dropbox-use-skill
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md
  - New: none
  - Removed: none
