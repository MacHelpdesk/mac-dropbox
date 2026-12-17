## Summary

Correct what the first verify round of #50 found.

## Motivation

Nothing but prose kept the branch from being merged with the 0.10.0 tool pinned, the new test left out a file its Example did not, and several texts still said the download goes through Terminal.

## Proposed Solution

A test requires the pin to name 0.11.0 or later. The search for old names uses the exclusions the spec states and fails when git cannot search. The asked-first row, the task note, the section heading and the hook reminders say that Dropbox is asked to download.

Requirements: "the Terminal route's subcommands are named for the request"; "the skill downloads through Terminal.app when the materialization policy is off or default"; "a Dropbox working directory gets one reminder on a prompt that does not name Dropbox"; "a Bash command or Read in a Dropbox folder gets one reminder and is never refused".

## Non-Goals

- Anything outside the files listed below.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`, `skill-trigger-hooks`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore, plugin/scripts/hint.js, plugin/scripts/skill-hint.sh, plugin/skills/dropbox-use/SKILL.md, plugin/.claude-plugin/plugin.json, tests, README.md, CLAUDE.md, CHANGELOG.md
