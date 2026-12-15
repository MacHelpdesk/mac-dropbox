## Summary

Write down what verify round 6 of MacHelpdesk/mac-dropbox#36 changed: `terminal-result` waits until its standard output can be written to, looking for a signal meanwhile; a runner that cannot record its process id takes back only the files it made; a run folder whose path holds a backslash is not handed to Terminal; a try that takes the run lock after the limit gives it back; the reason lines of the path check are written with `printf`; and the skill's recovery steps end.

## Motivation

Round 6 of the verification of #36 left 2 blocking findings and 13 to fix in scope:

- With a full pipe that nobody reads as standard output, `terminal-result` blocked in its first write after its last look for a signal: an interrupt did not reach it, and when the pipe was drained it printed the result and exited 0.
- The rollback after a process id that could not be written removed `output` and `messages` whether or not this attempt had made them.
- Whether the runner was still there was judged from the process id of the first look, not of the second.
- Terminal runs the handed-over command with the user's own shell; inside the single quotes of a POSIX shell, a shell such as fish reads a backslash differently, so a run folder whose path holds one could be named wrongly.
- The time limit of the run lock was checked only after a try that failed: a try that succeeded after the limit ran the body.
- The reason lines of the path check were written with `echo`, which with `xpg_echo` set turns a backslash and an `n` into a line break.
- The skill said that any call that exits 1 removes nothing but its own copy; that holds only when the copy could not be prepared. Its recovery steps did not end (a second unlisted exit code; `cancelled=yes` after a cancel that was killed), the two rows for a leftover run differed and named one cause only, the direct `download` had no next step for a summary that could not be written or for files that are online-only again, and it advised "ten-odd" spare seconds.
- Three tests said more than they showed: the scan whose leader has ended, the lock that is let go after the signal, and the interrupted launch with nothing to download.

## Proposed Solution

- `dropbox-local-files`, four requirements modified: the path check (`printf`); the run folder requirement (the backslash; the Examples of the scan whose leader has ended and of the launch with nothing to download say how the fixture orders its steps); the runner requirement (only what this attempt made is taken back); the `terminal-result` requirement (waiting for standard output, the lock taken after the limit, how often a call takes the lock; one Example renamed to what its test shows, two added).
- `dropbox-use-skill`, two requirements modified: the next steps listed above and the verification row.

## Non-Goals

- A test, from outside, that tells the launcher's two branches apart when the scan's leader has ended: where SIGSTOP lands in the launcher's loop cannot be chosen. The test's comment and the verification tables say what a pass shows.
- A test of the second look judging the runner from its own process id: nothing from outside can be placed between the two looks.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore/Launch.swift, Sources/DropboxRunCore/Posix.swift, Sources/DropboxRunCore/Result.swift, Sources/DropboxRunCore/Runner.swift, Sources/DropboxRunCore/Runs.swift, tests/DropboxRunCoreTests/DropboxRunCoreTests.swift, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
