## Why

An automatic security review of the round-4 change to MacHelpdesk/mac-dropbox#33 reported a HIGH: the check of the folders on the way to the runs folder was removed, so a folder that another account can write could be replaced by a link and send the runs folder elsewhere. That is within "guard against other accounts only". The maintainer asked for it as one rule of the fixed contract, not as the earlier per-item checks.

## What Changes

- No level from the home folder down to `runs` may be a symbolic link; the physical path of `runs` is used and handed to Terminal; every folder from `/` down to it must be owned by the user or root, not writable by group or others unless sticky, and without an ACL entry that allows anything. Deny-only entries are accepted, because every macOS home folder carries `group:everyone deny delete` and a stricter rule would refuse every real home folder.
- The runner checks the runs folder as well as its own folder before writing anything.

## Non-Goals (optional)

- Character checks of the path, owner or mode checks of individual files, and guarding against processes of the same user.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: the contract adds the rule for the folders on the way and the runner's check of the runs folder.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh
- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
- Affected tests: tests/test_local.sh
