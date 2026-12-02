## Why

MacHelpdesk/mac-dropbox-fix#18 collects what the verify of #16 left for the maintainer. The maintainer decided on 2026-12-02: `download` stops for `materialize_policy=default` as it does for `off` (per `man getiopolicy_np`, DEFAULT follows the system default, which is OFF); handing a file to an app with `open` is a step the user does, not Claude. The `dropbox-local-files` requirements that read every online-only file and compare free space did not state the policy exception, so read literally they contradict the exit-code-5 requirement.

## What Changes

- `download` reads nothing and exits 5 when the policy is `off` or `default`, printing `materialize_policy=<value>`; `on` and `unknown` behave as before. The policy check runs before the free-space check.
- The read-every-file and free-space requirements state that exception and the order.
- `dropbox-use` hands the download to the user for `default` as for `off`, and its done-only-by-the-user list gains the `open` step.

## Non-Goals (optional)

- Measuring a process whose policy is `default`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: policy `default` stops `download`; exceptions stated.
- `dropbox-use-skill`: `default` handed to the user; `open` in the user-only list.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh
- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
- Affected tests: tests/test_local.sh, tests/test_skill_use.sh
