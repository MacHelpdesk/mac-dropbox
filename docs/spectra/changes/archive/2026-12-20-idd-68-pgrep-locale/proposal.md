## Problem

`dropbox-fix.sh` looks up processes with `pgrep` and reads only what it prints (MacHelpdesk/mac-dropbox#68). In a UTF-8 locale, macOS's `pgrep` prints nothing and exits 3 as soon as one process of the user has arguments that are not valid UTF-8 (reproduced on macOS 27.4 in C.UTF-8, en_US.UTF-8 and zh_TW.UTF-8). Then `probe` prints `not_running` for Dropbox, its extension and `fileproviderd` while they run and `stray_sqlite3=0`, so `match` can return the entry that says Dropbox is not running; `download` either never compares `fileproviderd`'s pid or takes the failed lookup for a restart and stops with `stopped=fileproviderd_restarted`; `restart-fileproviderd` says that it is not running.

## Root Cause

`pgrep` exits 1 when nothing matches and 2 or 3 when it failed. The script throws the exit status away (`| head -1`, `| grep -c .`, `if pgrep …`), so a failure reads as "no such process". The failure itself comes from matching the arguments in the locale of the caller.

## Proposed Solution

- One helper, `pgrep_mine`, runs every lookup: the current user's processes, `LC_ALL=C`, exit status kept. In the C locale bytes that are not UTF-8 do not make `pgrep` fail; every pattern of the script is ASCII.
- An exit status other than 0 or 1 is "not known". `probe` prints `unknown` for that signal; the knowledge base already takes `unknown` as a condition that does not hold. `download` goes on, says on stderr that it could not look `fileproviderd` up, and compares again at the next check; when the lookup at the start fails it says that a restart will not be noticed. `restart-fileproviderd` signals nothing and exits 1; when the lookup fails after the signal it says that it does not know whether a new one runs, exit 2.
- `dropbox-fix`'s SKILL.md says what `unknown` means for these four signals and what to do when a `confirm` command's `pgrep` fails in this way.
- The tests' own lookups with the system's `pgrep` go through a helper with `LC_ALL=C` that tells a failure from "no such process".
- Version 0.10.5.

## Non-Goals

- The `confirm` commands of the knowledge base keep plain `pgrep`: they print its error, Claude and the user see it, and SKILL.md says how to repeat the command.
- Other commands the script runs in the caller's locale.

## Success Criteria

- With a real process whose arguments are not valid UTF-8, `probe` finds a running extension in an en_US.UTF-8 locale; the unchanged script does not.
- With a `pgrep` that exits 3 or 2, no signal is `not_running` or 0, and no entry that rests on one of them matches.
- `spectra validate idd-68-pgrep-locale` passes; all suites pass.

## Impact

- Affected specs: fileprovider-probe (new), dropbox-local-files
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, plugin/data/problems.json, plugin/skills/dropbox-fix/SKILL.md, plugin/.claude-plugin/plugin.json, tests/test_probe.sh, tests/test_local.sh, README.md, CLAUDE.md, CHANGELOG.md
  - New: none
  - Removed: none
