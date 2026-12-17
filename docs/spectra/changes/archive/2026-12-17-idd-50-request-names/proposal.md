## Summary

Rename the three subcommands of the Terminal route to `request-download`, `request-result` and `request-cancel`, and remove the old names.

## Motivation

The old names read as if Terminal did the download. The Terminal window only reads the files; Dropbox does the download, so the route is of no use when Dropbox is not working. A session read a failed run as one download route failing and went on to look for another.

## Proposed Solution

The script, the messages of `dropbox-run`, the hook lists, the skills, the specs, the tests and the docs use the new names. The old names are not accepted. The skill and the README say that the window only reads.

Requirements: "request-download runs download from a private run folder"; "request-result reports a run by its id"; "request-cancel cancels a run that has not started"; "the Terminal route's subcommands are named for the request"; "both subcommands accept only paths inside a Dropbox folder under CloudStorage"; "a scan that cannot read every file stops download"; "the Terminal runner claims the run and checks what it runs"; "the Terminal route uses a verified dropbox-run tool or none"; "the skill's action lists are closed and place each subcommand"; "asking before download states size, space and eviction"; "the skill downloads through Terminal.app when the materialization policy is off or default"; "the verification table records the Terminal.app route as measured"; "the skill checks the File Provider domain before it asks to download"; "a session already using a skill is left alone"; "a Dropbox working directory gets one reminder on a prompt that does not name Dropbox"; "a Bash command or Read in a Dropbox folder gets one reminder and is never refused".

## Non-Goals

- Anything outside the files listed below.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`, `skill-trigger-hooks`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore, plugin/scripts/hint.js, plugin/scripts/skill-hint.sh, plugin/skills/dropbox-use/SKILL.md, plugin/.claude-plugin/plugin.json, tests, README.md, CLAUDE.md, CHANGELOG.md
