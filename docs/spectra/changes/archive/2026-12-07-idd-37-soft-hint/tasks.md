## 1. Soft reminders

- [x] 1.1 For "a Dropbox working directory gets one reminder on a prompt that does not name Dropbox", "a Bash command or Read in a Dropbox folder that is not refused gets one soft reminder" and the modified requirements "the first batch file command in a Dropbox folder is refused once", "only decoded prompt, command and cwd fields are matched", "input without a word the mode looks for starts no second process", "the hook configuration is bounded and points at the plugin's script" and "the plugin states that it runs hooks", add and update the tests in tests/test_hooks.sh; see the new tests fail.
- [x] 1.2 Implement in skill-hint.sh, hint.js and hooks.json; update README, CHANGELOG, CLAUDE.md, both skill files and plugin.json (0.8.2); all tests pass. [after: 1.1]
