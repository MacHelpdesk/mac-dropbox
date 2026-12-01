## Why

The plugin's hooks speak only when a prompt says Dropbox is stuck, or when a Bash command copies, moves or archives with a Dropbox path written out (MacHelpdesk/mac-dropbox-fix#17). On 2026-12-01 Claude read files with `cat` and `pdftotext` through a symbolic link into the Dropbox folder: no listed verb, no `dropbox` in the command, so the hook stayed silent and the model never learned the plugin's skills existed. A prompt that only mentions Dropbox gets no hint either.

## What Changes

- A prompt that names Dropbox without a stuck term gets one hint per session that lists both skills and when to use each (`hint-prime`). A stuck prompt still gets the `dropbox-fix` hint.
- The Bash verb list gains a closed list of reading verbs: `cat`, `head`, `tail`, `less`, `more`, `pdftotext`, `pdfinfo`, `textutil`, `unzip`, `shasum`, `md5`. The refusal text covers reading.
- A path in the command that contains `/`, and the `cwd` field, count as pointing into a Dropbox folder when resolving symbolic links takes them there. Resolution walks up to the nearest existing ancestor, because a path whose last part does not exist is not resolved at all.
- In bash mode, the prefilter no longer requires the word `dropbox`: it passes an input to `hint.js` when a listed verb appears as a word, checked with the bash built-in `[[ =~ ]]`. Its quick exit on existing markers is per mode.
- README, CHANGELOG, CLAUDE.md and `plugin.json` 0.3.0 → 0.4.0.

## Non-Goals (optional)

- A separate prime skill (the issue left the choice to the diagnosis; the hint lists both skills instead).
- Detecting `Resource deadlock avoided` after a command has run.
- Re-running `claude -p --plugin-dir plugin` to measure whether the new hint texts make the model load a skill; that stays unverified.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: prime hint for prompts that name Dropbox; reading verbs and symbolic-link paths in Bash; verb-based prefilter in bash mode; per-mode quick exit.

## Impact

- Affected code: plugin/scripts/hint.js, plugin/scripts/skill-hint.sh
- Affected tests: tests/test_hooks.sh
- Affected docs and metadata: README.md, CHANGELOG.md, CLAUDE.md, plugin/.claude-plugin/plugin.json
- Cost: before a session's first refusal, a Bash command with a listed verb runs `osascript` once (measured earlier at about 52 ms); after the refusal the marker ends the script before `osascript`.
