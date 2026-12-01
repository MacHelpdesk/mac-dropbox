## Why

The second verify round of MacHelpdesk/mac-dropbox-fix#17 left two In-scope fix rows. The fix round stopped resolution at any link target containing `..`, so the common relative link `~/Documents/rel -> ../Library/CloudStorage/Dropbox/proj` no longer counted, which leaves the issue's Expected item 2 only partly met. The 16-hop cap on link resolution was stated nowhere and no test failed when it was removed. The first round also left a quadratic regex on long commands, a `plugin.json` description that names the old triggers, and a README status line at v0.3.0.

## What Changes

- Link targets are walked one component at a time; a `..` component drops the last component of the path resolved so far, which is exactly what the kernel does because that path contains no links. Resolution stops, and the path does not count, when the resolved path would leave the home directory. A target equal to the home directory is accepted.
- At most 16 links are followed for one path; past that the path does not count.
- Words of a command longer than 8192 characters are not looked at for links (the cwd still is).
- `plugin.json` description and the README status line describe 0.4.0.

## Non-Goals (optional)

- Paths written in the command with a `..` component are still not looked up.
- The umbrella marketplace index description is synced when the PR is merged, in that repository.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: link resolution with `..` in link targets, hop cap, command length cap.

## Impact

- Affected code: plugin/scripts/hint.js, plugin/.claude-plugin/plugin.json
- Affected tests: tests/test_hooks.sh
- Affected docs: README.md, CHANGELOG.md
