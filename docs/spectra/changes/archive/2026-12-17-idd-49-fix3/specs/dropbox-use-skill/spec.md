## MODIFIED Requirements

### Requirement: the skill's action lists are closed and place each subcommand

`plugin/skills/dropbox-use/SKILL.md` SHALL contain four lists of actions in this order: done directly, asked first, done only by the user, never done. Each list SHALL state that it is closed. `dropbox-fix.sh local-status`, `dropbox-fix.sh terminal-result`, `dropbox-fix.sh terminal-cancel` and `dropbox-fix.sh probe` SHALL appear only in the done-directly list, which SHALL have exactly four rows; `probe` SHALL NOT be named, with or without the script name, in the asked-first, done-only-by-the-user or never-done list, and `dropbox-fix.sh download`, `dropbox-fix.sh download-via-terminal` and `dropbox-fix.sh install-tool` SHALL appear only in the asked-first list. The done-only-by-the-user list SHALL hold exactly the Finder "Make Available Offline" step and the step of opening a file with `open` in the user's own Terminal; Claude SHALL NOT run `open` on a Dropbox file. The skill SHALL NOT tell anyone to remove a Terminal download lock: the lock is released by the system.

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

Step 2 of `plugin/skills/dropbox-use/SKILL.md` SHALL have a section headed `先看 Dropbox 的 domain` that tells Claude to run `dropbox-fix.sh probe` at three moments, in a numbered list that states it is closed, and at no other time: (1) before every run of `download` or `download-via-terminal`, the second run under one consent and a run after a repair included; (2) before every hand-over of files to the user in Finder; (3) after `download` prints `stopped=fast_failures`, before the next action. No other part of the skill SHALL define a moment of its own: Step 2, the fast-failure paragraph, the Terminal result row and the Finder section refer to this section. The section SHALL say that a printed `domain_state=` line decides whatever the exit code is, and SHALL act on it by a table that states it is closed and has exactly three rows: `alive` goes on with the step in hand; `startup_failed` stops without asking to download, without opening Terminal and without sending the user to Finder, tells the user the measured state (`domain_state` and, when printed, `domain_startup_error`) without stating a cause as fact, names the `dropbox-fix` skill and the return to Step 1, and says that the Terminal runs made before still count, so that after two runs no third run is made; every other value (`no_process`, `absent`, `unknown`, or no `domain_state=` line) does not stop, is told to the user, goes on with the step in hand, and is marked unverified; the row SHALL NOT call `absent` a contradiction. Its opening paragraph SHALL say that the failed reads were reported and not measured here, and that another way of reading and Finder are expected to fail and unverified; it SHALL NOT say that another way of reading fails the same or that the read failure was measured. The row of the Terminal result table for `exit_code` 0 or 2 SHALL send a result that leaves online-only files to `probe` before the second run, whether or not the result has a `stopped=` line, SHALL NOT run a second Terminal download when the value is `startup_failed`, SHALL leave the measurement before a hand-over to the Finder section, and SHALL NOT call the stop reasons diagnosis only. The section on handing over to Finder SHALL tell Claude to run `probe` before handing over, SHALL say that none of its cases applies when the value is `startup_failed` and that Finder not downloading then is unverified, and SHALL say that the hand-over goes on for the other values. The row of the `download` exit-code table for exit code 2 SHALL NOT name `probe`, and the fast-failure paragraph SHALL NOT exempt a later run from it. The verification table SHALL have exactly one row for this, stating the measurement of 2026-12-17 (macOS 27.4, Dropbox 284.3.5251: `domain_state=startup_failed`, `sqlite_locked`, and `alive` after `fileproviderd` was restarted), that the stop itself has not been run and only the skill's text is tested, and that Finder under `startup_failed` and downloads under the other values are unverified.

#### Scenario: the domain failed to start

- **WHEN** the skill file is read
- **THEN** Claude runs `probe` before it asks to download, and only a `domain_state` of `startup_failed` stops before any download is asked for

##### Example: domain table rows

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section `先看 Dropbox 的 domain` of Step 2
- **THEN** it names `dropbox-fix.sh probe`, `封閉列舉`, `只有這三列`, `不看結束碼`, `只有這三個` and `其他時候不必量`; it has exactly three numbered moments, the first naming `download` and `download-via-terminal`, the second Finder and the third `stopped=fast_failures`; its table has exactly three rows, the row starting `| \`alive\` |` and the row starting `| 其他：` name `繼續原本要做的那一步`, the row starting `| \`startup_failed\` |` names `停下`, `不問下載`, `不開 Terminal`, `Finder`, `dropbox-fix`, `Step 1`, `domain_startup_error`, `次數照算` and `不跑第三次` and does not contain `不是這些檔案或下載方式的問題`, the paragraph before the command names `回報`, `這裡沒有量`, `預期` and `未驗證`, the section contains neither `換一種讀法也一樣` nor `實測過會讓讀取失敗`, and the row starting `| 其他：` names `no_process`, `absent`, `unknown`, `沒有印`, `不停下`, `dump_result` and `未驗證` and does not contain `互相矛盾`

##### Example: a result with files still online-only looks at the domain first

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the row of the Terminal result table that starts `| 4 | \`exit_code\` 是 0 或 2` and the section on handing over to Finder
- **THEN** the row names `probe`, `startup_failed`, `不跑第二次`, `Finder` and `不論結果有沒有` and does not contain `只當作`, and the section names `startup_failed`, `都不適用`, `未驗證`, `跑 \`probe\`` and `繼續交接`; the row of the `download` table that starts `| 2 | 還有檔案是僅線上` does not contain `probe`, the paragraph that starts `輸出有 \`stopped=fast_failures\`` does not contain `不必再跑`, and outside the section Step 2 and Step 3 name `〈先看 Dropbox 的 domain〉` in exactly four places

##### Example: the domain row of the verification table

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table rows that contain `domain_state=startup_failed`
- **THEN** there is exactly one, and it names `2026-12-17`, `27.4`, `sqlite_locked`, `alive`, `沒有實際跑過`, `Finder` and `未驗證`
