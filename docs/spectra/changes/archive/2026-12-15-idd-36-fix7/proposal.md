## Summary

Two Examples of `dropbox-local-files` are brought in line with what the tests can show: a size or a digest that cannot be taken is tested, and a `terminal-result` that looks while another one removes the run may say once that the run is not finished (MacHelpdesk/mac-dropbox#36).

## Motivation

`idd-36-fix6` listed the size and digest cases of a tool that cannot be prepared as not tested, because `/usr/bin/stat` and `/usr/bin/shasum` are run by their full paths and no stand-in on `PATH` replaces them. A sandbox profile that forbids starting one of them makes each fail, so both are tested, and so is `install-tool` when the digest of the download cannot be taken.

The Example of two `terminal-result` at the same moment said that every one that exits 0 printed the whole result. One outcome was missing: the looks before the run lock are not under it, so a reader that looks after the status file was removed and before the claim was reports `started=yes` and `finished=no` and exits 0. It prints no part of a result, which is what reading under the lock is for.

## Proposed Solution

- The `terminal-result` requirement says what a reader may report while another one removes the run, and its Example accepts that outcome.
- The Example of an installed tool that cannot be prepared covers the size and digest cases under the two profiles and `install-tool` under one.

## Non-Goals

- Taking the run lock for the looks before the result is read: whether that is worth it is left to the maintainer.

## Impact

- Affected specs: `dropbox-local-files`
- Affected code:
  - Modified: tests/test_local.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
