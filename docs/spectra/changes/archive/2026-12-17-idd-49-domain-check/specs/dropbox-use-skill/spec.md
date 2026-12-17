## ADDED Requirements

### Requirement: the skill checks the File Provider domain before it asks to download

Step 2 of `plugin/skills/dropbox-use/SKILL.md` SHALL have a section headed `先看 Dropbox 的 domain` that tells Claude, when `local-status` reports `online_only` greater than 0 without `scan_errors=`, to run `dropbox-fix.sh probe` before asking to download and to act on `domain_state` by a table that states it is closed and has exactly four rows: `alive` goes on; `startup_failed` or `no_process` stops without asking to download, without opening Terminal and without sending the user to Finder, and names the `dropbox-fix` skill and the return to Step 1; `absent` stops as out of scope; `unknown`, or no `domain_state=` line, says so and goes on. The row of the Terminal result table for `exit_code` 0 or 2 SHALL send a result with `stopped=fast_failures` to `probe` first and SHALL NOT run a second Terminal download or hand over to Finder when the domain is not serving. The section on handing over to Finder SHALL say that none of its cases applies then. The verification table SHALL have exactly one row for this, stating the measurement of 2026-12-17 (macOS 27.4, Dropbox 284.3.5251: `domain_state=startup_failed`, `sqlite_locked`), that the stop itself was checked only in tests, and that `no_process` is unverified.

#### Scenario: the domain is not serving

- **WHEN** the skill file is read
- **THEN** Step 2 sends an online-only result to `probe`, and a `domain_state` of `startup_failed` or `no_process` stops before any download is asked for

##### Example: domain table rows

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section `先看 Dropbox 的 domain` of Step 2
- **THEN** it names `dropbox-fix.sh probe` and `封閉列舉`, its table has exactly four rows, one of them starts `| \`alive\` |`, the row starting `| \`startup_failed\` 或 \`no_process\` |` names `停下`, `不問下載`, `不開 Terminal`, `Finder`, `dropbox-fix` and `Step 1`, the `absent` row names `停下`, and the `unknown` row names `dump_result`, `往下` and `沒有印`

##### Example: fast failures look at the domain first

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the row of the Terminal result table that starts `| 4 | \`exit_code\` 是 0 或 2` and the section on handing over to Finder
- **THEN** the row names `stopped=fast_failures`, `probe`, `不跑第二次` and `Finder`, and the section names `domain_state` and `都不適用`

##### Example: the domain row of the verification table

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table rows that contain `domain_state=startup_failed`
- **THEN** there is exactly one, and it names `2026-12-17`, `27.4`, `sqlite_locked`, `只在測試裡驗過` and `未驗證`

## MODIFIED Requirements

### Requirement: the skill's action lists are closed and place each subcommand

`plugin/skills/dropbox-use/SKILL.md` SHALL contain four lists of actions in this order: done directly, asked first, done only by the user, never done. Each list SHALL state that it is closed. `dropbox-fix.sh local-status`, `dropbox-fix.sh terminal-result`, `dropbox-fix.sh terminal-cancel` and `dropbox-fix.sh probe` SHALL appear only in the done-directly list, which SHALL have exactly four rows, and `dropbox-fix.sh download`, `dropbox-fix.sh download-via-terminal` and `dropbox-fix.sh install-tool` SHALL appear only in the asked-first list. The done-only-by-the-user list SHALL hold exactly the Finder "Make Available Offline" step and the step of opening a file with `open` in the user's own Terminal; Claude SHALL NOT run `open` on a Dropbox file. The skill SHALL NOT tell anyone to remove a Terminal download lock: the lock is released by the system.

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

### Requirement: the skill explains a download stopped by refused reads

Step 3 of `plugin/skills/dropbox-use/SKILL.md` SHALL tell Claude, when `download` prints `stopped=fast_failures`, that the reads were refused rather than timed out, to run `probe` first and stop as the domain table of Step 2 says when `domain_state` is `startup_failed`, `no_process` or `absent`, then to run `local-status` and handle `materialize_policy`, and otherwise to ask the user to check Dropbox itself (menu bar icon, paused, signed out, restarting Dropbox) before running `download` again.

#### Scenario: stopped by fast failures

- **WHEN** the skill file is read
- **THEN** Step 3 names `stopped=fast_failures` and routes it to checking the policy and Dropbox itself

##### Example: fast-failure guidance

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 3
- **THEN** it finds `stopped=fast_failures`, `materialize_policy`, `選單列`, `probe` and `domain_state` in that section
