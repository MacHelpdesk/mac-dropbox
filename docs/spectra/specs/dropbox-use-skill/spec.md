# dropbox-use-skill Specification

## Purpose

The `dropbox-use` skill guides Claude when it works with files in a Dropbox folder on macOS: check whether they are local, ask before downloading, and say what is and is not verified about copying. Its action boundaries are closed lists, in the same form as the `dropbox-fix` skill.

## Requirements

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

---
### Requirement: asking before download states size, space and eviction

The asked-first entry for `download` SHALL tell Claude to state, before asking, the `online_only` and `online_only_bytes` values and the `free_bytes` value from `local-status`, and that downloaded files can later be made online-only again by the system. The asked-first entry for `download-via-terminal` SHALL tell Claude to state the same three values and the same eviction note, and also that a Terminal window opens on the user's desktop, showing only the command that starts the run while file names go to a temporary file.

#### Scenario: what is said before a download

- **WHEN** the skill's asked-first entries for `download` and `download-via-terminal` are read
- **THEN** each names `online_only`, `online_only_bytes` and `free_bytes` and mentions that downloaded files can be evicted again, and the `download-via-terminal` entry also mentions the Terminal window and where file names go

##### Example: required mentions in the download entry

- **GIVEN** the asked-first entry for `download` in `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads that entry
- **THEN** it finds the strings `online_only`, `online_only_bytes`, `free_bytes` and the skill's wording for eviction

##### Example: required mentions in the download-via-terminal entry

- **GIVEN** the asked-first entry for `download-via-terminal` in `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads that entry
- **THEN** it finds the strings `online_only`, `online_only_bytes`, `free_bytes`, the skill's wording for eviction, `Terminal` and `檔名`

---
### Requirement: the never list covers settings, database, eviction and scope

The never-done list SHALL contain exactly these four items: making files online-only, changing Dropbox settings, touching Dropbox's `nucleus.sqlite3`, and acting on paths outside a Dropbox folder under the user's CloudStorage directory.

#### Scenario: never list content

- **WHEN** the skill's never-done list is read
- **THEN** it has the four items and no other

##### Example: four never items

- **GIVEN** the never-done list in `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test counts its entries and searches them
- **THEN** there are four entries and they mention online-only eviction, Dropbox settings, `nucleus.sqlite3`, and paths outside the Dropbox folder

---
### Requirement: copying guidance states its verification status

Every copying method the skill describes SHALL be followed by one of `verified`, `reported` or `unverified`, with the macOS and Dropbox versions for `verified`. A method that has not been tried in a Dropbox folder SHALL be labelled `unverified`; the effect of copying Dropbox's extended attributes was tried in the maintainer's test folder on 2026-11-14 and is labelled from that run.

#### Scenario: no unlabelled copying advice

- **WHEN** the skill's copying section is read
- **THEN** each method carries an evidence label

##### Example: copying section labels

- **GIVEN** the copying section of `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads each method line
- **THEN** every method line contains `verified`, `reported` or `unverified`, a method line mentions `com.dropbox.internal`, and every line labelled `verified` names a macOS version and a Dropbox version

---
### Requirement: the skill and README state only measured results about the cause and the workarounds

The `description` of `plugin/skills/dropbox-use/SKILL.md` SHALL name the error `Resource deadlock avoided` as a reason to use the skill. `plugin/skills/dropbox-use/SKILL.md` and `README.md` SHALL NOT attribute the dataless materialization policy to Claude Code (no `Claude Code` followed within 20 characters of the same sentence by `繼承`, `關掉`, `關閉` or `沿用`), SHALL record the `open` (LaunchServices) workaround as tried with its measured result rather than as untried, and SHALL NOT say without a condition that reading an online-only file downloads it.

#### Scenario: cause and workaround wording

- **WHEN** the skill file and the README are read
- **THEN** neither says the policy was inherited from or turned off by Claude Code, the verification row about `open` says it was tried, and the unconditional sentences about reads downloading are gone

##### Example: measured wording only

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md` and `README.md`
- **WHEN** a test searches them
- **THEN** neither contains `從 Claude Code 繼承` or `關掉了僅線上檔的自動下載`, the verification-table row of the skill that names `open` contains `試過一次` and not `未試`, the skill does not contain `讀它會觸發下載`, and the README does not contain `讀它才會下載`

##### Example: the description names the error and attribution is checked by pattern

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md` and `README.md`
- **WHEN** a test reads them
- **THEN** the skill's `description` line contains `Resource deadlock avoided`, and neither file has a match for `Claude Code[^。]{0,20}(繼承|關掉|關閉|沿用)`

---
### Requirement: the skill explains a download stopped by refused reads

Step 3 of `plugin/skills/dropbox-use/SKILL.md` SHALL tell Claude, when `download` prints `stopped=fast_failures`, that the reads were refused rather than timed out, in the paragraph that starts with `輸出有`, to run `probe` first and stop as the domain table of Step 2 says when `domain_state` is `startup_failed`, then to run `local-status` and handle `materialize_policy`, and otherwise to ask the user to check Dropbox itself (menu bar icon, paused, signed out, restarting Dropbox) before running `download` again.

#### Scenario: stopped by fast failures

- **WHEN** the skill file is read
- **THEN** Step 3 names `stopped=fast_failures` and routes it to checking the policy and Dropbox itself

##### Example: fast-failure guidance

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 3
- **THEN** it finds `stopped=fast_failures`, `materialize_policy` and `選單列` in that section, and the paragraph that starts `輸出有 \`stopped=fast_failures\`` names `probe`, `startup_failed` and `materialize_policy`

---
### Requirement: the skill downloads through Terminal.app when the materialization policy is off or default

`plugin/skills/dropbox-use/SKILL.md` SHALL say that a plain read downloads an online-only file only when `local-status` reports a `materialize_policy` other than `off`, and SHALL NOT say without that condition that a plain read downloads the file. Every time Step 1, Step 3 or the Finder step measures with `local-status`, the skill SHALL tell Claude to check `scan_errors=` first and, when it is present, not to take `online_only=0` as nothing to download and not to go on to Step 4. When `local-status` reports `materialize_policy=off` or `materialize_policy=default`, the skill SHALL tell Claude not to run `download`, to ask first, then to run `download-via-terminal`, read the result with `terminal-result` by its run id, and run `local-status` again. It SHALL say that `download-via-terminal` downloads one file at a time with a 180-second pause and stops the whole batch when `fileproviderd` restarts (`stopped=fileproviderd_restarted`), and SHALL tell Claude, in that case, to stop without a second run and without the Finder step and to tell the user. After a Terminal run finishes the skill SHALL give one ordered, closed table, applied top-down with the first matching row deciding: (1) `stopped=fileproviderd_restarted`, `stopped=read_not_stopped` or `stopped=unknown` stops the flow with no second run and no Finder step; (2) `exit_code` 1, 4, 7, 8 or 9 stops the flow; (3) `exit_code=5` is Finder case (c); (4) `exit_code` 0 or 2 leads to `local-status`, where `scan_errors=` stops the flow, `online_only=0` goes to Step 4, and remaining online-only files lead to a second `download-via-terminal` with the same consent after the first run and to Finder case (d) after the second; (5) any other exit code stops the flow. `stopped=` is read only from the line `terminal-result` prints before the output. `download-via-terminal` printing `online_only=0` SHALL NOT count as a run; when `local-status` then finds online-only files Claude SHALL go back to Step 2 and ask again. A direct `download` that exits 0 SHALL be followed by a complete `local-status` before Step 4, and one that exits 5 SHALL lead to asking for the Terminal route with its own disclosures before running it. The skill SHALL hand the download to the user's Finder step in exactly these five cases, stated as a closed list: (a) `download-via-terminal` exits 6 without printing `run_id=`; (b) `terminal-result` still reports `started=no` after waiting and `terminal-cancel` then reports `cancelled=yes`; (c) the Terminal download reports `exit_code=5`; (d) after the second `download-via-terminal` run, handled by row 4 of the table, a `local-status` without `scan_errors=` still reports online-only files; (e) `download-via-terminal` exits 10 (no verified `dropbox-run` tool) and stderr names only the Finder route (this plugin version pins no tool, or `DROPBOX_FIX_TOOL` is set to a value that cannot be used), the user declines `install-tool`, or `install-tool` does not exit 0; an exit code 10 of `terminal-result` or `terminal-cancel` is not this case; when `install-tool` exits 0, `download-via-terminal` is run again with the same consent. The exit-code table of `download-via-terminal` SHALL have a row of its own for exit code 1 without `run_id=` whose stderr says that `dropbox-run` is installed but could not be prepared: Claude SHALL stop and give the user that stderr, SHALL NOT ask about `install-tool` and SHALL NOT take the Finder route; the skill SHALL say the same for `terminal-result` and `terminal-cancel`. Every exit code of the three Terminal subcommands SHALL have a next step: the table of `download-via-terminal` SHALL have a row for an interrupted launch (129, 130 or 143: read the run when `run_id=` was printed, otherwise tell the user and neither run again nor go to Finder) and its row for exit code 10 SHALL tell the two forms of stderr apart, the Finder route alone (no pinned tool, or an unusable `DROPBOX_FIX_TOOL`) and `install-tool`; `terminal-result` and `terminal-cancel` SHALL each have a closed table with rows for 0, 1, 10, 64 and 129, 130 or 143, in which exit code 10 (the tool is gone after the run id was issued) is not a Finder case: the run may still start or be reading, so Claude tells the user not to download the same files in Finder meanwhile; the row SHALL tell the two endings of stderr apart, `Run install-tool, then ask again` (ask about `install-tool` as the action lists say, then read or cancel again) and `Report this message` (stop and give the user the message and the run id), and exit code 1 of `terminal-cancel` does not go to Finder either. The skill SHALL say what can be read again after a removal that was not completed: the result, when the removal failed before the three result files, and not necessarily when it failed at one of them. The skill SHALL also give a next step for each of these: for `local-status`, exit code 64 and any other exit code (measure again before going on); for the direct `download`, exit code 1 with `the pause was cut short` on stderr and exit code 129, 130 or 143 (do not run it again; measure with `local-status`, checking `scan_errors=` first, and let the user decide), exit code 64, and a default row for any other exit code; for `download-via-terminal`, a default row for any other exit code (such as 137 when the scan was killed: stop, report, read the run when `run_id=` was printed and measure again otherwise; not a Finder case), and in the row of an interrupted launch that the run folder may be left when it could not be removed; for `terminal-result` and `terminal-cancel`, a row for exit code 1 whose stderr ends with `ask again` (the run lock was held for 10 seconds: ask again later) and a row for the run that has a runner's claim, no process id and no result (`terminal-result`: do not wait, run `terminal-cancel`, then measure again; `terminal-cancel`: it prints no `cancelled=` line and says whether what was left was removed), and for an interrupted `terminal-cancel` that nothing was changed. The line that tells Claude to keep waiting on `started=yes` and `finished=no` SHALL apply only without `interrupted=yes`. The tables of `terminal-result` and `terminal-cancel` SHALL each end with a default row for an exit code that is not listed (such as 137): the outcome is unknown, Claude assumes neither that nothing was changed nor that Finder is safe, and reads the run once more with `terminal-result` before deciding. The table of `terminal-cancel` SHALL tell an interruption whose stderr holds `interrupted; nothing was changed` (nothing was changed) from one without that sentence (unknown, as the default row); the row of `terminal-result` for an interruption SHALL say that nothing was printed and the run is untouched, and that an interruption after the result was printed is exit 0. The row of `terminal-result` for a run with a runner's claim only SHALL give both outcomes of the `terminal-cancel` it asks for (`was removed`: measure again; `could not be removed`: stop and report), as the table of `terminal-cancel` does. The rows for exit code 10 of both SHALL say that a declined or failed `install-tool` means stopping, not Finder. Where the skill gives the SECONDS of `terminal-result`, it SHALL say that waiting for the run lock (up to 10 seconds each time) is not counted in SECONDS, and how often a call takes the lock (at most three times without SECONDS; once for every look with it), without advising a fixed number of spare seconds. The recovery steps SHALL end: the default row of `terminal-result` reads the run once more and, when the second call ends with an exit code that is not listed either, stops and reports both exit codes and both stderr without going to Finder; the default row of `terminal-cancel` treats `cancelled=yes` from that reading as cancelled, measures again with `local-status` and goes back to Step 2. The two rows for a run with a runner's claim only SHALL name both causes (a removal that was not completed; a runner that could not record its process id nor take its claim back) and give the same next step in the same words: `was removed` means measuring again and going back to Step 2, asking again when online-only files remain; `could not be removed` means stopping and reporting. The table of the direct `download` SHALL have a row for exit code 1 with `could not write the result` on stderr (measure with `local-status` and decide by what it finds) and SHALL say, for exit code 0, that online-only files found afterwards lead back to Step 2. The launcher's row for exit code 1 without `run_id=` SHALL cover a home folder path with a backslash and say that this is not a Finder case. The ask-first entry of `install-tool` SHALL name the 300-second limit of the download and the refusal of a home folder path with a line break, and the skill SHALL say that `exit_code=8` also covers a runner whose process id could not be recorded. Where the skill handles `interrupted=yes`, it SHALL tell Claude to run `local-status` and to check `scan_errors=` first, by reference to the rule of Step 2, before giving the result to the user. When a run has started but not finished within the waiting budget the skill states, Claude SHALL stop waiting, tell the user the run id, not start the Finder step on its own and not suggest downloading the same files in Finder meanwhile; the skill SHALL say that the budget is a limit on waiting in the conversation, not on the download, and that `terminal-result` can be called again with the same run id. The Terminal section SHALL NOT tell Claude to change `DROPBOX_FIX_READ_WAIT`. The exit-code table for `download` SHALL keep a row for exit code 5 and have a row for exit code 7. The third task of Step 0 (download and measure again) SHALL be completed only after a complete `local-status` reports `online_only=0`, with the note `經 Terminal.app 下載` when a Terminal run finished, `不需要下載` when `download-via-terminal` started nothing, or `由使用者下載`; going back to Step 2 to ask again SHALL NOT reset the count of Terminal runs. The Terminal section SHALL state the contract (the runs folder, mode 700, no ACL at all, other accounts only), that the work is done by the `dropbox-run` tool and that without it the Finder route is used, that exit code 9 means another Terminal download or a read it started is still running and that the system releases the lock when they end, that a launcher exit code 1 after `run_id=` was printed means the run may have started, and that with no trustworthy record the first read waits the full 180 seconds.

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
- **THEN** three rows of the launcher's table start with `| 1，` and exactly one of them names `準備不了`; that row contains `停下`, `不問 \`install-tool\``, `不走 Finder`, `沒開 Terminal` and `只有這六種` and does not contain `第 5 種`; no row of the fall-back list contains `準備不了`; and the section says that `terminal-cancel` is handled the same way

##### Example: an interrupted run is measured with the scan check

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the lines of the Terminal section that start with `- \`interrupted=yes\``
- **THEN** there is exactly one, and it names `local-status`, `scan_errors=` and `Step 2`

##### Example: every exit code of the three Terminal subcommands has a next step

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the three exit-code tables of the Terminal section and the fall-back list
- **THEN** no row of the three tables has an empty third cell; the launcher table has one row starting `| 129、130 或 143 |` and its `| 10 |` row names `DROPBOX_FIX_TOOL`, `沒有指定工具`, `install-tool` and `第 5 種`; the tables of `terminal-result` and `terminal-cancel` are introduced as `封閉列舉` and have exactly one row starting `| 1 |` and rows for 10 and 64 (and 0, twice for `terminal-cancel`), one row for `129、130 或 143` in the table of `terminal-result` and two rows starting `| 129、130 或 143，` in that of `terminal-cancel`, which has no row starting `| 129、130 或 143 |`; the `| 10 |` row of each names `不是 Finder 的情況`, `install-tool`, `Run install-tool, then ask again` and `Report this message`, that of `terminal-result` also `不要同時在 Finder 下載`, `同一個 run id` and `結尾只有兩種`; the file does not contain `可能印一次`; the `| 1 |` row of `terminal-cancel` names `不走 Finder`; fall-back row 5 names `DROPBOX_FIX_TOOL` and `不算在內`; and the `install-tool` entry of the ask-first list names `terminal-cancel\` 結束碼 10`

##### Example: what can be read again after an incomplete removal

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the paragraph of the Terminal section that names `結果的三個檔最後刪`
- **THEN** it contains `可以再讀一次` and `不保證能再讀`

##### Example: outcomes of round 4 have a next step

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 1, the exit-code tables of `download`, `download-via-terminal`, `terminal-result` and `terminal-cancel`, the waiting rules and the ask-first list
- **THEN** no row of the `download` table has an empty third cell; it has a row starting `| 1，stderr 有 \`the pause was cut short\`` that names `HUP`, `local-status`, `scan_errors=` and `不自己重跑`, one row starting `| 129、130 或 143 |`, one starting `| 64 |` and one starting `| 其他 |`; Step 1 names `結束碼 64`; the launcher's `| 其他 |` row names `137`, `停下`, `local-status` and `不是 Finder 的情況`, and its row for an interrupted launch names `the run folder could not be removed`; the line that starts with `- \`started=yes\`、\`finished=no\`` names `沒有 \`interrupted=yes\``; the tables of `terminal-result` and `terminal-cancel` each have one row starting `| 1，stderr 結尾是 \`ask again\` |`; the row of `terminal-result` starting `| 1，stderr 有 \`nothing is running it\` |` names `不繼續等`, `terminal-cancel RUN_ID`, `local-status`, `scan_errors=`, `was removed` and `could not be removed`; the row of `terminal-cancel` starting `| 1，stderr 有 \`nothing was running it\`` names `was removed`, `could not be removed`, `local-status` and `不印 \`cancelled=\``; its row starting `| 129、130 或 143，stderr 有 \`interrupted; nothing was changed\`` exists; the `install-tool` entry names `300 秒` and `換行`; and the Terminal section contains `程序編號記不下來`

##### Example: outcomes of round 5 have a next step

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the tables of `terminal-result` and `terminal-cancel` and the line that introduces `terminal-result`
- **THEN** each table has exactly one row starting `| 其他 |` that names `結果不明`, `137`, `不走 Finder` and `terminal-result`; the table of `terminal-cancel` has a row starting `| 129、130 或 143，stderr 沒有那一句` that names `不明`; in the `| 10 |` row of each, the text after `Run install-tool, then ask again` names `不走 Finder`; the row of `terminal-result` starting `| 129、130 或 143 |` names `結束碼是 0`; and the line starting `讀結果，` names `SECONDS`, `10 秒` and `不算在 SECONDS 裡`

##### Example: outcomes of round 6 have a next step

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the tables of `download`, `download-via-terminal`, `terminal-result` and `terminal-cancel`, the line that introduces `terminal-result`, and the verification-table row that names `#36` and `第 2 到 8 輪`
- **THEN** the `| 0 |` row of `download` names `回 Step 2`; `download` has one row starting `| 1，stderr 有 \`could not write the result\`` that names `local-status`, `scan_errors=`, `Step 4` and `回 Step 2`; the launcher's row starting `| 1，沒有印 \`run_id=\` | 路徑錯誤` names `反斜線` and `停下回報`; the line starting `讀結果，` names `最多取四次鎖`, `40 秒`, `每次查看各取一次鎖` and `; ask again`, and the file does not contain `十幾秒`; the next step of the leftover row of `terminal-result` after `見下表）。` is the third cell of the leftover row of `terminal-cancel`, and it names `was removed`, `could not be removed`, `回 Step 2` and `重新徵求同意`; both leftover rows name `移除沒做完` and `記不下自己的程序編號`; the `| 其他 |` row of `terminal-result` names `只再讀這一次`, `兩次的結束碼` and `不走 Finder`; that of `terminal-cancel` names `視為已取消`, `local-status` and `回 Step 2`; and the verification row names `準備複本失敗`, `不在此限`, `捷徑`, `結尾有斜線`, `xpg_echo`, `\`pace\` 子命令不擋訊號`, `反斜線` and `分不出`

##### Example: outcomes of round 7 have a next step

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the tables of `download` and `terminal-result`
- **THEN** `download` has one row starting `| 1，stderr 有 \`a read could not be stopped\`` that names `fileproviderd changed`, `停下` and `也不回 Step 2`, above the row for a summary that could not be written; `terminal-result` has one row starting `| 1，stderr 有 \`could not write the result of run\`` that names `不完整` and `再讀一次`; and its row starting `| 129、130 或 143 |` names `不照已經印出來的部分做事`

---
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

---
### Requirement: the skill checks the File Provider domain before it asks to download

Step 2 of `plugin/skills/dropbox-use/SKILL.md` SHALL have a section headed `先看 Dropbox 的 domain` that tells Claude to run `dropbox-fix.sh probe` at three moments, in a numbered list that states it is closed, and at no other time: (1) before every run of `download` or `download-via-terminal`: before Claude asks when the run needs a new consent (for example the first run or a run after a repair), and before the run when it goes on under a consent already given (for example the second run under one consent or a run again after `install-tool`); (2) before every hand-over of files to the user in Finder; (3) after a `download` that Claude ran itself prints `stopped=fast_failures`, before the next action; a result read with `terminal-result` is not this moment and is handled by the Terminal result table. The pointer in Step 2 SHALL say that the measurement comes before Claude asks to download. No other part of the skill SHALL define a moment of its own: Step 2, the fast-failure paragraph, the Terminal result row and the Finder section refer to this section. The section SHALL say that a printed `domain_state=` line decides whatever the exit code is, and SHALL act on it by a table that states it is closed and has exactly three rows: `alive` goes on with the step in hand; `startup_failed` stops without asking to download, without opening Terminal and without sending the user to Finder, tells the user the measured state (`domain_state` and, when printed, `domain_startup_error`) without stating a cause as fact, names the `dropbox-fix` skill and the return to Step 1, and says that the Terminal runs made before still count, so that after two runs no third run is made, and that a stop made before a hand-over goes on with the same Finder case after the repair; every other value (`no_process`, `absent`, `unknown`, or no `domain_state=` line) does not stop, is told to the user, goes on with the step in hand, and is marked unverified; the row SHALL NOT call `absent` a contradiction. Its opening paragraph SHALL say that the failed reads were reported and not measured here, and that another way of reading and Finder are expected to fail and unverified; it SHALL NOT say that another way of reading fails the same or that the read failure was measured. The row of the Terminal result table for `exit_code` 0 or 2 SHALL send a result that leaves online-only files to `probe` before the second run, whether or not the result has a `stopped=` line, SHALL NOT run a second Terminal download when the value is `startup_failed`, SHALL leave the measurement before a hand-over to the Finder section, and SHALL NOT call the stop reasons diagnosis only. The section on handing over to Finder SHALL tell Claude to run `probe` before handing over, SHALL say that none of its cases applies when the value is `startup_failed` and that Finder not downloading then is unverified, and SHALL say that the hand-over goes on for the other values. The row of the `download` exit-code table for exit code 2 SHALL NOT name `probe`, and the fast-failure paragraph SHALL NOT exempt a later run from it. The verification table SHALL have exactly one row for this, stating the measurement of 2026-12-17 (macOS 27.4, Dropbox 284.3.5251: `domain_state=startup_failed`, `sqlite_locked`, and `alive` after `fileproviderd` was restarted), that the stop itself has not been run and only the skill's text is tested, and that Finder under `startup_failed` and downloads under the other values are unverified.

#### Scenario: the domain failed to start

- **WHEN** the skill file is read
- **THEN** Claude runs `probe` before it asks to download, and only a `domain_state` of `startup_failed` stops before any download is asked for

##### Example: domain table rows

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section `先看 Dropbox 的 domain` of Step 2
- **THEN** it names `dropbox-fix.sh probe`, `封閉列舉`, `只有這三列`, `不看結束碼`, `只有這三個` and `其他時候不必量`; it has exactly three numbered moments, the first naming `download` and `download-via-terminal`, `在問之前量`, `在跑之前量` and `例如`, the second Finder and the third `stopped=fast_failures` and `不含 Terminal`; the Step 2 pointer names `要問下載`; its table has exactly three rows, the row starting `| \`alive\` |` and the row starting `| 其他：` name `繼續原本要做的那一步`, the row starting `| \`startup_failed\` |` names `停下`, `不問下載`, `不開 Terminal`, `Finder`, `dropbox-fix`, `Step 1`, `domain_startup_error`, `次數照算`, `不跑第三次` and `照原本那一種情況` and does not contain `不是這些檔案或下載方式的問題`, the paragraph before the numbered moments names `回報`, `這裡沒有量`, `預期` and `未驗證`, the section contains neither `換一種讀法也一樣` nor `實測過會讓讀取失敗`, and the row starting `| 其他：` names `no_process`, `absent`, `unknown`, `沒有印`, `不停下`, `dump_result` and `未驗證` and does not contain `互相矛盾`

##### Example: a result with files still online-only looks at the domain first

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the row of the Terminal result table that starts `| 4 | \`exit_code\` 是 0 或 2` and the section on handing over to Finder
- **THEN** the row names `probe`, `startup_failed`, `不跑第二次`, `Finder` and `不論結果有沒有` and does not contain `只當作`, and the section names `startup_failed`, `都不適用`, `未驗證`, `跑 \`probe\`` and `繼續交接`; the row of the `download` table that starts `| 2 | 還有檔案是僅線上` does not contain `probe`, the paragraph that starts `輸出有 \`stopped=fast_failures\`` does not contain `不必再跑`, the `download` table has exactly one such row and it names `online_only_file=`, and outside the section Step 2 and Step 3 name `〈先看 Dropbox 的 domain〉` exactly four times: once each in the Step 2 pointer, the fast-failure paragraph, the Terminal result row and the Finder section

##### Example: the domain row of the verification table

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table rows that contain `domain_state=startup_failed`
- **THEN** there is exactly one, and it names `2026-12-17`, `27.4`, `sqlite_locked`, `alive`, `沒有實際跑過`, `Finder` and `未驗證`

---
### Requirement: the skill explains a run that ends with files still online-only and no stop reason

Step 3 of `plugin/skills/dropbox-use/SKILL.md` SHALL have a paragraph that starts with `輸出沒有 \`stopped=\`` and covers a `download` that exits 2 with files still online-only and no `stopped=` line (for example a single large file whose read was stopped). That paragraph SHALL tell Claude to tell the user `still_online_only_allocated_bytes` (how much of those files already takes space on this Mac, which is not measured to equal the bytes downloaded), SHALL say that running `download` again with a larger `DROPBOX_FIX_READ_WAIT` or `DROPBOX_FIX_READ_MAX` needs the user's consent asked anew (the consent given for the first run does not cover it), and SHALL NOT name the Terminal-route subcommands `download-via-terminal`, `terminal-result` or `terminal-cancel`. The paragraph that starts with `輸出有 \`stopped=timeouts\`` SHALL say the same about raising either limit: ask first. The verification table of the skill (`## 驗證到哪裡`) SHALL have a row that names `st_blocks` and says `未驗證`, for whether a file's allocated blocks grow while it is read and whether they equal the bytes downloaded, and a row that names `online_only_allocated_bytes` and records that it was measured once on a real online-only file (`已實測一次`).

#### Scenario: a large file stopped without a stop reason

- **WHEN** `download` exits 2 with files still online-only and no `stopped=` line
- **THEN** the skill tells Claude to report the allocated bytes and to ask before running again with a larger limit

##### Example: the paragraph for a run without a stop reason

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 3
- **THEN** the paragraph that starts with `輸出沒有 \`stopped=\`` contains `still_online_only_allocated_bytes`, `DROPBOX_FIX_READ_MAX` and `先問`, and contains none of `download-via-terminal`, `terminal-result` and `terminal-cancel`

##### Example: the verification table marks read progress as not verified

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section `## 驗證到哪裡`
- **THEN** a row of its table contains both `st_blocks` and `未驗證`

##### Example: the timeouts paragraph asks before a larger limit

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 3
- **THEN** the paragraph that starts with `輸出有 \`stopped=timeouts\`` contains `DROPBOX_FIX_READ_MAX` and `先問`

##### Example: the verification table records the measured allocated bytes

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section `## 驗證到哪裡`
- **THEN** exactly one row of its table contains `online_only_allocated_bytes`, and that row contains `已實測一次`

<!-- @trace
source: idd-56-fix0
updated: 2026-12-18
code:
  - CHANGELOG.md
  - README.md
  - plugin/scripts/dropbox-fix.sh
  - plugin/skills/dropbox-use/SKILL.md
tests:
  - tests/test_local.sh
  - tests/test_skill_use.sh
-->

---
### Requirement: the skill's Terminal waiting rule states how long a growing read can last

In the Terminal section of `plugin/skills/dropbox-use/SKILL.md`, the rule for a run that has started and not finished (the line that starts with `` - `started=yes`、`finished=no` ``) SHALL keep the waiting budget of 300 plus 180 seconds per online-only file plus five minutes, and SHALL say that 300 is the limit for a read that makes no progress, that a read that keeps making progress can last up to 3600 seconds so the waiting can end before the download, that the Terminal route usually runs with these default limits because the environment Claude sets does not reach the new Terminal window and Claude cannot change them for it, and that limits the user has exported (`export`) in their own shell startup files apply there instead, which was read from the code (the runner passes the environment of the shell Terminal opens) and not measured on a real Terminal. The line SHALL NOT name `DROPBOX_FIX_READ_WAIT` or `DROPBOX_FIX_READ_MAX`, and SHALL NOT say that the route always runs with the default limits.

#### Scenario: a Terminal run outlasts the waiting

- **WHEN** Claude waits for a Terminal run that has started and not finished
- **THEN** the skill tells it that a growing read can outlast the waiting, that Claude cannot change the limits for that route, and that the user's own shell settings can

##### Example: the Terminal waiting rule names the longest read

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the line that starts with `` - `started=yes`、`finished=no` ``
- **THEN** it contains `300 + 180`, `3600`, `可能會比下載先結束`, `通常`, `改不了`, `shell 設定檔`, `匯出` and `沒有在真的 Terminal 量過`, and contains none of `一律`, `DROPBOX_FIX_READ_WAIT` and `DROPBOX_FIX_READ_MAX`

<!-- @trace
source: idd-64-fix1
updated: 2026-12-18
code:
  - CHANGELOG.md
  - CLAUDE.md
  - README.md
  - plugin/skills/dropbox-use/SKILL.md
tests:
  - tests/test_local.sh
  - tests/test_skill_use.sh
-->

---
### Requirement: the skill passes on that a check for a restart did not run

Where `plugin/skills/dropbox-use/SKILL.md` describes how a download compares the pid of `fileproviderd`, for the direct `download` and for the Terminal run, it SHALL say that a lookup that fails skips that check (or, at the start, every check of the run) while the download goes on, and name the start of the line that stderr then holds, `fileproviderd could not be looked up (pgrep failed`, after leading spaces are taken off, so that a file name with the same words in a progress line does not count. It SHALL tell Claude to tell the user, for a line that ends in `will not be noticed`, that a restart was not checked for during the whole download, and for one that ends in `was not checked this time`, that one check was skipped and that the next lookup that works is still compared with the pid of the start.

#### Scenario: a download whose check was skipped

- **WHEN** a line of a download's messages starts with `fileproviderd could not be looked up (pgrep failed`
- **THEN** Claude tells the user, also when the exit code is 0

##### Example: a check that did not run is passed on

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section on the direct download and the Terminal section of Step 3
- **THEN** in each, the line that names `fileproviderd could not be looked up` also says `告訴使用者` and `去掉開頭的空格之後` and names `will not be noticed` and `was not checked this time`
