## Why

Reading an online-only Dropbox file from a shell that Claude Code started fails at once with `Resource deadlock avoided`, and `dropbox-fix.sh download` fails every file in about a second (MacHelpdesk/mac-dropbox-fix#16, #6). Measured on macOS 27.3 with Dropbox 281.3.5423: the process-scope I/O policy `IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES` of that shell is `IOPOL_MATERIALIZE_DATALESS_FILES_OFF`, inherited from Claude Code. With the policy off, the kernel refuses to ask File Provider for the file and returns `EDEADLK`, so no read from that process tree can download anything. Dropbox itself was healthy at the time. The `dropbox-use` skill still says a plain read downloads a file, which is false in this case, and nothing tells the model what to do instead.

## What Changes

- New read-only script `plugin/scripts/iopolicy.js` (JXA) prints the current process's dataless materialization policy as `default`, `off`, `on` or `unknown`. It never changes the policy.
- `dropbox-fix.sh local-status` prints a fifth line, `materialize_policy=<value>`.
- `dropbox-fix.sh download` reads nothing when the policy is `off`: it prints `materialize_policy=off` on stdout, one explanation line on stderr, and exits 5.
- The `dropbox-use` skill states when a plain read downloads a file (only when the policy is not `off`) and, when `local-status` reports `off`, hands the download to the user (Finder, "make available offline") instead of running `download`; its exit-code table gains 5.
- README, CHANGELOG, CLAUDE.md Scripts table, and `plugin.json` 0.3.0 → 0.4.0.

## Non-Goals (optional)

- Turning the policy back on inside a helper process before reading. It was measured once (setting the policy succeeds, but the read then hung for about four minutes with the file still dataless) and the cause is unknown, so it is not shipped.
- Downloading through `launchctl submit` (measured once: `Operation not permitted`) or through `open` / LaunchServices (not measured; it opens an application on the user's desktop).
- The hook trigger lists in `hint.js`; that is MacHelpdesk/mac-dropbox-fix#17.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: `local-status` reports the materialization policy; `download` refuses to read when the policy is off.
- `dropbox-use-skill`: the skill hands the download to the user when the policy is off.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh, plugin/scripts/iopolicy.js (new), plugin/skills/dropbox-use/SKILL.md
- Affected tests: tests/test_local.sh, tests/test_skill_use.sh
- Affected docs and metadata: README.md, CHANGELOG.md, CLAUDE.md, plugin/.claude-plugin/plugin.json
- Runtime dependency: `osascript -l JavaScript`, already used by kb.js and hint.js; no new dependency.
