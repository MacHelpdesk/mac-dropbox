## MODIFIED Requirements

### Requirement: the skill downloads through Terminal.app when the materialization policy is off or default

`plugin/skills/dropbox-use/SKILL.md` SHALL say that a plain read downloads an online-only file only when `local-status` reports a `materialize_policy` other than `off`, and SHALL NOT say without that condition that a plain read downloads the file. Every time Step 1, Step 3 or the Finder step measures with `local-status`, the skill SHALL tell Claude to check `scan_errors=` first and, when it is present, not to take `online_only=0` as nothing to download and not to go on to Step 4. When `local-status` reports `materialize_policy=off` or `materialize_policy=default`, the skill SHALL tell Claude not to run `download`, to ask first, then to run `download-via-terminal`, read the result with `terminal-result` by its run id, and run `local-status` again. It SHALL say that `download-via-terminal` downloads one file at a time with a 180-second pause and stops the whole batch when `fileproviderd` restarts (`stopped=fileproviderd_restarted`), and SHALL tell Claude, in that case, to stop without a second run and without the Finder step and to tell the user. After a Terminal run finishes the skill SHALL give one ordered, closed table, applied top-down with the first matching row deciding: (1) `stopped=fileproviderd_restarted`, `stopped=read_not_stopped` or `stopped=unknown` stops the flow with no second run and no Finder step; (2) `exit_code` 1, 4, 7, 8 or 9 stops the flow; (3) `exit_code=5` is Finder case (c); (4) `exit_code` 0 or 2 leads to `local-status`, where `scan_errors=` stops the flow, `online_only=0` goes to Step 4, and remaining online-only files lead to a second `download-via-terminal` with the same consent after the first run and to Finder case (d) after the second; (5) any other exit code stops the flow. `stopped=` is read only from the line `terminal-result` prints before the output. `download-via-terminal` printing `online_only=0` SHALL NOT count as a run; when `local-status` then finds online-only files Claude SHALL go back to Step 2 and ask again. A direct `download` that exits 0 SHALL be followed by a complete `local-status` before Step 4, and one that exits 5 SHALL lead to asking for the Terminal route with its own disclosures before running it. The skill SHALL hand the download to the user's Finder step in exactly these five cases, stated as a closed list: (a) `download-via-terminal` exits 6 without printing `run_id=`; (b) `terminal-result` still reports `started=no` after waiting and `terminal-cancel` then reports `cancelled=yes`; (c) the Terminal download reports `exit_code=5`; (d) after the second `download-via-terminal` run, handled by row 4 of the table, a `local-status` without `scan_errors=` still reports online-only files; (e) `download-via-terminal` exits 10 (no verified `dropbox-run` tool) and stderr names only the Finder route (this plugin version pins no tool, or `DROPBOX_FIX_TOOL` is set to a value that cannot be used), the user declines `install-tool`, or `install-tool` does not exit 0; an exit code 10 of `terminal-result` or `terminal-cancel` is not this case; when `install-tool` exits 0, `download-via-terminal` is run again with the same consent. The exit-code table of `download-via-terminal` SHALL have a row of its own for exit code 1 without `run_id=` whose stderr says that `dropbox-run` is installed but could not be prepared: Claude SHALL stop and give the user that stderr, SHALL NOT ask about `install-tool` and SHALL NOT take the Finder route; the skill SHALL say the same for `terminal-result` and `terminal-cancel`. Every exit code of the three Terminal subcommands SHALL have a next step: the table of `download-via-terminal` SHALL have a row for an interrupted launch (129, 130 or 143: read the run when `run_id=` was printed, otherwise tell the user and neither run again nor go to Finder) and its row for exit code 10 SHALL tell the two forms of stderr apart, the Finder route alone (no pinned tool, or an unusable `DROPBOX_FIX_TOOL`) and `install-tool`; `terminal-result` and `terminal-cancel` SHALL each have a closed table with rows for 0, 1, 10, 64 and 129, 130 or 143, in which exit code 10 (the tool is gone after the run id was issued) is not a Finder case: the run may still start or be reading, so Claude tells the user not to download the same files in Finder meanwhile and asks about `install-tool` as the action lists say, and exit code 1 of `terminal-cancel` does not go to Finder either. The skill SHALL say what can be read again after a removal that was not completed: the result, when the removal failed before the three result files, and not necessarily when it failed at one of them. Where the skill handles `interrupted=yes`, it SHALL tell Claude to run `local-status` and to check `scan_errors=` first, by reference to the rule of Step 2, before giving the result to the user. When a run has started but not finished within the waiting budget the skill states, Claude SHALL stop waiting, tell the user the run id, not start the Finder step on its own and not suggest downloading the same files in Finder meanwhile; the skill SHALL say that the budget is a limit on waiting in the conversation, not on the download, and that `terminal-result` can be called again with the same run id. The Terminal section SHALL NOT tell Claude to change `DROPBOX_FIX_READ_WAIT`. The exit-code table for `download` SHALL keep a row for exit code 5 and have a row for exit code 7. The third task of Step 0 (download and measure again) SHALL be completed only after a complete `local-status` reports `online_only=0`, with the note `經 Terminal.app 下載` when a Terminal run finished, `不需要下載` when `download-via-terminal` started nothing, or `由使用者下載`; going back to Step 2 to ask again SHALL NOT reset the count of Terminal runs. The Terminal section SHALL state the contract (the runs folder, mode 700, no ACL at all, other accounts only), that the work is done by the `dropbox-run` tool and that without it the Finder route is used, that exit code 9 means another Terminal download or a read it started is still running and that the system releases the lock when they end, that a launcher exit code 1 after `run_id=` was printed means the run may have started, and that with no trustworthy record the first read waits the full 180 seconds.

#### Scenario: policy off in the skill text

- **WHEN** the skill file is read
- **THEN** it routes `materialize_policy=off` and `default` to `download-via-terminal` and `terminal-result`, states the pacing and the restart stop, lists the five fall-back cases as a closed list, and keeps exit codes 5 and 7 in the download table

##### Example: off routes to Terminal

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 2
- **THEN** the line that handles `materialize_policy=off` also names `materialize_policy=default`, `download-via-terminal` and `terminal-result`; the download exit-code table has a row whose first cell is `5`; and the file does not contain the sentence `一般的讀取本來就會讓那個檔案下載`

##### Example: the five fall-back cases

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the fall-back list
- **THEN** it states that the list is closed, has exactly five rows, row 1 names exit 6 and `run_id`, row 2 names `started=no` and `terminal-cancel`, row 3 names `exit_code=5`, row 4 names `第二次`, `local-status` and `scan_errors=` and does not name `exit_code=2`, row 5 names `10`, `install-tool` and `沒有指定工具`, and the section names the Finder offline wording

##### Example: Step 0 completes after the download

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the Step 0 section
- **THEN** it names `materialize_policy`, `default`, `online_only=0`, `scan_errors=`, and the notes `經 Terminal.app 下載` and `由使用者下載`

##### Example: attempts are counted

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the Terminal section of Step 3
- **THEN** it names `第一次` and `第二次`, does not contain `DROPBOX_FIX_READ_WAIT` or `常常`, and does not contain `不要再跑 \`download-via-terminal\``; and the download exit-code table has a row whose first cell is `7`

##### Example: pacing and a restart of fileproviderd

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the Terminal section of Step 3
- **THEN** it names `180`, `fileproviderd` and `stopped=fileproviderd_restarted`, and the line that names `stopped=fileproviderd_restarted` also names `#34`

##### Example: scan errors are checked before online_only

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 2
- **THEN** it has a line naming `scan_errors=` that also names `Step 4`

##### Example: the order after a Terminal run

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the table after "跑完之後照下表處理" in the Terminal section of Step 3
- **THEN** it has five rows; row 1 names `stopped=fileproviderd_restarted` and `stopped=read_not_stopped` and says 不交給 Finder; row 2 names exit code 8; row 4 names `local-status`; and the section says the table is closed

##### Example: the lock and the contract

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the Terminal section of Step 3 and Step 0
- **THEN** the Terminal section names `~/.local/state/mac-dropbox/runs`, `沒有任何 ACL`, `只防別的帳號`, `dropbox-run`, a row starting `| 9 |` that names `系統` and does not name `殘留`, a row starting `| 1，有印` that names `run_id=`, and `沒有可信的紀錄`, and Step 0 names `不需要下載`

##### Example: an installed tool that cannot be prepared stops the flow

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the exit-code table of `download-via-terminal` and the fall-back list
- **THEN** three rows of the table start with `| 1，` and exactly one of them names `準備不了`; that row contains `停下`, `不問 \`install-tool\``, `不走 Finder`, `沒開 Terminal` and `只有這六種` and does not contain `第 5 種`; no row of the fall-back list contains `準備不了`; and the section says that `terminal-cancel` is handled the same way

##### Example: an interrupted run is measured with the scan check

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the lines of the Terminal section that start with `- \`interrupted=yes\``
- **THEN** there is exactly one, and it names `local-status`, `scan_errors=` and `Step 2`

##### Example: every exit code of the three Terminal subcommands has a next step

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the three exit-code tables of the Terminal section and the fall-back list
- **THEN** no row of the three tables has an empty third cell; the launcher table has one row starting `| 129、130 或 143 |` and its `| 10 |` row names `DROPBOX_FIX_TOOL`, `沒有指定工具`, `install-tool` and `第 5 種`; the tables of `terminal-result` and `terminal-cancel` are introduced as `封閉列舉` and have rows for 1, 10, 64 and `129、130 或 143` (and 0, twice for `terminal-cancel`); the `| 10 |` row of each names `不是 Finder 的情況` and `install-tool`, that of `terminal-result` also `不要同時在 Finder 下載` and `同一個 run id`; the `| 1 |` row of `terminal-cancel` names `不走 Finder`; fall-back row 5 names `DROPBOX_FIX_TOOL` and `不算在內`; and the `install-tool` entry of the ask-first list names `terminal-cancel\` 結束碼 10`

##### Example: what can be read again after an incomplete removal

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the paragraph of the Terminal section that names `結果的三個檔最後刪`
- **THEN** it contains `可以再讀一次` and `不保證能再讀`

### Requirement: the verification table records the Terminal.app route as measured

The verification table of `plugin/skills/dropbox-use/SKILL.md` SHALL have one row for downloading through Terminal.app that states the measurements of 2026-12-05 (macOS 27.3, Dropbox 282.3.8974): `materialize_policy=on` in a Terminal.app window opened through `osascript` and `off` inside a tmux started from Claude Code; a first try that read files back to back, in which no read finished within the 300-second limit and `fileproviderd` exited on its own at 18:40 (MacHelpdesk/mac-dropbox#34); and a second try from 18:59 to 19:24, one file per window with 180 seconds between files, in which all five remaining files were downloaded and `fileproviderd`'s pid did not change. The row SHALL also state the run of 2026-12-06 with the bash version of `download-via-terminal` (one online-only file of about 150 KB, read in 154 seconds, `exit_code=0`, `fileproviderd`'s pid unchanged), and SHALL say that the version that uses the `dropbox-run` tool has not run on a real Terminal and Dropbox. The table SHALL also have one row that names the installed `dropbox-run` and states that its trust is the trust of the plugin's own scripts (`等同 plugin`), with the decision's date `2026-12-06`. The table SHALL have one row for the changes of verify round 2 of MacHelpdesk/mac-dropbox#36 that says they were checked only in tests with stand-ins (`只在測試裡用替身`), and that names what no test reaches, among it that a tool ended by SIGKILL leaves its `tool.XXXXXX` folder behind; since round 3 the same row covers that round, says that the wrapper becomes the tool (`exec`), and the skill no longer says that any signal is not passed on; the row that names the installed `dropbox-run` SHALL say that the checked copy is made next to the installed file (`安裝檔旁邊`) and that an install folder another account can write to is outside what is guarded (`不在防護範圍`).

#### Scenario: the Terminal row

- **WHEN** the verification table is read
- **THEN** the Terminal.app row gives the dates, the versions, the tries and their results, and says the `dropbox-run` version is unverified

##### Example: Terminal row wording

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the one verification-table row that names both `download-via-terminal` and `282.3.8974`
- **THEN** the row contains `2026-12-05`, `tmux`, `18:59`, `五個`, `#34`, `2026-12-06`, `154`, `dropbox-run` and `未驗證`

##### Example: the trust row

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table row that names the installed `dropbox-run`
- **THEN** the row contains `等同 plugin` and `2026-12-06`

##### Example: the round 2 row

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table row that names `#36` and `第 2、3 輪`
- **THEN** there is exactly one such row, it contains `只在測試裡用替身`, `exec`, `tool.XXXXXX`, `DEBUG trap`, `sandbox`, `長度不限` and `沒有在真的 Terminal 與 Dropbox 上跑過`, and it does not contain `282.3.8974`; the file does not contain `不轉送`; and the row that names the installed `dropbox-run` contains `安裝檔旁邊` and `不在防護範圍`
