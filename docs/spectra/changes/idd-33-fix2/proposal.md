## Why

The second verify round of MacHelpdesk/mac-dropbox#33 still found five blocking defects, most of them about checking a run folder in `$TMPDIR` by path. On 2026-12-05 the maintainer chose to keep run folders in a private folder under the home folder and to look them up by a run id, and to let a run be cancelled before the Finder step takes over. The maintainer also asked for one file at a time with minutes between files, and for the batch to stop when Dropbox's `fileproviderd` restarts (#34). On the same evening a run started from the working tree finished its downloads (`downloaded=8 still_online_only=0`) but reported exit code 2 with a bash syntax error, because `dropbox-fix.sh` was rewritten while bash was still reading it; the runner must run a fixed copy of the script.

## What Changes

- Run folders live in `~/.local/state/mac-dropbox/runs/<id>` (mode 700; every folder from `/` down must be one no other account can change); the handoff files are read-only; `download-via-terminal` prints `run_id=`.
- The run folder holds read-only copies of `dropbox-fix.sh` and `iopolicy.js`, taken when the run is created and checked with `bash -n`; the runner runs those copies, so editing or updating the plugin does not change a running download.
- The runner claims the run with an atomic symbolic link, checks its folder and the copies before reading anything, and publishes exit code 8 when it refuses.
- New `terminal-cancel RUN_ID`; `terminal-result` takes a run id, refuses linked status files and separates its keys from the download output.
- `download` pauses `DROPBOX_FIX_PAUSE` seconds between reads (180 through Terminal) and stops on a change of `fileproviderd`'s pid.
- Scan errors include `find` and `sort` failures; the skill checks `scan_errors=` before `online_only=0`, states the flow by attempt and exit code, and the verification table records both Terminal tries.

## Non-Goals (optional)

- Running the subcommands on a real Terminal and Dropbox.
- The knowledge-base entry for `fileproviderd` exiting (#34).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: private run folders by id, the runner's claim and checks, `terminal-cancel`, pacing and the `fileproviderd` stop, stricter scan errors.
- `dropbox-use-skill`: `terminal-cancel` in the action lists, the Terminal flow by attempt with pacing and the restart stop, the measured verification row.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh, plugin/scripts/hint.js
- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
- Affected tests: tests/test_local.sh, tests/test_skill_use.sh, tests/test_hooks.sh
