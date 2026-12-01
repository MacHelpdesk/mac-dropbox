## Why

MacHelpdesk/mac-dropbox-fix#21 collects the hook edge cases the three verify rounds of #17 left: a requirement title that is false in bash mode; a quick-exit exemption that also matches ordinary paths such as a cwd under `skills/dropbox-use`; `\f` not counted as a word boundary; link targets that enter a Dropbox folder and then leave the home directory still counting; one link read on the Dropbox folder itself and on other File Provider folders under `Library/CloudStorage`; and checks of the link walk that no test pins.

## What Changes

- The prefilter requirement is renamed to "input without a word the mode looks for starts no second process". Its quick-exit exemption names a plugin slash command only at the start of a JSON string value (`"/mac-dropbox-fix:`, `"/dropbox-fix`, `"/dropbox-use`) or `dropbox-fix.sh`; `\f` counts as a boundary like `\n`, `\t` and `\r`.
- The link requirement: a path written in the command with a `..` component is not looked up; `..` in a link target is walked. A component under `Library/CloudStorage/` is never read as a link: Dropbox continues the walk without reading links (`..` drops a component, the result must stay under the home directory and inside the Dropbox folder), another provider ends the walk without counting.
- Tests for each of these.

## Non-Goals (optional)

- Measuring whether the hint texts make the model load the skills (#23).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: prefilter title and exemption; link walk inside `Library/CloudStorage`.

## Impact

- Affected code: plugin/scripts/skill-hint.sh, plugin/scripts/hint.js
- Affected tests: tests/test_hooks.sh
- Affected docs: README.md, CHANGELOG.md, CLAUDE.md, plugin/.claude-plugin/plugin.json
