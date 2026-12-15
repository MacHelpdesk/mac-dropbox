## Summary

Write down what verify round 3 of MacHelpdesk/mac-dropbox#36 changed in the Terminal route: the wrapper becomes the tool instead of passing signals on to it, the tool removes its own checked copy, `terminal-result` and `terminal-cancel` handle signals, a finished run is read under the run lock and its result files are removed last, `osascript` and `shasum` run by their full paths, the copy folder carries no inherited ACL, and every exit code of the three Terminal subcommands has a next step in the skill.

## Motivation

Round 3 of the verification of #36 (four reviewers) did not pass. What it found, in the terms of the specs:

- A wrapper that stays to pass signals on cannot tell when its child has become the tool: the wait for the child's command line could run out and send the signal into the same moment it was meant to avoid, the status of an interrupted `wait` could be returned instead of the tool's, and a SIGINT passed on to `result` or `cancel` was ignored, because bash starts a background child with SIGINT ignored and only `launch` set it back.
- `launch` still had ways out on which a waiting signal lost (the second lock check, a copy or start that failed, `online_only=0`), and it wrote the script to `osascript` without looking again after starting it. A run lock that could not be taken was reported as a claim of another kind.
- A removal that failed late had already removed the result, so the promise that the result can be read again did not hold; a flag on the runs folder left a run without its marker; putting the claim back after the marker could not go was a second write that could fail too.
- Two `terminal-result` of one run could print a result without its messages; a claim that could not be read was reported as `started=no`; a runner that published its status and ended between two looks was reported as interrupted; the status file had a new limit of 4096 bytes; a long `stopped=` value was decoded in full.
- A scan that printed too much was drained before its process group was stopped.
- A runner that had claimed a run and could not write its pid left the run started for ever.
- The folder of the checked copy could inherit ACL entries that let another account replace the copy after the check; `shasum` and `osascript` were found through `PATH`; the process reading the installed file outlived a wrapper that was interrupted, and was waited for without limit after the time limit; a size or digest that could not be taken was reported as too large or as not matching.
- `install-tool` could not be interrupted while `curl` ran, and printed a second line for a home folder whose path holds a line break.
- The skill had no next step for exit code 10 of `terminal-result` and `terminal-cancel`, for usage errors and interruptions of the two, or for a valid pin with an unusable `DROPBOX_FIX_TOOL`.
- The Example of the checked copy used an install folder of mode 0777, which read as if that setting were protected. It is not: the install folder has the trust of the plugin.

While the tests were written, one more way to lose the copy was found and is part of this change: the wrapper forgot the copy and dropped its traps a few commands before the `exec`, so a signal in between, or an `exec` that failed, left the `tool.XXXXXX` folder behind. The wrapper now keeps both until the `exec` itself.

## Proposed Solution

- `dropbox-local-files`, six requirements modified:
  - The run folder requirement: `/usr/bin/osascript` and the test seam `DROPBOX_FIX_OSASCRIPT`; the 4096-byte limit of the scan's output and the immediate stop of its group; the list of points where a waiting signal decides; what is said when the run lock cannot be taken.
  - The runner requirement: a claim without a pid is refused with 8. The Example of the read left behind says that the listing of the download's process group is first seen to hold the read.
  - The `terminal-result` requirement: signals; the claim among the lookups that can fail; the second look for a status when the runner is gone; reading under the run lock; no limit on the status; the stop reason compared as bytes; what can be read again after a removal that was not completed.
  - The `terminal-cancel` requirement: signals blocked for the whole of it; the runs folder among the flags; the order of removal (the run's other entries, the three result files, the marker, the claim, the folder), with nothing put back.
  - The pacing requirement: no behaviour changes; its Example of the `pace wait` cases through the CLI now leaves a record that gives 0 before the run folder is made mode 755, so that the answer 30 can only come from the contract check.
  - The tool requirement: `exec`, the wrapper's traps and cleanup kept until then, the tool removing its own copy and under which conditions, the copy folder without ACL and empty, the copy created new, the reader known to the cleanup, six cases of exit 1, `/usr/bin/shasum`, `curl` in the background with a time limit, a line break in the destination path, and the statement that an install folder another account can write to is not guarded.
- `dropbox-use-skill`, two requirements modified: closed exit-code tables for `terminal-result` and `terminal-cancel`, the launcher's rows for an interrupted launch and for the two forms of exit code 10, Finder case (e) reworded to match, what can be read again; the verification row covers rounds 2 and 3 and no longer says that a signal is not passed on.

## Non-Goals

- Reading a file through the descriptor that was scanned (`read_one` follows a link swapped in during a pause), a protected place for the temporary files of the direct `download`, and the hook's `has_link` for `./` and letter case: each gets its own issue.
- Removing a `tool.XXXXXX` folder left by a tool that was ended with SIGKILL.
- Making an install folder that another account can write to safe. It has the trust of the plugin (decided on 2026-12-06).
- Running any of this on a real Terminal and Dropbox. Everything here was checked in tests with stand-ins only.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore/Launch.swift, Sources/DropboxRunCore/Posix.swift, Sources/DropboxRunCore/Result.swift, Sources/DropboxRunCore/Runner.swift, Sources/DropboxRunCore/Runs.swift, Sources/dropbox-run/main.swift, tests/DropboxRunCoreTests/DropboxRunCoreTests.swift, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
