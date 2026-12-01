## 1. Link resolution and limits

- [x] 1.1 Test first for "a path that reaches a Dropbox folder through a symbolic link counts": add the tests tagged `spec-example: skill-trigger-hooks / link targets with .., links to the home directory, loops and long commands` to tests/test_hooks.sh; see them fail.
- [x] 1.2 In hint.js walk link targets component by component (`..` drops the last resolved component, stop when leaving home, accept a target equal to home), keep the 16-link cap, and skip command words when the command is longer than 8192 characters; all of tests/test_hooks.sh passes. [after: 1.1]

## 2. Docs

- [x] 2.1 Update plugin.json description, README status line and hook section, CHANGELOG 0.4.0. [after: 1.2]
