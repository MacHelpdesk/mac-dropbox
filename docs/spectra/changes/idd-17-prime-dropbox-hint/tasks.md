## 1. Prompt side

- [ ] 1.1 Test first for "a stuck-Dropbox prompt gets one hint naming dropbox-fix" and "a prompt that names Dropbox gets one hint listing both skills": in tests/test_hooks.sh add a `prime` kind, update the test tagged `spec-example: skill-trigger-hooks / prompts and hints`, and add the tests tagged `spec-example: skill-trigger-hooks / prime once per session` and `spec-example: skill-trigger-hooks / slash command before a Dropbox prompt`; see them fail.
- [ ] 1.2 In hint.js add the `hint-prime` verdict; in skill-hint.sh print the prime hint after creating the `prime` marker, and make a slash command create the `prime` marker too; the 1.1 tests pass. [after: 1.1]

## 2. Bash side

- [ ] 2.1 Test first for "the first batch file command in a Dropbox folder is refused once" and "a path that reaches a Dropbox folder through a symbolic link counts": add the tests tagged `spec-example: skill-trigger-hooks / reading commands` and `spec-example: skill-trigger-hooks / links into a Dropbox folder` (the links test builds its tree under the test's temporary directory); see them fail. [after: 1.2]
- [ ] 2.2 In hint.js add the reading verbs and the symbolic-link resolution (nearest existing ancestor, at most 32 words); reword the refusal in skill-hint.sh to cover reading; the 2.1 tests and every earlier test pass. [after: 2.1]

## 3. Prefilter

- [ ] 3.1 Test first for "input without the word dropbox starts no second process": update the test tagged `spec-example: skill-trigger-hooks / osascript invocations counted by a stub` with the new rows; see the new rows fail. [after: 2.2]
- [ ] 3.2 In skill-hint.sh make the bash-mode prefilter a whole-word verb check with `[[ =~ ]]` and the marker quick exit per mode; all of tests/test_hooks.sh passes. [after: 3.1]

## 4. Docs and release

- [ ] 4.1 Update README.md (〈plugin 會自己做的事〉: the prime hint, the reading verbs, symbolic links, cost), CHANGELOG.md, CLAUDE.md (hint.js lists) and plugin.json version 0.4.0; run every test under tests/, `bash -n`, scripts/check-privacy.sh and `scripts/check-version-bump.sh origin/main`. [after: 3.2]
