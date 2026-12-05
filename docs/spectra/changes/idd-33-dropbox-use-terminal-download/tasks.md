## 1. Test harness

- [x] 1.1 In tests/test_local.sh, change the `osascript` stub so it answers `iopolicy.js` as before, passes other `-l JavaScript` calls to the real `osascript`, and for every other call records its arguments to `$STUB_STATE/osa_args` and its standard input to `$STUB_STATE/osa_stdin`, then behaves as `$STUB_STATE/osa_mode` says (`ok` exits 0, `fail` exits 1, `hang` sleeps 30 seconds); no test can open a real Terminal window. All existing tests still pass.

## 2. download-via-terminal and runner

- [x] 2.1 For "download-via-terminal runs download in a new Terminal.app window", add tests tagged `spec-example: dropbox-local-files / nothing online-only, no Terminal`, `… / too little space, no Terminal`, `… / AppleScript source holds no path`, `… / osascript refused` and `… / osascript hangs` to tests/test_local.sh; see them fail. [after: 1.1]
- [x] 2.2 For "the Terminal runner records the download", add the test tagged `spec-example: dropbox-local-files / runner records the download` (runs the created `runner.sh` with `/bin/bash`); see it fail. [after: 1.1]
- [x] 2.3 Implement `download-via-terminal` and the runner in plugin/scripts/dropbox-fix.sh (header usage lines, `DROPBOX_FIX_OSA_WAIT`, fixed AppleScript on stdin, run folder files); the tests from 2.1 and 2.2 pass. [after: 2.1, 2.2]

## 3. terminal-result

- [x] 3.1 For "terminal-result reports a Terminal run", add tests tagged `spec-example: dropbox-local-files / not started`, `… / started, not finished`, `… / finished, then removed` and `… / folder without marker refused` to tests/test_local.sh; see them fail. [after: 1.1]
- [x] 3.2 Implement `terminal-result` in plugin/scripts/dropbox-fix.sh; the tests from 3.1 pass and all of tests/test_local.sh passes. [after: 3.1, 2.3]

## 4. Hook

- [x] 4.1 For "a session already using a skill is left alone", add the test tagged `spec-example: skill-trigger-hooks / terminal subcommands belong to dropbox-use` to tests/test_hooks.sh; see it fail.
- [x] 4.2 Add `download-via-terminal` and `terminal-result` to `USE_SUBCOMMANDS` in plugin/scripts/hint.js and update the hook paragraph in README.md that names the dropbox-use subcommands, if any; all of tests/test_hooks.sh passes. [after: 4.1]

## 5. Skill

- [ ] 5.1 For "the skill's action lists are closed and place each subcommand", "asking before download states size, space and eviction", "the skill downloads through Terminal.app when the materialization policy is off or default" and "the verification table records the Terminal.app route as measured", update tests/test_skill_use.sh: the `list membership` rows, `required mentions in the download-via-terminal entry`, `off routes to Terminal`, `the four fall-back cases`, `Step 0 completes after the download` and `Terminal row wording` tests, each tagged `spec-example: dropbox-use-skill / <title>`; drop the tests of the removed requirement's Examples; see the new ones fail.
- [ ] 5.2 Rewrite plugin/skills/dropbox-use/SKILL.md: Step 0 task 3 notes, the four action lists, Step 2 and Step 3 (ask, `download-via-terminal`, poll `terminal-result` with a bounded wait, `local-status`, the closed list of four fall-backs to Finder), and the verification-table row for the Terminal route as measured; all of tests/test_skill_use.sh passes. [after: 5.1, 3.2]

## 6. Docs and version

- [ ] 6.1 README.md (scripts list, verification table, status line), CHANGELOG.md (0.9.0 entry with what was only tested with stubs and what was measured), CLAUDE.md (scripts table), plugin/.claude-plugin/plugin.json version 0.9.0; tests/test_probe.sh, tests/test_kb.sh, tests/test_local.sh, tests/test_skill_use.sh, tests/test_hooks.sh, tests/test_privacy.sh and scripts/check-privacy.sh all pass. [after: 5.2, 4.2]
