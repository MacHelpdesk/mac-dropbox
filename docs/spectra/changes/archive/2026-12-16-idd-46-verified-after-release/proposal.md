## Summary

Record what was measured on a real Terminal after 0.10.0 was released.

## Motivation

The verification records say that a tool installed through the pin and a cancel have not been tried on a real Terminal. Both were tried on 2026-12-16 with the released 0.10.0 (MacHelpdesk/mac-dropbox#46).

## Proposed Solution

- `dropbox-use-skill`: "the verification table records the Terminal.app route as measured" names the run with the installed tool and the cancel before the first read. A cancel or an interruption while a file is being read stays unverified.

## Non-Goals

- Any change of behaviour. `dropbox-run` and its pin stay at 0.10.0.

## Impact

- Affected specs: `dropbox-use-skill`
- Affected code:
  - Modified: plugin/skills/dropbox-use/SKILL.md, plugin/.claude-plugin/plugin.json, README.md, CHANGELOG.md, tests/test_skill_use.sh
