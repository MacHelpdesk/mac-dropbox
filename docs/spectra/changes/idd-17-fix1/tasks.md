## 1. Fixes

- [ ] 1.1 Test first for "input without the word dropbox starts no second process" and "a path that reaches a Dropbox folder through a symbolic link counts": add the tests tagged `spec-example: skill-trigger-hooks / verbs after a line break and markers recorded after a quick-exit state` and `spec-example: skill-trigger-hooks / a link that leaves the home directory` to tests/test_hooks.sh; see them fail.
- [ ] 1.2 Fix skill-hint.sh (escape boundaries in VERB_RE, quick exit not taken for plugin slash commands or dropbox-fix.sh, prime marked only in prompt mode) and hint.js (link-by-link resolution without looking up targets, stop when a target leaves home or has `..`); all of tests/test_hooks.sh passes. [after: 1.1]
