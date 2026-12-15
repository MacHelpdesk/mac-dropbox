## Summary

Write down what verify round 5 of MacHelpdesk/mac-dropbox#36 changed: a signal that arrives just before the run lock is free is not lost; `terminal-result` looks once more under the lock before it reports any runner as unfinished and checks for a signal before it prints; a runner that cannot record its process id settles that under the run lock; old copy folders are removed only after the tool matched the pin; the read of a direct download is started with signals held; `pace` ends on a signal; every refusal of a path is one line; and the skill gives the remaining outcomes of `terminal-result` and `terminal-cancel` a next step.

## Motivation

Round 5 of the verification of #36 did not pass (6 blocking findings after merging the four reviewers). In the terms of the specs:

- The timed run lock looked for a signal only after a try that failed: a signal that arrived during the 50 ms sleep before a try that succeeded was lost, and `terminal-result` could print and remove the result of a call that had been interrupted. The spec promised "nothing printed" for every wait on the lock, without the exception of the removal after the result is printed.
- `terminal-result` read `pid` outside the lock: when another result removed the run in between, the read gave nothing and the run was reported as started and not finished.
- A runner that could not record its process id let go of the run lock before it published its refusal: in between, `terminal-result` said nothing was running the run and `terminal-cancel` could remove it.
- The removal of old copy folders ran before the installed file was checked, so an invocation that ended with exit 10 had removed a folder, against the same requirement's promise; it also did not find them when the install folder is a link.
- The read (`dd`) of a direct download was started before its process id was recorded, as `head` and `curl` had been.
- The hold on signals that the tool sets at its first statement made `pace`, which looks for none, ignore them.
- Only the "no such file" reason of the path check named the path on one line.
- The message for a busy lock did not end the way the skill's row said it does.
- An interrupted launch with nothing to download did not say what happened to the run.
- A copy folder given with a slash at its end was looked through as a link.
- The skill had no row for an exit code that is not listed, did not tell an interruption that changed nothing from one whose outcome is unknown, gave two different next steps for a run that is left with a runner's claim, and did not say how SECONDS and the ten seconds of the lock add up.

Not changed, and said so where the limits are listed: a wrapper that bash started with SIGINT ignored cannot catch it before the `exec` or in `install-tool`. File names in the argument list of `stat` are part of #45.

## Proposed Solution

- `dropbox-local-files`, nine requirements modified: the path check (every reason on one line; the Example of the missing path, which `idd-36-fix9` had put under the scan requirement, moves here, and the scan requirement changes only by losing it); the read of a download (signals held while it is started); the run folder requirement (the interrupted launch with nothing to download); the runner requirement (the refusal, or the claim taken back, under the run lock); the `terminal-result` requirement (the signal check after a try that took the lock and before printing, the exception after printing, the monotonic clock, the ending of the busy message, how SECONDS and the lock wait add up, the look before any runner is reported as unfinished, `pid` read under the lock); the `terminal-cancel` requirement (no text changes; it receives the two Examples of the run lock); the pacing requirement (`pace` lets the signals through); the tool requirement (when old copy folders are removed, the trailing slash, the limit of bash).
- `dropbox-use-skill`, two requirements modified: the default rows, the two kinds of interruption of `terminal-cancel`, the two outcomes of cleaning up a leftover run, a declined install after exit code 10, how the two limits add up, and the verification row.

## Non-Goals

- A test, from outside, of a signal that arrives in the 50 ms before the lock is free while the result is being read, and of a run removed by another reader right before the report: the Swift test of the lock and the looks under the lock cover the mechanism, the timing itself cannot be produced on purpose.
- Counting the wait for the lock in SECONDS.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore/CLI.swift, Sources/DropboxRunCore/Launch.swift, Sources/DropboxRunCore/Posix.swift, Sources/DropboxRunCore/Process.swift, Sources/DropboxRunCore/Result.swift, Sources/DropboxRunCore/Runner.swift, Sources/DropboxRunCore/Runs.swift, tests/DropboxRunCoreTests/DropboxRunCoreTests.swift, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
