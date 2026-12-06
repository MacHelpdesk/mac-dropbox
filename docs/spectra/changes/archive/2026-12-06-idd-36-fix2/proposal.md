## Summary

Fix the 17 findings of verify round 1 on MacHelpdesk/mac-dropbox#36 and record the maintainer's decisions of 2026-12-06 on the trust of the installed tool and on the Swift tools version.

## Motivation

Verify round 1 (15 Blocking, 2 in-scope) found races and unchecked steps in the Swift tool, gaps in the bash glue, tests that did not isolate what they claimed, and documentation that did not match. The maintainer chose to fix them all and run one more round; the installed tool is trusted as the plugin's own scripts are; the tools version goes back to 6.0.

## Proposed Solution

- Run lock: `flock` on the run folder around every claim and removal; the runner claims only while the marker is there.
- `launch`: split the home path on bytes, set new folders to exactly 0700, fill closed standard descriptors, reset ignored signals, check for signals after a child ends or is stopped, and treat a script that was not sent as a failed hand-off.
- Runner: the lock descriptor goes to the download as descriptor 9; every spawn setting is checked; a refusal after a failed start is published only with its reason; the lock holder record is checked.
- `result`, `cancel`, `pace`: a lookup that fails for a reason other than "no such file" is not taken as absence; no size limit on output and messages.
- Skill: exit 10 without a pinned tool goes straight to Finder case 5; after `install-tool` succeeds, the Terminal route runs again; the verification table records the trust decision.
- Tests: Swift Testing without raw identifiers (tools 6.0), the run lock, the combining mark; bash tests for a lock held only by the read, a broken pipe, the CLI pacing wait and a restrictive umask.

## Non-Goals

- Checking each folder on the way to the installed tool (the maintainer decided its trust is the plugin's).
- Signing, notarization, the Release, the pin file, merging.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`
- Affected code:
  - Modified: Package.swift, Sources/DropboxRunCore/Posix.swift, Sources/DropboxRunCore/Folders.swift, Sources/DropboxRunCore/Runs.swift, Sources/DropboxRunCore/Process.swift, Sources/DropboxRunCore/Runner.swift, Sources/DropboxRunCore/Result.swift, Sources/DropboxRunCore/Pace.swift, Sources/DropboxRunCore/Launch.swift, tests/DropboxRunCoreTests/DropboxRunCoreTests.swift, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md
