## 1. Rename

- [ ] 1.1 For "a stuck-Dropbox prompt gets one hint naming dropbox-fix", "the first batch file command in a Dropbox folder is refused once", "a session already using a skill is left alone", "input without a word the mode looks for starts no second process" and "a prompt that names Dropbox gets one hint listing both skills", update tests/test_hooks.sh to the new full names and add a prompt with the new prefix `/mac-dropbox:dropbox-use` next to the old one; see them fail.
- [ ] 1.2 Rename in plugin.json (0.7.0), the hook texts and slash prefixes (old and new), the local knowledge-base path with a fallback to the old folder, tests/test_kb.sh, and the docs; all tests pass. [after: 1.1]
