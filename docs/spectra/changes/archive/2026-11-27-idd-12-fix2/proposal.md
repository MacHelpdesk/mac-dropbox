## Why

Verify round 2 of MacHelpdesk/mac-dropbox-fix#12 found that rule 4 of `scripts/check-privacy.sh` does not do what the `privacy-check` spec means: an address at an example domain written in capitals fails the check, a domain whose last label is letters followed by digits is cut mid-label and reported, a local part with a single quote is reported only after the quote, a local part made of `!` is missed, and the result changes when git is configured to colour its output. The maintainer decided (issue comment 7207344119) that domain names are compared case-insensitively (RFC 1035 §2.3.3), that the domain is taken as whole labels, and that the local part follows RFC 5322 atext. The spec did not state case or label boundaries, so this change states them, with Examples.

## What Changes

- The requirement "The check flags email addresses outside the example domains" now states: the local part is RFC 5322 atext characters and dots; the domain is taken as whole labels, its top-level label being two or more letters not followed by a label character; the example-domain decision is made on the complete domain, case-insensitively; the result does not depend on git's colour configuration.
- `scripts/check-privacy.sh` follows it: a wider local-part pattern, a label boundary after the top-level label, a case-insensitive example filter, and `git grep --no-color`.
- `tests/test_privacy.sh` gains a test for each new Example, and the same-line test covers both orders.

## Non-Goals

- Rules 1–3 and the failure message are unchanged.
- Quoted local parts, non-ASCII domains, dotless hosts and the other known gaps stay in MacHelpdesk/mac-dropbox-fix#15.
- Any change under `plugin/`; no version bump.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `privacy-check`: the email rule states case-insensitive example domains, whole-label domains, an RFC 5322 atext local part, and independence from git's colour configuration.

## Impact

- Affected code: scripts/check-privacy.sh, tests/test_privacy.sh, docs/spectra/specs/privacy-check/spec.md (at archive).
