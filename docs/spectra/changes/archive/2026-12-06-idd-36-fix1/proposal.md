## Summary

Run an installed `dropbox-run` only as a copy whose SHA-256 was checked, never from where it is installed (MacHelpdesk/mac-dropbox#36).

## Motivation

The automatic security review of the #36 branch reported that `dropbox-fix.sh` took the SHA-256 of `~/.local/share/mac-dropbox/bin/dropbox-run-<version>` and then ran it by the same path. A folder on the way that another account can write to would let that account replace the file between the two. That is inside the threat model of the Terminal route (other accounts only).

## Proposed Solution

- `find_tool` reads the installed file once into a new private folder (`mktemp -d`, mode 700, owned by the user), takes the SHA-256 of that copy, and runs the copy; the copy is removed on exit. Only bytes that match the pin can run, so the folders on the way need no check of their own.
- The wrappers run the tool as a child instead of `exec`, so the copy can be removed, and pass INT, TERM and HUP on to it; `launch` sets an ignored SIGINT back to its default.
- `DROPBOX_FIX_TOOL` must be an absolute path; set but empty is no tool (exit 10).
- `install-tool` refuses when something that is not a regular file sits at the destination.

## Non-Goals

- Checking each folder from `/` to the bin folder in bash (the copy makes it unnecessary, and it would bring ACL parsing back into bash).
- The other findings of verify round 1 on #36.

## Impact

- Affected specs: `dropbox-local-files`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore/Launch.swift, tests/test_local.sh, README.md, CHANGELOG.md
