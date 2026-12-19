## Problem

Verify round 2 of MacHelpdesk/mac-dropbox#68 (issue comment 7873178573) found no defect in the script and fifteen in-scope problems, none blocking; the maintainer asked for another fix round:

- `pgrep`'s own error now also reaches the stderr of `download` and `restart-fileproviderd`; only `probe` has a requirement for it, and no test holds it.
- Step 2 of `dropbox-fix`'s SKILL.md judges the result of `match` by the signals of Step 1, but `match` measures again; it names three entries whichever signal is unknown, and leaves out personal entries.
- The reset of the lookup status inside the wait of `restart-fileproviderd` can be removed without a test failing; a lookup that fails once and then finds the old pid is not covered, nor an old pid followed by a last lookup that fails, two pids, or exit status 2.
- `dropbox-use`'s SKILL.md tells Claude to look for the warning anywhere on stderr, where a file name can hold the same words, and calls a single skipped check an incomplete one.
- The test with real processes goes on when they are not ready; the four lines of `probe` are counted, not compared; smaller gaps in documents and messages.

## Root Cause

The skill text and the tests were written around one failing lookup at one place, not around the second measurement of `match` and the other orders in which lookups can fail.

## Proposed Solution

- The line for a failed lookup names the signal, so that Step 2 can say which entries could not be judged: those whose conditions use that signal and that did not match, personal entries included. No entry ids in the skill, the spec or the tests.
- One requirement sentence for all subcommands: `pgrep`'s own error stays on stderr.
- Tests: the third outcome after one failed lookup, the old pid before a failing last lookup, two pids, exit status 2, stderr on its own, the four lines of `probe` in full, real processes that must be ready first.
- `dropbox-use`: the warning is recognised by the start of its line, and its two endings are told apart.
- The documents record a run with a `pgrep` that really fails, in a sandbox that denies `com.apple.sysmond` (macOS 27.4, 2026-12-20).

## Non-Goals

- Letting `match` itself list the entries it could not judge.
- An automated test in a sandbox: `sandbox-exec` is deprecated.

## Success Criteria

- The mutants of round 2 (no reset of the lookup status in the wait, no exit status in the second message of a restart, messages on stdout, other arguments in the lines of `probe`, `pgrep`'s error dropped in `fpd_pid`, only exit status 3 taken as a failure, the last successful lookup used instead of the last one, all pids instead of the first) each fail a test.
- `spectra validate idd-68-fix2` passes; the bash suites pass.

## Impact

- Affected specs: fileprovider-probe, dropbox-local-files, dropbox-use-skill
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, plugin/skills/dropbox-fix/SKILL.md, plugin/skills/dropbox-use/SKILL.md, tests/test_probe.sh, tests/test_local.sh, tests/test_skill_use.sh, README.md, CHANGELOG.md
  - New: none
  - Removed: none
