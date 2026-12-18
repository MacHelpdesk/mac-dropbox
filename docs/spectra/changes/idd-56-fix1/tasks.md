## 1. Test stubs

- [x] 1.1 In `tests/test_local.sh`, the `stat` stub prints `12a` at a `%b` read of a file listed in `$STUB_STATE/bad_blocks`, and a helper writes a `BASH_ENV` file whose `kill` function reports a read as still running after TERM (`kill -0` succeeds) and ignores `kill -9` while `$STUB_STATE/stuck` exists, passing everything else to the builtin. Verification: the existing tests of `tests/test_local.sh` still pass with the changed stub.

## 2. Tests first

- [x] 2.1 [after: 1.1] The test tagged `spec-example: dropbox-local-files / a read that grows and then stops is stopped after the wait` checks that the stop line reports 4 to 6 seconds, for the requirement `each download read is bounded by a timeout`. Verification: it fails when growth tracking in `read_one` is removed.
- [x] 2.2 The test tagged `spec-example: dropbox-local-files / a partly downloaded file reports its allocated bytes` compares the whole stdout. Verification: it fails when `still_online_only_allocated_bytes=` is printed after the `online_only_file=` lines.
- [x] 2.3 The tests tagged `a growing file is stopped at DROPBOX_FIX_READ_MAX` and `an upper limit below the wait counts as the wait` check a range of seconds in the stop line and a run time within the Example's range. Verification: both pass.
- [x] 2.4 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a slow stat does not stretch the wait`. Verification: it fails when the clock-based no-growth check is removed.
- [x] 2.5 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / when both limits have passed, the stop line names the one that came first`. Verification: it fails before 3.1 and passes after.
- [x] 2.6 Add the tests tagged `spec-example: dropbox-local-files / leading zeros in the upper limit are decimal` and `spec-example: dropbox-local-files / an empty upper limit is a usage error`. Verification: both pass.
- [x] 2.7 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a block count that is not a whole number counts as no growth`. Verification: it passes.
- [x] 2.8 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a read that cannot be stopped names its limit`. Verification: it passes, and it fails when the line drops the limit.
- [x] 2.9 Add the test tagged `spec-example: dropbox-use-skill / the Terminal waiting rule names the longest read` to `tests/test_skill_use.sh`, for the requirement `the skill's Terminal waiting rule states how long a growing read can last`. Verification: it fails before 4.1 and passes after.

## 3. dropbox-fix.sh

- [x] 3.1 [after: 2.5] In `read_one`, when the no-growth condition and the upper-limit condition hold at the same check, the stop counts as the one whose deadline came first on the clock (no growth when both came in the same second); `DROPBOX_FIX_READ_WAIT` is used only in `[ ]` comparisons. The line that records `READ_PID=$!` keeps its text. Verification: 2.5 passes; all of `tests/test_local.sh` passes.

## 4. Skill and documents

- [x] 4.1 [after: 2.9] `plugin/skills/dropbox-use/SKILL.md`: the Terminal waiting rule says that a read that keeps making progress can last up to 3600 seconds so the waiting may end before the download, and that the Terminal route cannot change the limits (without naming the variables); the Step 2 row for `online_only_allocated_bytes` says that a value above 0 means at least one online-only file already takes space on this Mac. `README.md`: the same wording, the sample line marked as an illustration, current test counts. `CHANGELOG.md` 0.10.3: the limits apply when growth is seen, the checks wait for `stat` (#59), the clock counts time asleep (#61), the stop line names the limit that came first, the line of a read that could not be stopped. `CLAUDE.md`: the rule on download's limits mentions the check order. Verification: 2.9 passes; `bash tests/test_skill_use.sh` passes; content review.
