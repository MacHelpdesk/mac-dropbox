## 1. download

- [ ] 1.1 For "download reads nothing when the materialization policy is off", "download refuses when free space is smaller than the online-only total" and "download reads online-only files until none remain", make the osascript stub default to `on`, and add the tests tagged `spec-example: dropbox-local-files / policy default` and `spec-example: dropbox-local-files / policy off with too little space` to tests/test_local.sh; see the default test fail.
- [ ] 1.2 Stop download for `off` and `default` in dropbox-fix.sh; all of tests/test_local.sh passes. [after: 1.1]

## 2. skill

- [ ] 2.1 For "the skill's action lists are closed and place each subcommand" and "the skill hands the download to the user when the materialization policy is off", add the open row to the `spec-example: dropbox-use-skill / list membership` test and the `spec-example: dropbox-use-skill / default is handed off like off` test to tests/test_skill_use.sh; see them fail.
- [ ] 2.2 Update dropbox-use SKILL.md (Step 0 task 3, Step 2, the user-only list, the verification table with the Terminal.app measurement); all tests pass. [after: 2.1]

## 3. Docs

- [ ] 3.1 README, CHANGELOG, CLAUDE.md, plugin.json 0.6.0. [after: 2.2]
