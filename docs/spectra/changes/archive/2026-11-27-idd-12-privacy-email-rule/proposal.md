## Why

Spectra writes `created_by` and `archived_by` into each change's `.openspec.yaml` as the git user's name and email address. Four archived changes in this public repository carry the maintainer's address, and `scripts/check-privacy.sh` does not check for email addresses, so CI passes (MacHelpdesk/mac-dropbox-fix#12). The MacHelpdesk series rule is that no account details go into any file. The same fix was made in MacHelpdesk/mac-disk-space#9.

## What Changes

- `scripts/check-privacy.sh` gets a fourth rule: any email address in a tracked file fails the check, except addresses at the RFC 2606 example domains (example.com, example.org, example.net and their subdomains). Each address on a line is judged on its own, so an example address cannot hide a real one on the same line. Rules 1–3 are unchanged; this repository keeps no exception for the system's shared folder.
- New `tests/test_privacy.sh` runs the script in a throwaway git repository for each rule and for the allowed placeholders. CI already runs every `tests/test_*.sh`.
- The four archived `.openspec.yaml` files keep the name in `created_by` and `archived_by` and drop the address. This change's own `.openspec.yaml` is treated the same way.
- `CLAUDE.md` says to remove the address after every `spectra new change` or `spectra archive`.

## Non-Goals

- Stopping Spectra from writing the address: Spectra 3.0.0 has no setting for it, so the address is removed afterwards and the check catches a missed one.
- Rewriting git history or commit author data.
- Any change under `plugin/`; no version bump.
- Changing `.github/workflows/ci.yml`.

## Capabilities

### New Capabilities

- `privacy-check`: what `scripts/check-privacy.sh` flags in tracked files and what it allows.

### Modified Capabilities

(none)

## Impact

- Affected code: scripts/check-privacy.sh, tests/test_privacy.sh (new), CLAUDE.md, and the `.openspec.yaml` files under docs/spectra/changes/archive/.
- After this change, a commit that still carries an address in Spectra's metadata fails CI's privacy step.
