## Summary

Write down what verify round 4 of MacHelpdesk/mac-dropbox#36 changed: the run lock is waited for at most ten seconds and a signal ends the wait; a run that has a runner's claim and neither a process id nor a result is not a run in progress; an interrupted `terminal-cancel` changes nothing; a copy folder left behind is removed a day later; a signal that arrives while a helper is being started is kept until the helper can be stopped; an interrupted launch says what happened to the run; and the skill gives the remaining outcomes a next step.

## Motivation

Round 4 of the verification of #36 did not pass (8 blocking findings, 9 to fix in scope). In the terms of the specs:

- Round 3 moved the looks of `terminal-result` under the run lock, which was taken with a blocking `flock` while the signals were held: with another holder, the wait given on the command line did not count and an interrupt had no effect, and a `terminal-cancel` that was interrupted while it waited still cancelled once it had the lock.
- After the `exec`, a SIGTERM that arrived before the tool blocked its signals ended it and left the checked copy; the specs named only SIGKILL.
- A finished run could still be reported as interrupted (the look after the runner was found gone was outside the lock), and a finished run whose removal stopped at the marker, or a runner that could write neither its process id nor a refusal, left a runner's claim that every later `terminal-result` reported as started and `terminal-cancel` refused.
- `head` and `curl` were started before their process ids were recorded: a signal in between left the exit cleanup nothing to stop.
- An interrupted scan whose leader had already ended left what it had started running.
- With `DROPBOX_FIX_TOOL`, a `DROPBOX_FIX_TOOL_COPY_DIR` left in the environment and naming a link `tool.x` to a build folder made the tool remove the development binary.
- A finished run whose claim could not be read was printed all the same.
- An interrupted launch said `the run was removed` when the removal had failed.
- A path that does not exist was named with its line breaks.
- The individual requirements still said "without a verified tool, exit 10" next to the six cases of exit 1.
- The skill had no next step for: a direct `download` interrupted in a pause or in a read, usage errors of `download` and `local-status`, an exit code passed on from a killed scan, `interrupted=yes` next to the rule to keep waiting, and the two new failures of `install-tool`.

Not part of this change, each with its own issue: programs found through `PATH` (#44) and file names in process argument lists (#45).

## Proposed Solution

- `dropbox-local-files`, seven requirements modified:
  - Paths: a path that does not exist is named on one line, control characters replaced.
  - The run folder requirement: exit 10 and exit 1 told apart; KILL to what is left of the scan's group when the signal is taken after its leader ended; what an interrupted launch says.
  - The runner requirement: what is left when neither the process id nor the refusal can be written.
  - The `terminal-result` requirement: the four looks under the lock; the claim-without-pid state; the second look before `interrupted=yes`; the ten-second, interruptible wait for the lock; a claim that cannot be read is exit 1 for a finished run too.
  - The `terminal-cancel` requirement: where it looks for a signal and that an interrupted cancel changes nothing; the busy lock; the removal of what is left of a claim without pid.
  - The pacing requirement: no behaviour changes; it holds the Example of the interrupted cancel.
  - The tool requirement: the tool blocks its signals as its first statement; which copy folders are left and that they are removed a day later; the conditions under which the tool removes a copy, and `DROPBOX_FIX_TOOL`; signals kept while a helper is being started.
- `dropbox-use-skill`, two requirements modified: the next steps listed above, and the verification row covering round 4.

## Non-Goals

- A test for a signal between the `exec` and the tool's first statement, for a run removed right after its `pid` was read, and for a finished run whose claim cannot be read: none of these can be produced on purpose from outside; the verification tables say so.
- Shortening the ten seconds for the tests: there is no way to do it without a setting the product does not have.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore/Launch.swift, Sources/DropboxRunCore/Posix.swift, Sources/DropboxRunCore/Result.swift, Sources/DropboxRunCore/Runs.swift, Sources/dropbox-run/main.swift, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
