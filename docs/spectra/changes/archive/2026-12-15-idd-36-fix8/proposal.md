## Summary

`terminal-result` decides whether a run has finished under the run lock, so a run that is being removed is never reported as unfinished; and without the tool, `terminal-result` and `terminal-cancel` no longer point to the Finder route (MacHelpdesk/mac-dropbox#36).

## Motivation

`idd-36-fix7` wrote down a limit: a `terminal-result` that looked while another one was removing the run could report `started=yes` and `finished=no` once, after which the run was gone. The looks at the status and the claim are now under the run lock, followed by a check that the run folder is still there, so that limit no longer exists.

The messages for exit code 10 named the Finder route for all three subcommands. For `terminal-result` and `terminal-cancel` that was the one thing not to do: the run has an id and may still start or be reading, and the skill already said so.

## Proposed Solution

- The `terminal-result` requirement: the status and the claim are looked at together under the run lock; a run folder that is gone afterwards is exit 1 with nothing printed. The Example removes the whole run under the lock and runs the pair of readers twenty times, accepting only a whole result or exit 1 without output.
- The tool requirement: what exit code 10 says for `download-via-terminal` and for the two subcommands that have a run id, with an Example.
- The skill requirement: the exit 10 rows of `terminal-result` and `terminal-cancel` tell the two endings of stderr apart.

## Non-Goals

- Changing what `download-via-terminal` says or which Finder cases the skill has.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`
- Affected code:
  - Modified: Sources/DropboxRunCore/Result.swift, plugin/scripts/dropbox-fix.sh, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
