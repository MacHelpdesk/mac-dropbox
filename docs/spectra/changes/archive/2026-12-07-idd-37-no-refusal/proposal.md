## Why

MacHelpdesk/mac-dropbox#37: the maintainer decided that the existing refusal becomes a soft reminder too. With the refusal and the soft reminder both in place, one session could be told the same thing twice.

## What Changes

- `skill-hint.sh bash` no longer refuses any command. A command that names or runs in a Dropbox folder, with or without a listed verb, gets the same added context as a Read of a file there, once per session, recorded by the `use` marker. The `soft` marker is removed.
- The working-directory reminder also records `use`, so the tool reminder does not repeat it. The reminder for a prompt that names Dropbox does not.
- The verb list leaves `hint.js`; it stays in the shell prefilter, where it decides whether links written in a command are looked at.
- The reminder keeps the explanation of why to measure first, and says the call already ran.

## Non-Goals (optional)

- New wording in the skill descriptions, and a reminder after a failed read.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: no refusal; one tool reminder.

## Impact

- Affected code: plugin/scripts/skill-hint.sh, plugin/scripts/hint.js, plugin/hooks/hooks.json
- Affected docs and tests: tests/test_hooks.sh, README.md, CHANGELOG.md, CLAUDE.md, plugin.json, plugin/skills/dropbox-use/SKILL.md
