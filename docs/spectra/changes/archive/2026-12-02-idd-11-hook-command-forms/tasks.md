## 1. Command forms and program paths

- [x] 1.1 For "the first batch file command in a Dropbox folder is refused once", "a session already using a skill is left alone" and "the hook runs its programs by absolute path", add the tests tagged `spec-example: skill-trigger-hooks / quoted, escaped, wildcard and letter-case forms`, `spec-example: skill-trigger-hooks / the script run through a shell's -c` and `spec-example: skill-trigger-hooks / PATH does not choose the program`, and move the osascript stubs to DROPBOX_FIX_OSASCRIPT; see the new tests fail.
- [x] 1.2 Implement in hint.js and skill-hint.sh; update README, CHANGELOG, CLAUDE.md and plugin.json (0.8.1); all tests pass. [after: 1.1]
