## Why

MacHelpdesk/mac-dropbox#26 collects three small items the verify of #18 left: no download test sets the policy to `on` explicitly (the stub default only), no test checks that the skill says Claude does not run `open`, and the requirement title "download reads nothing when the materialization policy is off" no longer covers `default`.

## What Changes

- An Example and a test for a download with the policy set to `on` explicitly.
- An Example and a test that the user-only `open` row says Claude does not run it.
- The requirement title names `default` (applied to the main spec by hand after archive, as the archive did not apply a rename in #21).

## Non-Goals (optional)

- No behaviour change.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: Example for `on`; title.
- `dropbox-use-skill`: Example for the `open` row.

## Impact

- Affected tests: tests/test_local.sh, tests/test_skill_use.sh
