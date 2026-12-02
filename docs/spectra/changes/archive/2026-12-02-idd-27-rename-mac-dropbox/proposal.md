## Why

The plugin now covers two things on a Mac's Dropbox — handling a sync that is stuck, and checking whether files are on the Mac before using them — so the name `mac-dropbox-fix` names only half of it (MacHelpdesk/mac-dropbox-fix#27, decided by the maintainer on 2026-12-02).

## What Changes

- The plugin is named `mac-dropbox`; its skills keep their names, so their full names become `mac-dropbox:dropbox-fix` and `mac-dropbox:dropbox-use`. The hook texts name the skills by the new full names.
- The hook still recognises the old slash prefix `/mac-dropbox-fix:` as well as `/mac-dropbox:`, so a prompt written for the old name records the same marker.
- Personal settings and records live in `~/.config/mac-dropbox/`; when that file does not exist, the local knowledge base is still read from `~/.config/mac-dropbox-fix/`.

## Non-Goals (optional)

- Renaming the skills.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: skill full names in the hook texts; old and new slash prefixes.

## Impact

- Affected code: plugin/.claude-plugin/plugin.json, plugin/scripts/skill-hint.sh, plugin/scripts/hint.js, plugin/scripts/dropbox-fix.sh
- Affected docs and tests: README.md, CLAUDE.md, CHANGELOG.md, plugin/skills/dropbox-fix/SKILL.md, .gitignore, scripts/check-privacy.sh, tests/test_hooks.sh, tests/test_kb.sh
