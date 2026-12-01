## 1. Reading the policy

- [x] 1.1 Test first for "the materialization policy is read without changing it": in tests/test_local.sh add the test tagged `spec-example: dropbox-local-files / one word, no setter`, which runs plugin/scripts/iopolicy.js with the real osascript and checks the output is one of default, off, on, unknown and the source has no setiopolicy_np; see it fail because the script does not exist.
- [x] 1.2 Add plugin/scripts/iopolicy.js (JXA, ES5, output through one `out` helper like kb.js) that binds getiopolicy_np, maps 0/1/2 to default/off/on and anything else or a failed call to unknown; the 1.1 test passes. [after: 1.1]

## 2. local-status reports the policy

- [x] 2.1 Test first for "local-status reports online-only files by the dataless flag": add an osascript stub to the test setup that answers iopolicy.js from $STUB_STATE/policy (default when absent) and passes everything else to the real osascript; update the test tagged `spec-example: dropbox-local-files / two of three files online-only` to expect `materialize_policy=default` as the fifth line, and add the test tagged `spec-example: dropbox-local-files / policy off is reported`; see both fail. [after: 1.2]
- [x] 2.2 In plugin/scripts/dropbox-fix.sh add a `materialize_policy` helper that runs iopolicy.js and prints unknown when it fails or prints something other than the four words, and make local_status print `materialize_policy=<value>` last; the 2.1 tests and every other test in tests/test_local.sh pass. [after: 2.1]

## 3. download reads nothing when the materialization policy is off

- [x] 3.1 Test first for "download reads nothing when the materialization policy is off": add the tests tagged `spec-example: dropbox-local-files / two online-only files, policy off` (stdout has materialize_policy=off, stderr not empty, no stubbed read, both files still dataless, exit 5) and `spec-example: dropbox-local-files / policy unknown still downloads`; see the first fail. [after: 2.2]
- [x] 3.2 In download, after the online_only=0 check and before the free-space check, stop with exit 5 when the helper prints off, printing `materialize_policy=off` on stdout and one reason line on stderr; update the usage text's exit codes; the 3.1 tests and all of tests/test_local.sh pass. [after: 3.1]

## 4. The skill hands the download to the user when the materialization policy is off

- [x] 4.1 Test first for "the skill hands the download to the user when the materialization policy is off": in tests/test_skill_use.sh add the test tagged `spec-example: dropbox-use-skill / off hand-off wording`; see it fail on the current skill text. [after: 3.2]
- [x] 4.2 Edit plugin/skills/dropbox-use/SKILL.md: replace the unconditional sentence about plain reads with the measured condition; in Step 1 add the materialize_policy key; in Step 2 route materialize_policy=off to the user's Finder offline step and a second local-status instead of download; add exit code 5 to the Step 3 table; record in the verification table the 2026-12-01 measurement and the untested items (Finder hand-off under off, open). The 4.1 test and all of tests/test_skill_use.sh pass. [after: 4.1]

## 5. Docs and release

- [x] 5.1 Update README.md (local-status output example, download exit codes, verification table), CLAUDE.md (Scripts table entry for iopolicy.js; local-status and download rows), CHANGELOG.md (0.4.0 entry) and plugin/.claude-plugin/plugin.json version 0.4.0; verify with `bash scripts/check-version-bump.sh` if it runs locally, `python3 -m json.tool plugin/.claude-plugin/plugin.json`, and `claude plugin validate plugin`. [after: 4.2]
- [x] 5.2 Run every test script under tests/ and `bash -n` on every shell script; all pass. [after: 5.1]
