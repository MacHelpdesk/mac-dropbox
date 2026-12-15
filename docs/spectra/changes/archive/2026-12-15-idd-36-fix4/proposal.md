## Summary

Write down what verify round 2 of MacHelpdesk/mac-dropbox#36 changed in the Terminal route: where the checked copy of the installed `dropbox-run` is made, what a run lock that cannot be taken means, when a signal reaches the tool, how a run is removed, how `terminal-result` looks names up and prints, the tool's own umask, how `install-tool` renames and cleans up, what a pause cut short exits with, and which exit code tells the skill that an installed tool could not be prepared. It also records two wordings of the hook reminders that were changed in the spec without a change when `main` was merged in.

## Motivation

Round 2 of the verification of #36 reported 17 findings (16 blocking, one about the tests). They were fixed in the code and the Swift tests first; the specs, the skill and the bash tests still described the earlier behaviour in these places:

- The checked copy was made under `$TMPDIR`, which another account may be able to write to: the name checked and the name started were not bound to one object.
- A run lock that could not be taken still ran what belongs under it.
- The wrapper set its traps after it had started the tool, and `launch` could report a held lock, a failed `bash -n` or a failed start although a signal was already waiting.
- Removing a run could leave it without its claim or without its marker; a link in place of one of the run's files was removed.
- `terminal-result` took a name that could not be looked up as absent, refused an exit status of more than five digits, and built a second copy of a large result.
- A umask that takes the owner's own bits away left new folders and a new lock file unusable.
- `install-tool` used `mv`, which moves the download into a folder that appears at the destination after the check, and left its download behind when interrupted.
- A signal during a pause could publish 143 instead of 1, and a paced download with a pause of 0 did not ask `pace wait`.
- An installed tool whose checked copy could not be prepared exited 10 without a next step that applies.
- An interrupted scan left the `find` it had started running.
- A FIFO in place of the pacing record stopped the download although it can be removed.
- The skill's `interrupted=yes` branch measured again without naming the `scan_errors=` rule.

While the tests for the wrapper were written, a further loss was measured and is part of this change: a signal sent right after the wrapper forked the tool was lost more often than not (37 of 60 in a direct measurement), because bash 3.2 does not hold signals back across a fork and the child, still a copy of the shell, takes the signal in the copied trap.

When `main` (0.8.2, hooks that only remind) was merged into the branch, the two reminder requirements of `skill-trigger-hooks` were edited in the spec directly so that they name the Terminal route. That edit had no change; it is recorded here as it stands.

## Proposed Solution

- `dropbox-local-files`, six requirements modified:
  - The run folder requirement: the tool sets its own umask; the scan runs in its own process group and the group is stopped when the launch is interrupted; the script is handed over after the parent closed its read end; a waiting signal decides the exit code at every decision point; a removal needs the run lock.
  - The runner requirement: without the run lock nothing is claimed, exit 8. The Example of the read left behind states how the test now makes sure that only the read holds the lock.
  - The `terminal-result` requirement: found, absent and failed lookups; an exit status of any number of digits within 4096 bytes; a pid parsed on its own; the result written piece by piece; a run that cannot be removed stays whole and can be read again.
  - The `terminal-cancel` requirement: the closed list of what makes removal remove nothing; the claim put back when the marker cannot go; no run lock is exit 1.
  - The pacing requirement: `pace wait` asked with a pause of 0; what is removed in place of the record and what is not; a pause cut short is exit 1 whichever way the shell notices it.
  - The tool requirement: the copy is made under `~/.local/share/mac-dropbox`; the four cases of exit 1; what every exit 10 names; the wrapper's traps, the kept signal and the wait until the child is the tool; `rename(2)` and the cleanup of the download in `install-tool`.
- `dropbox-use-skill`, two requirements modified: the exit 1 row for an installed tool that could not be prepared (stop, no `install-tool`, no Finder); `interrupted=yes` measured with the `scan_errors=` rule of Step 2; a verification-table row for this round that says what only tests with stand-ins cover and what no test reaches.
- `skill-trigger-hooks`, two requirements recorded as they already stand in the spec (the reminder for a Dropbox working directory and the tool reminder): both say that a process whose policy is `off` or `default` cannot download by itself, that the skill then downloads through Terminal.app, and that Finder is asked for only when that does not work.

## Non-Goals

- Passing on a signal that the wrapper was started ignoring (SIGINT of a command a shell runs in the background). The disposition is the caller's; the wrapper cannot tell an ignored signal from none. The spec and the skill say so instead of claiming it.
- Removing a `tool.XXXXXX` folder left behind by a wrapper that was ended with SIGKILL. Nothing clears it later; it is listed as not covered.
- Checking the folders on the way to the install folder level by level (decided against on 2026-12-06). The checked copy now lives in that folder; an install folder that another account can write to is inside that decision.
- Running any of this on a real Terminal and Dropbox. Everything here was checked in tests with stand-ins only, and the verification tables say so.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`, `skill-trigger-hooks`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore/CLI.swift, Sources/DropboxRunCore/Launch.swift, Sources/DropboxRunCore/Pace.swift, Sources/DropboxRunCore/Posix.swift, Sources/DropboxRunCore/Process.swift, Sources/DropboxRunCore/Result.swift, Sources/DropboxRunCore/Runner.swift, Sources/DropboxRunCore/Runs.swift, tests/DropboxRunCoreTests/DropboxRunCoreTests.swift, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
