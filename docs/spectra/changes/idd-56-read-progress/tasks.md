## 1. Test stubs

- [ ] 1.1 The `stat` stub in `tests/test_local.sh` answers `%b` (allocated blocks) for each file: from `$STUB_STATE/blocks` (`name<TAB>blocks` lines, default 0), and for a file listed in `$STUB_STATE/grow` it adds one block at every `stat` call; the `dd` stub gets a `$STUB_STATE/slow` list whose reads return after about five seconds and then make the file local. Verification: `bash tests/test_local.sh` run before the script changes fails only on the new and updated Examples of section 2.

## 2. dropbox-local-files tests first (each fails before section 3)

- [ ] 2.1 [after: 1.1] Update the test tagged `spec-example: dropbox-local-files / two of three files online-only` for the requirement `local-status reports online-only files by the dataless flag`: `online_only_allocated_bytes=1024` and the new key order. Verification: it fails before 3.2 and passes after.
- [ ] 2.2 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a partly downloaded file reports its allocated bytes` for the requirement `download reports files still online-only when its retries end`. Verification: it fails before 3.2 and passes after.
- [ ] 2.3 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / no allocated-bytes line when everything is local`. Verification: passes before and after 3.2 (it pins that the line is left out).
- [ ] 2.4 [after: 1.1] Update the key-order assertion of the test tagged `spec-example: dropbox-local-files / offline run stops after three timeouts` to `stopped downloaded still_online_only still_online_only_allocated_bytes`. Verification: it fails before 3.2 and passes after.
- [ ] 2.5 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a stopped read names the limit and the allocated bytes` for the requirement `each download read is bounded by a timeout`. Verification: it fails before 3.1 and passes after.
- [ ] 2.6 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a growing file is read past DROPBOX_FIX_READ_WAIT`. Verification: it fails before 3.1 (the read is stopped at two seconds) and passes after.
- [ ] 2.7 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / a growing file is stopped at DROPBOX_FIX_READ_MAX`, including that no read process is left running. Verification: it fails before 3.1 and passes after.
- [ ] 2.8 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / an upper limit below the wait counts as the wait`. Verification: it fails before 3.1 and passes after.
- [ ] 2.9 [after: 1.1] Add the test tagged `spec-example: dropbox-local-files / an upper limit that is not whole seconds is a usage error`. Verification: it fails before 3.3 and passes after.

## 3. dropbox-fix.sh

- [ ] 3.1 [after: 2.8] `read_one` samples the file's allocated blocks once a second and stops the read when `DROPBOX_FIX_READ_WAIT` seconds pass without growth or `DROPBOX_FIX_READ_MAX` seconds pass since its start; the stderr stop line names the limit and the allocated bytes; TERM, bounded wait and KILL are unchanged, and the line that records `READ_PID=$!` keeps its text (a DEBUG-trap test matches it). Verification: 2.5 to 2.8 pass, and the existing tests tagged `hanging read stopped after two seconds`, `offline run stops after three timeouts` and `a signal while a read is being started` still pass.
- [ ] 3.2 [after: 2.4] `local-status` prints `online_only_allocated_bytes=` after `online_only_bytes=`, and `download` prints `still_online_only_allocated_bytes=` after `still_online_only=` when files remain. Verification: 2.1 to 2.4 pass.
- [ ] 3.3 [after: 2.9] `download` reads `DROPBOX_FIX_READ_MAX` (default 3600; 1 to 5 digits, else usage and exit 64; below `DROPBOX_FIX_READ_WAIT` counts as it). Verification: 2.9 passes; `bash tests/test_local.sh` passes as a whole.

## 4. dropbox-use skill

- [ ] 4.1 Add the test tagged `spec-example: dropbox-use-skill / the paragraph for a run without a stop reason` to `tests/test_skill_use.sh`, for the requirement `the skill explains a run that ends with files still online-only and no stop reason`. Verification: it fails before 4.3 and passes after.
- [ ] 4.2 Add the test tagged `spec-example: dropbox-use-skill / the verification table marks read progress as not verified` to `tests/test_skill_use.sh`. Verification: it fails before 4.3 and passes after.
- [ ] 4.3 [after: 4.2] Step 3 of `plugin/skills/dropbox-use/SKILL.md` gets the paragraph that starts with `輸出沒有 \`stopped=\``, the exit-code 64 row names `DROPBOX_FIX_READ_MAX`, the stderr and timeout paragraphs describe the growth rule, and `## 驗證到哪裡` gets the `st_blocks` row marked `未驗證`. ASSUMPTION: asking before a rerun with a larger limit is the conservative default the unattended diagnose took (Choice Default Record on #56); the maintainer may choose otherwise. Verification: 4.1 and 4.2 pass; `bash tests/test_skill_use.sh` passes as a whole; content review that no Terminal-route subcommand name was added.

## 5. Documents and version

- [ ] 5.1 [after: 3.3] `README.md` (local-status output example, the download section, the verification table row for read progress marked not verified), `CLAUDE.md` (Scripts table rows for local-status and download, and the rule that every download read has an upper limit, now naming `DROPBOX_FIX_READ_MAX`), `CHANGELOG.md` (a 0.10.3 section) and `plugin/.claude-plugin/plugin.json` (version 0.10.3) say what the code now does and mark the unmeasured premise as not verified. Verification: content review; `bash scripts/check-version-bump.sh origin/main` and `bash scripts/check-privacy.sh` pass; every `tests/test_*.sh` passes.
