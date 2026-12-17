## MODIFIED Requirements

### Requirement: the skill explains a download stopped by refused reads

Step 3 of `plugin/skills/dropbox-use/SKILL.md` SHALL tell Claude, when `download` prints `stopped=fast_failures`, that the reads were refused rather than timed out, in the paragraph that starts with `輸出有`, to run `probe` first and stop as the domain table of Step 2 says when `domain_state` is `startup_failed`, then to run `local-status` and handle `materialize_policy`, and otherwise to ask the user to check Dropbox itself (menu bar icon, paused, signed out, restarting Dropbox) before running `download` again.

#### Scenario: stopped by fast failures

- **WHEN** the skill file is read
- **THEN** Step 3 names `stopped=fast_failures` and routes it to checking the policy and Dropbox itself

##### Example: fast-failure guidance

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 3
- **THEN** it finds `stopped=fast_failures`, `materialize_policy` and `選單列` in that section, and the paragraph that starts `輸出有 \`stopped=fast_failures\`` names `probe`, `startup_failed` and `materialize_policy`

### Requirement: the skill checks the File Provider domain before it asks to download

Step 2 of `plugin/skills/dropbox-use/SKILL.md` SHALL have a section headed `先看 Dropbox 的 domain` that tells Claude to run `dropbox-fix.sh probe` every time `local-status` reports `online_only` greater than 0 without `scan_errors=`, a measurement after a download included, before going on. The section SHALL say that a printed `domain_state=` line decides whatever the exit code is, and SHALL act on it by a table that states it is closed and has exactly three rows: `alive` goes on; `startup_failed` stops without asking to download, without opening Terminal and without sending the user to Finder, and names the `dropbox-fix` skill and the return to Step 1; every other value (`no_process`, `absent`, `unknown`, or no `domain_state=` line) does not stop, is told to the user, and is marked unverified. The section SHALL NOT contain a sentence that limits `probe` to some of the measurements. The row of the Terminal result table for `exit_code` 0 or 2 SHALL send a result that leaves online-only files to `probe` first, whether or not the result has a `stopped=` line, SHALL NOT run a second Terminal download or hand over to Finder when the value is `startup_failed`, and SHALL NOT call the stop reasons diagnosis only. The section on handing over to Finder SHALL say that none of its cases applies when the value is `startup_failed` and that Finder not downloading then is unverified. The verification table SHALL have exactly one row for this, stating the measurement of 2026-12-17 (macOS 27.4, Dropbox 284.3.5251: `domain_state=startup_failed`, `sqlite_locked`, and `alive` after `fileproviderd` was restarted), that the stop itself has not been run and only the skill's text is tested, and that Finder under `startup_failed` and downloads under the other values are unverified.

#### Scenario: the domain failed to start

- **WHEN** the skill file is read
- **THEN** Step 2 sends an online-only result to `probe`, and only a `domain_state` of `startup_failed` stops before any download is asked for

##### Example: domain table rows

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section `先看 Dropbox 的 domain` of Step 2
- **THEN** it names `dropbox-fix.sh probe`, `封閉列舉`, `只有這三列`, `不看結束碼`, `下載之後再量` and `不跑第二次下載`, and does not contain `不必每次`; its table has exactly three rows, one of them starts `| \`alive\` |`, the row starting `| \`startup_failed\` |` names `停下`, `不問下載`, `不開 Terminal`, `Finder`, `dropbox-fix` and `Step 1`, and the row starting `| 其他：` names `no_process`, `absent`, `unknown`, `沒有印`, `不停下`, `dump_result` and `未驗證`

##### Example: a result with files still online-only looks at the domain first

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the row of the Terminal result table that starts `| 4 | \`exit_code\` 是 0 或 2` and the section on handing over to Finder
- **THEN** the row names `probe`, `startup_failed`, `不跑第二次`, `Finder` and `不論結果有沒有` and does not contain `只當作`, and the section names `startup_failed`, `都不適用` and `未驗證`

##### Example: the domain row of the verification table

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table rows that contain `domain_state=startup_failed`
- **THEN** there is exactly one, and it names `2026-12-17`, `27.4`, `sqlite_locked`, `alive`, `沒有實際跑過`, `Finder` and `未驗證`
