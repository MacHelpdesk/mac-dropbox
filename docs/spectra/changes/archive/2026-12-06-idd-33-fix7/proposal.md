## Why

On 2026-12-06 the maintainer approved accepting ACL entries that only deny on the folders on the way to the runs folder of MacHelpdesk/mac-dropbox#33, while the runs folder and the run folders allow no ACL entry at all. The specification and the README should record the decision and its reason.

## What Changes

- The requirement for `download-via-terminal` names the decision, its date and its reason; README.md and CHANGELOG.md say the same. No code changes.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: the deny-only rule names the maintainer's decision.

## Impact

- Affected docs: README.md, CHANGELOG.md
