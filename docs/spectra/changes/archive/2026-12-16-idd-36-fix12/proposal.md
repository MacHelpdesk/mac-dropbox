## Summary

Write down what verify round 7 of MacHelpdesk/mac-dropbox#36 changed. Three fixes of round 6 are replaced: printing lets signals through instead of waiting for standard output, a runner is judged gone before the last look instead of after it, and the check of the home folder's path comes after the scan.

## Motivation

Round 7 left 4 blocking findings and 12 to fix in scope. Two of the blocking ones came from fixes of round 6:

- `terminal-result` looked for a signal and then waited until standard output could be written to: a signal that arrived just before the pipe was drained was lost, and the result was printed with exit 0.
- Whether the runner was still there was checked after the last look: a runner that finished in between was reported as interrupted.
- The refusal of a home folder whose path holds a backslash came before the scan, so it also refused when there was nothing to download.
- The rollback of a runner that could not record its process id could still remove a `pid.tmp` or `exit_code.tmp` that was already there.

## Proposed Solution

- `dropbox-local-files`: download reports files still online-only when its retries end; download-via-terminal runs download from a private run folder; the Terminal runner claims the run and checks what it runs; terminal-result reports a run by its id.
- `dropbox-use-skill`: the skill downloads through Terminal.app when the materialization policy is off or default; the verification table records the Terminal.app route as measured.

## Non-Goals

- A test, from outside, of a runner that finishes between the two looks of `terminal-result`: nothing can be placed there. The order of the two steps is what makes the report right, and the verification tables say that this has no test.
- The launcher's own short output (`run_id=`) is still written with signals held.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore/Launch.swift, Sources/DropboxRunCore/Posix.swift, Sources/DropboxRunCore/Result.swift, Sources/DropboxRunCore/Runner.swift, Sources/DropboxRunCore/Runs.swift, tests/DropboxRunCoreTests/DropboxRunCoreTests.swift, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
