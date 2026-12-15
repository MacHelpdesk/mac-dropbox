## Summary

A SIGHUP that reaches `download` while it is pausing ends it as a pause cut short (exit 1), as SIGINT and SIGTERM already do (MacHelpdesk/mac-dropbox#36).

## Motivation

Closing the Terminal window is the most likely way a person interrupts a Terminal download. The window's SIGHUP reaches the runner, which passes it on to the download; the download's shell had traps for SIGINT and SIGTERM only, so during a pause the run published 129 while the other two signals published 1 with the line `the pause was cut short`. Measured through the runner before this change: SIGHUP 129, SIGINT 1.

## Proposed Solution

- `dropbox-fix.sh` sets the same trap for SIGHUP as for SIGINT and SIGTERM: during a pause exit 1 with the line on stderr, anywhere else 129, and the exit cleanup runs.
- The pacing requirement names the three signals, with an Example for a window closed before the first read and between two files.

## Non-Goals

- Changing what the wrapper of the Terminal subcommands does with SIGHUP: `run_tool` replaces the trap and passes the signal on to the tool, as before.

## Impact

- Affected specs: `dropbox-local-files`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, tests/test_local.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
