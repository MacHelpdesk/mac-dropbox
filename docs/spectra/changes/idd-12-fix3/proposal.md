## Why

The verify of MacHelpdesk/mac-dropbox-fix#12 after fix round 2 found that the email rule still cuts a domain short when a dot follows a two-letter label: a local part, `@`, and the domain `host.ab.test123` is reported with the domain cut at `host.ab`, although the last label has digits and so it is not an address. The requirement's wording allows that reading ("a top-level label ... not followed by a letter, a digit or a hyphen" says nothing about a dot). It also found that no test covers an example address followed by punctuation, so removing the step that strips the character after the top-level label left every test passing.

## What Changes

- A top-level label is one that is not followed by a letter, a digit, a hyphen, or a dot that itself is followed by one of those; the check takes a trailing sentence dot or other punctuation off before comparing with the example domains.
- Tests: an address that continues into a digit label after a dot is not an address; example addresses followed by `>`, `.` and `,` are allowed; a real address followed by a sentence dot is flagged.

## Non-Goals (optional)

- More allowed domains (`.test`, `.invalid`, `noreply` addresses), escaped or encoded `@`, and `gmail.com-x` stay with #15.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `privacy-check`: whole-label boundary after a dot; punctuation after an address.

## Impact

- Affected code: scripts/check-privacy.sh
- Affected tests: tests/test_privacy.sh
