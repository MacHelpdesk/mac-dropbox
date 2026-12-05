## 1. Scripts

- [x] 1.1 For "local-status reports online-only files by the dataless flag" and "a scan that cannot read every file stops download", add tests tagged `spec-example: dropbox-local-files / unreadable subfolder reported` and `spec-example: dropbox-local-files / unreadable subfolder stops download` to tests/test_local.sh (a subfolder whose mode is set to 000 so it cannot be listed, restored before teardown); see them fail.
- [x] 1.2 For "download-via-terminal runs download in a new Terminal.app window", add tests tagged `untrusted temporary folder refused`, `unsafe characters in the run folder path refused`, `relative temporary folder resolved`, `invalid wait value` and `a trailing newline is kept`; make the `osascript hangs` test require the stub's PID; see the new ones fail.
- [x] 1.3 For "terminal-result reports a Terminal run", extend `folder without marker refused` (named folder without marker, ancestor named like a run folder, symlink with two trailing slashes) and add `unreadable result kept` and `finished implies started`; see them fail.
- [x] 1.4 Change plugin/scripts/dropbox-fix.sh: `dropbox_path` sets a variable instead of printing; `scan` counts errors; `local-status` prints `scan_errors=`; `download` and `download-via-terminal` exit 7 on scan errors; temporary-folder checks, safe-character check, `DROPBOX_FIX_OSA_WAIT` check, checked handoff writes, bounded `stop_osa`; runner publishes the status only after writing it; `terminal-result` validation, order, kept folder and own-file removal, SECONDS check. All of tests/test_local.sh passes. [after: 1.1, 1.2, 1.3]

## 2. Skill

- [x] 2.1 For "the skill downloads through Terminal.app when the materialization policy is off or default", update tests/test_skill_use.sh: the fall-back row 1 names `run_dir`, the new `spec-example: dropbox-use-skill / attempts are counted` test, and exact-name matching in `list membership` and a single row in `Terminal row wording`; see the new checks fail.
- [x] 2.2 Rewrite the Terminal section of Step 3 in plugin/skills/dropbox-use/SKILL.md by attempt, add row 7 to the download table, update the fall-back list; all of tests/test_skill_use.sh passes. [after: 2.1, 1.4]

## 3. Docs

- [x] 3.1 README.md and CHANGELOG.md (0.9.0 entry) describe exit 7, `scan_errors=`, the temporary-folder and run-folder checks; test counts updated; every test suite and scripts/check-privacy.sh pass. [after: 2.2]
