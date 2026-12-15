## MODIFIED Requirements

### Requirement: the verification table records the Terminal.app route as measured

The verification table of `plugin/skills/dropbox-use/SKILL.md` SHALL have one row for downloading through Terminal.app that states the measurements of 2026-12-05 (macOS 27.3, Dropbox 282.3.8974): `materialize_policy=on` in a Terminal.app window opened through `osascript` and `off` inside a tmux started from Claude Code; a first try that read files back to back, in which no read finished within the 300-second limit and `fileproviderd` exited on its own at 18:40 (MacHelpdesk/mac-dropbox#34); and a second try from 18:59 to 19:24, one file per window with 180 seconds between files, in which all five remaining files were downloaded and `fileproviderd`'s pid did not change. The row SHALL also state the run of 2026-12-06 with the bash version of `download-via-terminal` (one online-only file of about 150 KB, read in 154 seconds, `exit_code=0`, `fileproviderd`'s pid unchanged), and the run of 2026-12-16 with the version that uses the `dropbox-run` tool (built locally and named by `DROPBOX_FIX_TOOL`; one online-only file of about 190 KB, read in 117 seconds after a pause of 180, `exit_code=0`, `fileproviderd`'s pid unchanged), and the run of the same day with the released 0.10.0, installed through `install-tool` (one online-only file of about 47 KB, read in 200 seconds with no pause because the last read was more than 180 seconds earlier, `exit_code=0`, `fileproviderd`'s pid unchanged) and a `terminal-cancel` right after the window was opened (`cancelled=yes`, nothing downloaded), and SHALL say that a cancel or an interruption while a file is being read has not been tried on a real Terminal (`未驗證`). The table SHALL also have one row that names the installed `dropbox-run` and states that its trust is the trust of the plugin's own scripts (`等同 plugin`), with the decision's date `2026-12-06`. The table SHALL have one row for the changes of verify round 2 of MacHelpdesk/mac-dropbox#36 that says they were checked only in tests with stand-ins (`只在測試裡用替身`), and that names what no test reaches, among it that a tool ended by SIGKILL leaves its `tool.XXXXXX` folder behind; since round 3 the same row covers that round, says that the wrapper becomes the tool (`exec`), and the skill no longer says that any signal is not passed on; since round 4 it covers that round as well, names the 10-second wait for the run lock, and says that a copy folder is left behind by SIGKILL or by a signal before the executable has been loaded and is removed a day later, since round 5 by the next invocation whose tool matched the pin (`通過核對的執行`), with no copy made or removed under `DROPBOX_FIX_TOOL`, and it names as not covered that a wrapper bash started with SIGINT ignored cannot catch it (`bash 的限制`); since round 6 it says that only an exit code 1 from a copy that could not be prepared (`準備複本失敗`) removes nothing but its own copy while an exit code 1 of the tool itself is not bound by that (`不在此限`), names the linked install folder, the trailing slash, `xpg_echo`, `pace` and the backslash, and says of the test of the scan whose leader has ended that it cannot tell the launcher's two branches apart (`分不出`); the row that names the installed `dropbox-run` SHALL say that the checked copy is made next to the installed file (`安裝檔旁邊`) and that an install folder another account can write to is outside what is guarded (`不在防護範圍`).

#### Scenario: the Terminal row

- **WHEN** the verification table is read
- **THEN** the Terminal.app row gives the dates, the versions, the tries and their results, and says what has not been tried with the `dropbox-run` version

##### Example: Terminal row wording

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the one verification-table row that names both `download-via-terminal` and `282.3.8974`
- **THEN** the row contains `2026-12-05`, `tmux`, `18:59`, `五個`, `#34`, `2026-12-06`, `154`, `dropbox-run`, `2026-12-16`, `install-tool`, `47 KB`, `cancelled=yes` and `未驗證`

##### Example: the trust row

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table row that names the installed `dropbox-run`
- **THEN** the row contains `等同 plugin` and `2026-12-06`

##### Example: the round 2 row

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table row that names `#36` and `第 2 到 8 輪`
- **THEN** there is exactly one such row, it contains `只在測試裡用替身`, `exec`, `tool.XXXXXX`, `DEBUG trap`, `sandbox`, `長度不限`, `最多 10 秒`, `超過一天`, `載入完成之前`, `通過核對的執行`, `DROPBOX_FIX_TOOL`, `bash 的限制` and `沒有在真的 Terminal 與 Dropbox 上跑過`, and it does not contain `282.3.8974`; the file does not contain `不轉送`; and the row that names the installed `dropbox-run` contains `安裝檔旁邊` and `不在防護範圍`
