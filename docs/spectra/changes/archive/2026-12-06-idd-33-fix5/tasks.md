## 1. Scripts

- [x] 1.1 For "download-via-terminal runs download from a private run folder", give `run_root` the rule for the folders on the way (`ancestor_ok`: owner, group and others write unless sticky, no ACL entry that allows), refuse a linked level below the home folder, and use the physical path; tests tagged `a group-writable folder on the way is refused`, `a linked level is refused`, `a deny-only ACL on the home folder is accepted` and `the path handed to Terminal is physical` pass.
- [x] 1.2 For "the Terminal runner claims the run and checks what it runs", check `..` like `.` before writing anything; all of tests/test_local.sh passes (348). [after: 1.1]

## 2. Docs

- [x] 2.1 README.md, CHANGELOG.md, CLAUDE.md and plugin/skills/dropbox-use/SKILL.md state the rule in their contract paragraphs, with the reason deny-only entries are accepted; every test suite and scripts/check-privacy.sh pass. [after: 1.2]
