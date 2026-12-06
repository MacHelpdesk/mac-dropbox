## Why

The fourth verify round of MacHelpdesk/mac-dropbox#33 still found eight blocking defects; half of them were more path and file checks written in bash, and two were new demands. On 2026-12-06 the maintainer narrowed the Terminal route to a fixed contract: the runner reads and writes only in the 700 run folder it was given, inside a 700 runs folder, and any ACL entry is refused, read or write alike; only other accounts are guarded against. Two Terminal downloads are kept apart by a lock, the second refused. The four ordinary bugs of round 4 are fixed as well.

## What Changes

- The contract replaces the chain of path checks: the runs folder and each run folder must be the user's own, mode 700 and without any ACL entry; folders above are not checked, the safe-character and per-file owner and mode checks are gone, and the runner writes nothing in a folder outside the contract.
- Every intermediate file of a Terminal run stays in its run folder (scan lists, work lists, output, messages); the time of the last read is kept in the runs folder, and only the Terminal route keeps it.
- A lock folder `runs/lock` (pid and run id) allows one Terminal download at a time; a second launcher exits 9 and a second runner records exit code 9; a stale lock is recognised by its pid and removed.
- Ordinary fixes: `stopped` is set before the first `fileproviderd` check and that check runs only after a wait; the pause is read as decimal; `dd` sends its output to `/dev/null` and the read time is taken before the record is written; list reads are counted and the result is built and checked before it is printed; an empty `stopped=` is reported as `unknown`; `messages` that is not a regular file is refused; a claim that is not a symbolic link is left untouched, and a cancel that cannot clean up keeps the marker and the claim.

## Non-Goals (optional)

- Checks of the folders above the runs folder, and guarding against processes of the same user.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: the contract, the lock, the runner's order of checks, terminal-result and terminal-cancel, pacing across runs only through the runner, counted list reads, and the old download requirements updated for the stop reasons.
- `dropbox-use-skill`: exit code 9, Step 0 notes and the contract and lock in the Terminal section.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh
- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
- Affected tests: tests/test_local.sh, tests/test_skill_use.sh
