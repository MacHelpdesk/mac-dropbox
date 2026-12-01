## 1. Prefilter and quick exit

- [ ] 1.1 For "input without the word dropbox starts no second process" (renamed to "input without a word the mode looks for starts no second process"), add the tests tagged `spec-example: skill-trigger-hooks / quick-exit exemption and the form-feed boundary` to tests/test_hooks.sh; see them fail.
- [ ] 1.2 In skill-hint.sh narrow the exemption to slash commands at the start of a JSON string value, add `\f` to VERB_RE, and document the exemption in the header; the tests pass. [after: 1.1]

## 2. Link walk

- [ ] 2.1 For "a path that reaches a Dropbox folder through a symbolic link counts", add the tests tagged `spec-example: skill-trigger-hooks / walking inside Library/CloudStorage and other link-walk cases`; see the out2 and gd rows fail.
- [ ] 2.2 In hint.js never read a link under `Library/CloudStorage/`: Dropbox continues the walk lexically, other providers end it; the tests pass. [after: 2.1]

## 3. Docs

- [ ] 3.1 README, CHANGELOG, CLAUDE.md, plugin.json 0.5.1. [after: 2.2]
