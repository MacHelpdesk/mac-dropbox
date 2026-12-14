## Why

MacHelpdesk/mac-dropbox#37: the maintainer asked for a hook that softly reminds the model whenever Dropbox comes up. Today a session whose working directory is a Dropbox folder hears nothing unless the prompt writes the word Dropbox, and reads such as `Rscript`, `python3` or the Read tool are never mentioned because only a closed list of Bash verbs is looked at.

## What Changes

- A prompt sent while the working directory is in a Dropbox folder gets one reminder naming `dropbox-use`, even when the prompt does not write Dropbox. It shares the `prime` marker with the existing prompt reminder.
- A Bash command that is not on the verb list but names a Dropbox folder, or runs in one, gets one soft reminder (`additionalContext` only, no permission decision); so does a Read of a file in a Dropbox folder. The two share a new `soft` marker.
- `soft` is also recorded when the session is already using `dropbox-use` (its script or its slash command). A refusal does not record it, so a refusal that never reached the model can still be followed by the reminder.
- `hooks.json` gains a `PreToolUse` entry with the matcher `Read`; the script starts on every Read.

## Non-Goals (optional)

- Changing, narrowing or removing the existing refusal, including its match on a `head` that only reads a pipe.
- New wording in the skill descriptions, and a reminder after a failed read (the other items of #37).
- Describing the Terminal download of #33, which is not released.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: a working-directory reminder, a soft reminder on Bash and Read, a third hook entry.

## Impact

- Affected code: plugin/scripts/skill-hint.sh, plugin/scripts/hint.js, plugin/hooks/hooks.json
- Affected docs and tests: tests/test_hooks.sh, README.md, CHANGELOG.md, CLAUDE.md, plugin.json, both SKILL.md files
