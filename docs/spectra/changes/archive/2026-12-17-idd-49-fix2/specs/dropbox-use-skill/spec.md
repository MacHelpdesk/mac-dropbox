## MODIFIED Requirements

### Requirement: the skill's action lists are closed and place each subcommand

`plugin/skills/dropbox-use/SKILL.md` SHALL contain four lists of actions in this order: done directly, asked first, done only by the user, never done. Each list SHALL state that it is closed. `dropbox-fix.sh local-status`, `dropbox-fix.sh terminal-result`, `dropbox-fix.sh terminal-cancel` and `dropbox-fix.sh probe` SHALL appear only in the done-directly list, which SHALL have exactly four rows; `probe` SHALL NOT be named in the asked-first, done-only-by-the-user or never-done list, and `dropbox-fix.sh download`, `dropbox-fix.sh download-via-terminal` and `dropbox-fix.sh install-tool` SHALL appear only in the asked-first list. The done-only-by-the-user list SHALL hold exactly the Finder "Make Available Offline" step and the step of opening a file with `open` in the user's own Terminal; Claude SHALL NOT run `open` on a Dropbox file. The skill SHALL NOT tell anyone to remove a Terminal download lock: the lock is released by the system.

#### Scenario: subcommands sit in their lists

- **WHEN** the skill file is read
- **THEN** `local-status`, `terminal-result`, `terminal-cancel` and `probe` are listed under done directly, `download`, `download-via-terminal` and `install-tool` under asked first, and none of them appears in another list

##### Example: list membership

| Item | Expected list |
| --- | --- |
| `dropbox-fix.sh local-status` | done directly |
| `dropbox-fix.sh terminal-result` | done directly |
| `dropbox-fix.sh terminal-cancel` | done directly |
| `dropbox-fix.sh probe` | done directly |
| `dropbox-fix.sh download` | asked first |
| `dropbox-fix.sh download-via-terminal` | asked first |
| `dropbox-fix.sh install-tool` | asked first |
| Finder "Make Available Offline" | done only by the user |
| opening a file with `open` | done only by the user |
| touching `nucleus.sqlite3` | never done |

##### Example: Claude does not run open

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the `open` row of the done-only-by-the-user list
- **THEN** the row contains the words Claude 不替使用者跑 followed by `open`

##### Example: no lock to clear by hand

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the done-only-by-the-user list and the whole file
- **THEN** the list has exactly two rows, and the file contains neither `殘留的 Terminal 下載鎖` nor `rm -r`

### Requirement: the skill checks the File Provider domain before it asks to download

Step 2 of `plugin/skills/dropbox-use/SKILL.md` SHALL have a section headed `先看 Dropbox 的 domain` that tells Claude to run `dropbox-fix.sh probe` every time `local-status` reports `online_only` greater than 0 without `scan_errors=`, a measurement after a download included, before going on. The section SHALL say that a printed `domain_state=` line decides whatever the exit code is, and SHALL act on it by a table that states it is closed and has exactly three rows: `alive` goes on; `startup_failed` stops without asking to download, without opening Terminal and without sending the user to Finder, tells the user the measured state (`domain_state` and, when printed, `domain_startup_error`) without stating a cause as fact, names the `dropbox-fix` skill and the return to Step 1, and says that the Terminal runs made before still count; every other value (`no_process`, `absent`, `unknown`, or no `domain_state=` line) does not stop, is told to the user, and is marked unverified. The section SHALL NOT contain a sentence that limits `probe` to some of the measurements. Its opening paragraph SHALL say that the failed reads were reported and not measured here, and that another way of reading and Finder are expected to fail and unverified; it SHALL NOT say that another way of reading fails the same or that the read failure was measured. The row of the Terminal result table for `exit_code` 0 or 2 SHALL send a result that leaves online-only files to `probe` first, whether or not the result has a `stopped=` line, SHALL NOT run a second Terminal download or hand over to Finder when the value is `startup_failed`, and SHALL NOT call the stop reasons diagnosis only. The section on handing over to Finder SHALL tell Claude to run `probe` again before handing over, and SHALL say that none of its cases applies when the value is `startup_failed` and that Finder not downloading then is unverified. The row of the `download` exit-code table for exit code 2 SHALL tell Claude to run `local-status` again. The verification table SHALL have exactly one row for this, stating the measurement of 2026-12-17 (macOS 27.4, Dropbox 284.3.5251: `domain_state=startup_failed`, `sqlite_locked`, and `alive` after `fileproviderd` was restarted), that the stop itself has not been run and only the skill's text is tested, and that Finder under `startup_failed` and downloads under the other values are unverified.

#### Scenario: the domain failed to start

- **WHEN** the skill file is read
- **THEN** Step 2 sends an online-only result to `probe`, and only a `domain_state` of `startup_failed` stops before any download is asked for

##### Example: domain table rows

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section `先看 Dropbox 的 domain` of Step 2
- **THEN** it names `dropbox-fix.sh probe`, `封閉列舉`, `只有這三列`, `不看結束碼`, `下載之後再量` and `不跑第二次下載`, and does not contain `不必每次`; its table has exactly three rows, one of them starts `| \`alive\` |`, the row starting `| \`startup_failed\` |` names `停下`, `不問下載`, `不開 Terminal`, `Finder`, `dropbox-fix`, `Step 1`, `domain_startup_error` and `次數照算` and does not contain `不是這些檔案或下載方式的問題`, the paragraph before the command names `回報`, `這裡沒有量`, `預期` and `未驗證`, the section contains neither `換一種讀法也一樣` nor `實測過會讓讀取失敗`, and the row starting `| 其他：` names `no_process`, `absent`, `unknown`, `沒有印`, `不停下`, `dump_result` and `未驗證`

##### Example: a result with files still online-only looks at the domain first

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the row of the Terminal result table that starts `| 4 | \`exit_code\` 是 0 或 2` and the section on handing over to Finder
- **THEN** the row names `probe`, `startup_failed`, `不跑第二次`, `Finder` and `不論結果有沒有` and does not contain `只當作`, and the section names `startup_failed`, `都不適用`, `未驗證` and `再跑一次 \`probe\``; the row of the `download` table that starts `| 2 | 還有檔案是僅線上` names `再跑一次 \`local-status\``

##### Example: the domain row of the verification table

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table rows that contain `domain_state=startup_failed`
- **THEN** there is exactly one, and it names `2026-12-17`, `27.4`, `sqlite_locked`, `alive`, `沒有實際跑過`, `Finder` and `未驗證`
