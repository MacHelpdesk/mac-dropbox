## Why

MacHelpdesk/mac-dropbox#7: a shipped `confirm` command starts with `log show`. Under zsh, which runs Claude Code's Bash tool on macOS, `log` is a shell builtin, so the command reads nothing and fails in a way that looks like "no matching records".

## What Changes

- The `confirm` command calls `/usr/bin/log show`.
- A new capability states that a shipped `confirm` command does not start with a word that zsh or bash treats as a builtin, and a test checks it.

## Non-Goals (optional)

- Commands in user-added entries.

## Capabilities

### New Capabilities

- `knowledge-base`: rules for the shipped knowledge base's commands.

### Modified Capabilities

(none)

## Impact

- Affected data: plugin/data/problems.json
- Affected docs and tests: plugin/skills/dropbox-fix/SKILL.md, tests/test_kb.sh
