## Why

Verify round 5 of MacHelpdesk/mac-dropbox#33 left eight blocking items and four medium ones, and round 6 found that the security-review HIGH on the folders on the way to the runs folder was not closed. On 2026-12-06 the maintainer decided: a lock left behind is never removed automatically, the user clears it; the lock is released before the result is published and checked again just before Terminal is asked; with no trustworthy `last-read` record a run waits the full 180 seconds; fix this round, then run the subcommands once for real, and only then verify.

## What Changes

- Lock: no automatic reclaim. A lock that exists refuses the launch (exit 9) and the runner (exit_code 9); a lock left behind is named with the commands to check and remove it. The runner releases the lock before it publishes the exit code; the launcher checks before it makes a run and again just before `osascript`.
- `last-read`: `pending` before the first read and the time after each; only a number not in the future is trusted, otherwise the full pause; a record that cannot be written is removed, and the run stops when it cannot be removed; a cut-short pause stops the run.
- The folders on the way: checked from `/` down, each before the next is looked at or created; owners compared by user id; every ACL line must parse as a deny entry; the runs and run folders must be exactly mode 0700; the physical path must equal the checked path.
- Lists are read on a file descriptor whose opening is checked, a last entry without its NUL is an error, and `sort` keeps its temporary files in the scan folder; `osascript`'s error text stays in the run folder.
- `terminal-result` checks every write of its result and finds `stopped=` in the shell; the launcher's `run_id=` line is checked; an interruption cancels the run from the moment its folder exists; an existing claim is never written through and is read back exactly; a cancel removes the claim before the marker.
- The skill lists clearing a lock left behind as a step only the user does.

## Non-Goals (optional)

- Guarding against processes of the same user.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: the lock, `last-read`, the folders on the way, list reading, result writing, the claim.
- `dropbox-use-skill`: the user clears a lock left behind; exit 9 and the full pause in the Terminal section.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh
- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
- Affected tests: tests/test_local.sh, tests/test_skill_use.sh
