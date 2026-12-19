## Problem

Verify round 1 of MacHelpdesk/mac-dropbox#68 (issue comment 7872382894) found no defect in the script and seventeen in-scope problems around it, none blocking:

- `dropbox-fix`'s SKILL.md still explains exit codes 1 and 2 of `restart-fileproviderd` without the failed lookup; neither the spec nor a test covers that line.
- The tests hold only one side of the new distinction. The `pgrep` stub of `tests/test_local.sh` cannot answer "none", so a script that takes a dead `fileproviderd` for a failed lookup passes and reads the whole batch (#34); the restart tests of the other side look only at the exit status.
- The test with real processes does not insist that both run, the `match` check drops the exit status, and the check of the warning at the start matches both messages of `download`.
- The documents say that any process with arguments that are not valid UTF-8 makes every lookup fail. Measured on macOS 27.4: `-f` fails with the bytes in any argument, `-x` only with the bytes in argv[0].
- A failed lookup leaves no trace of `pgrep`'s exit status or error, the skills do not say what the new lines mean for the user, and two Scenarios say more than the script does.

## Root Cause

The change added a cause to existing messages and exit codes and tested the new cause, not its neighbours, and nothing in the spec named the skill text that explains them.

## Proposed Solution

- `pgrep`'s own error stays on stderr; `probe` adds one line with the arguments and the exit status of each failed lookup, and the messages of `download` and `restart-fileproviderd` name the exit status.
- `dropbox-fix`'s SKILL.md: the exit codes of a restart by cause, told apart by stderr; what to do while signals stay `unknown`; the rewritten `pgrep` in the closed list. `dropbox-use`'s SKILL.md: a check that did not run is passed on to the user.
- Tests for "none" during and at the start of a download, messages of the restart tests, a lookup that fails once during a restart, the values of the knowledge base, and the two skill texts.
- The two Scenarios narrowed; the documents say what was measured.

## Non-Goals

- Running the script with `bash -e`: it was never usable that way; only the new lookups are written so that they do not depend on it.

## Success Criteria

- Each mutant that merges "none" and "failed" (in `fpd_check`, `fpd_pid`, the start of `download`, and both places of `restart-fileproviderd`) fails a test, and so do swapped messages of `download` and a knowledge base without `unknown`.
- `spectra validate idd-68-fix1` passes; the bash suites pass.

## Impact

- Affected specs: fileprovider-probe, dropbox-local-files, dropbox-use-skill
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, plugin/skills/dropbox-fix/SKILL.md, plugin/skills/dropbox-use/SKILL.md, tests/test_probe.sh, tests/test_local.sh, tests/test_skill_use.sh, README.md, CLAUDE.md, CHANGELOG.md
  - New: none
  - Removed: none
