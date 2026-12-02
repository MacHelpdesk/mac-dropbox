## Why

MacHelpdesk/mac-dropbox#15 lists gaps of `scripts/check-privacy.sh` older than #12: outside a git work tree, or when `git grep` fails, every rule reads nothing and the script prints `privacy check passed`; file names are not checked; nothing runs it before a commit; and some email forms are flagged or missed.

## What Changes

- The script exits 2 without printing `privacy check passed` when it is not inside a git work tree or `git` cannot search the tree.
- Tracked file names are checked with the same four rules.
- Known boundaries are written down in the script header and CLAUDE.md: binary files are skipped; there is no pre-commit hook (with the one-line way to install one); `@2x` image names, SSH remotes and RFC 2606 `.test`/`.invalid` addresses are flagged; quoted local parts and non-ASCII domains are not.

## Non-Goals (optional)

- Installing a pre-commit hook for everyone.
- Widening the allowed example domains.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `privacy-check`: failing when it cannot search; file names.

## Impact

- Affected code: scripts/check-privacy.sh
- Affected docs and tests: CLAUDE.md, tests/test_privacy.sh
