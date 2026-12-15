## Summary

Move the Terminal route's folder checks, lock, run hand-off, result reading and pacing record from bash into one Swift command-line tool, `dropbox-run`, shipped as a prebuilt signed binary, and delete the bash versions (MacHelpdesk/mac-dropbox#36).

## Motivation

Seven verify rounds on #33 did not converge: bash 3.2 cannot hold a folder's descriptor between a check and its use, read ACLs except by parsing `ls`, keep a lock alive exactly as long as the processes that use it, measure time without the wall clock, or split strings without temporary files. Round 7 left eight Blocking and four MEDIUM items, all in those parts. On 2026-12-06 the maintainer chose a prebuilt signed binary with the Finder route as the fallback, a system file lock released by the kernel instead of manual clearing, and keeping the #33 branch unmerged until this work is done.

## Proposed Solution

- A Swift package at the repo root: library `DropboxRunCore` and executable `dropbox-run` with subcommands `launch`, `run`, `result`, `cancel` and `pace`. Darwin APIs only (`openat`, `fstat`, `acl_get_fd_np`, `flock`/`O_EXLOCK`, `posix_spawn`, `clock_gettime_nsec_np(CLOCK_MONOTONIC)`, `kern.bootsessionuuid`).
- `dropbox-fix.sh` keeps its subcommand names; `download-via-terminal`, `terminal-result` and `terminal-cancel` find the tool and call it. A new internal subcommand `preflight` does the scan and free-space check inside the run folder for `launch`. `download` calls `pace` only when the runner set `DROPBOX_FIX_TOOL`.
- Tool resolution: `DROPBOX_FIX_TOOL` (development and tests), otherwise a pin file written by the release step plus an installed binary whose SHA-256 matches; `install-tool` fetches the pinned Release asset. No verified tool: exit 10, and the skill takes the Finder route.
- The lock is `flock` on `runs/lock`, inherited by the download and its reads; a lock is never left behind, so the skill's row for clearing a lock by hand and the launcher's clearing advice are removed.

## Non-Goals

- Signing, notarizing and publishing the binary, and writing the pin file: a release step done only after the maintainer confirms it.
- Merging this branch or the #33 branch.
- Changing `download`'s reading loop, `scan`, `local-status` or the `fileproviderd` check.
- Guarding against processes of the same user.

## Alternatives Considered

- Keep fixing bash: seven rounds did not converge.
- Build the tool on the user's Mac: needs Xcode or the Command Line Tools, and only `plugin/` is installed, so the sources would have to move into the plugin.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`
- Affected code:
  - New: Package.swift, Sources/DropboxRunCore/, Sources/dropbox-run/, Tests/DropboxRunCoreTests/
  - Modified: plugin/scripts/dropbox-fix.sh, plugin/skills/dropbox-use/SKILL.md, tests/test_local.sh, tests/test_skill_use.sh, .github/workflows/ci.yml, .gitignore, README.md, CHANGELOG.md, CLAUDE.md, plugin/.claude-plugin/plugin.json
