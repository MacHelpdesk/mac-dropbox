## Why

The third verify round of MacHelpdesk/mac-dropbox#33 found seven blocking defects and five medium ones in the Terminal route. On 2026-12-06 the maintainer decided three questions: guard against other accounts only and treat processes of the same user as trusted; stop on `fileproviderd` by its pid only, with that reason taking precedence; and keep the 180-second pause between two Terminal runs as well.

## What Changes

- The skill applies one ordered, closed table after a Terminal run; Finder case 4 needs a complete `local-status` after the second run; a launcher that found nothing online-only does not count as a run; a direct `download` that exits 0 is measured again, and one that exits 5 asks for the Terminal route first.
- The scan counts the listing as one error and checks every list write and read; a list failure during `download` prints no summary and exits 1.
- The runs folder is created level by level inside checked parents, never re-moded, and refused when a level is a symbolic link; lookups create nothing; ACL checks fail closed and cover deleting; scan lists live in the runs folder.
- Cancelling keeps the cancel claim until the rest is removed; claims are read back; the launcher cancels or reports the run when interrupted.
- `stopped=` reasons are ranked (`fileproviderd_restarted`, then `read_not_stopped`, then the others); a read that cannot be stopped stops the batch; a second run waits after the first run's last read.
- The runner checks the handoff files' type and content, keeps `output` and `messages` apart and records its pid; `terminal-result` reads everything before printing, reports `stopped=`, `interrupted=yes` and a run removed while waiting.
- A relative `-` path is a folder; the documentation states the trust boundary and both measured Terminal tries consistently.

## Non-Goals (optional)

- Guarding against processes of the same user that swap files between a check and its use.
- Reading the `fileproviderd` log for `cannot recover - exiting fpd`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: scan error count, the dash path, the runs folder and its checks, the runner's checks and outputs, terminal-result and terminal-cancel, ranked stop reasons and the pause across runs.
- `dropbox-use-skill`: the ordered table after a Terminal run and Finder case 4.
- `skill-trigger-hooks`: the terminal-result example uses a run id.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh
- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
- Affected tests: tests/test_local.sh, tests/test_skill_use.sh, tests/test_hooks.sh
