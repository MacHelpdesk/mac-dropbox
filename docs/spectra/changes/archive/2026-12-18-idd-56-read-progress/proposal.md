## Problem

`dropbox-fix.sh download` stops every read after `DROPBOX_FIX_READ_WAIT` seconds (default 300), whatever the file's size and whether the download is moving. On 2026-12-18 a single online-only file of 391,376,896 bytes was stopped at 300 seconds; the output was `downloaded=0`, `still_online_only=1`, exit 2, and nothing showed that about a quarter of the file was already on the Mac (180,224 allocated 512-byte blocks, about 88 MiB, measured after a second, interrupted run). With only one file, the run ended after its first pass. The dropbox-use skill gives no rule for this case: whether the same consent covers a second run with a larger limit is not written down.

## Root Cause

- `read_one` in `plugin/scripts/dropbox-fix.sh` stops a read after a fixed number of seconds. It never looks at the file while the read runs, so a read that is making progress and a read that is stuck are treated the same. `dd` itself shows no progress: a read of an online-only file waits until File Provider has the data.
- Another pass starts only when the previous pass made a file local (`download reports files still online-only when its retries end`). A single large file that timed out makes nothing local, so it is read once.
- `local-status` and `download` decide by the dataless flag alone and count whole files, so a file that is partly on the Mac looks exactly like one that is not on it at all.

## Proposed Solution

- While a read runs, `download` reads the file's allocated blocks (`stat -f %b`, metadata only) once a second. The read is stopped when `DROPBOX_FIX_READ_WAIT` seconds have passed since the later of its start and the last time the blocks grew, or when the new `DROPBOX_FIX_READ_MAX` seconds (default 3600) have passed since its start. When the blocks do not grow or cannot be read, the read stops after `DROPBOX_FIX_READ_WAIT` seconds as before, so an offline run still stops after three timeouts of 300 seconds. Stopping still sends TERM, waits a bounded time, then KILL.
- The stderr line for a stopped read says which limit stopped it and how many bytes the file's blocks hold, out of its size.
- `local-status` prints `online_only_allocated_bytes=` and `download` prints `still_online_only_allocated_bytes=` (blocks × 512), so a partial download is visible.
- Step 3 of the dropbox-use skill tells Claude to report that number when a run ends with files still online-only and no `stopped=` line, and to ask the user before running again with a larger limit.

This removes the first and third causes. The second (the retry rule) is left as it is: with the first fixed, a file that keeps downloading finishes within its read; a read that stalls midway is tracked separately (MacHelpdesk/mac-dropbox#58).

The benefit rests on a premise that is not measured: that the allocated blocks of an online-only file grow while it is read. On 2026-12-18 only points with no read running were measured (180,224 blocks in the morning, 442,368 at 14:09, unchanged over 20 seconds at 14:11). If the blocks do not grow during a read, the new behaviour is the old one plus the new lines and the upper limit. The real-machine check is MacHelpdesk/mac-dropbox#57.

## Non-Goals

- Changing the retry rule (`made > 0`) — #58.
- A limit that depends on the file's size: it would need a download speed, measured only once (about 0.3 MB/s on 2026-11-14), and it would make an offline run with a large file take longer to stop.
- Changing `Sources/` (the Terminal runner): it passes only `DROPBOX_FIX_RUN_DIR` and `DROPBOX_FIX_PAUSE` to the download it runs, so that route uses the defaults; no new signed release is needed.
- Bounding each `stat` call. `stat` runs synchronously here as it already does in `scan` and after every read; a `stat` that never returned would hang those just as much. Tracked as a separate issue.

## Success Criteria

- `bash tests/test_local.sh` passes, including the Examples tagged `spec-example: dropbox-local-files / <title>` for a growing file that finishes after `DROPBOX_FIX_READ_WAIT`, a growing file stopped at `DROPBOX_FIX_READ_MAX`, an invalid `DROPBOX_FIX_READ_MAX`, and the updated output keys; the existing Example `hanging read stopped after two seconds` passes unchanged.
- `bash tests/test_skill_use.sh` passes, including the Example for the new Step 3 guidance.
- `spectra validate idd-56-read-progress` passes.

## Impact

- Affected specs: dropbox-local-files, dropbox-use-skill
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CLAUDE.md, CHANGELOG.md, plugin/.claude-plugin/plugin.json
  - New: none
  - Removed: none
