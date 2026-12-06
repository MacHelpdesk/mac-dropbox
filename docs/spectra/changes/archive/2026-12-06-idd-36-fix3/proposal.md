## Summary

Bound the read that copies the installed `dropbox-run` into its private folder: a size limit, a time limit, and a regular-file check (MacHelpdesk/mac-dropbox#36).

## Motivation

The automatic security review reported (MEDIUM) that `find_tool` checked the installed path with `-f` and then copied it with `cat`, two separate lookups with no size limit: a FIFO at that path would hang the read, and a very large file would fill the disk. The maintainer's decision that the installed tool is trusted as the plugin is does not cover a read that never ends or fills the disk.

## Proposed Solution

- Read at most 64 MiB plus one byte with `head -c`, in the background, stopped after 20 seconds; refuse a larger copy and remove it.
- Keep the regular-file check before the read; state that the check and the read are two lookups, a swapped file is caught by the SHA-256 and the time limit covers a FIFO.

## Non-Goals

- Reading through one descriptor in bash (not available without the tool itself); checking the install folders (decided against on 2026-12-06).

## Impact

- Affected specs: `dropbox-local-files`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, tests/test_local.sh, README.md, CHANGELOG.md
