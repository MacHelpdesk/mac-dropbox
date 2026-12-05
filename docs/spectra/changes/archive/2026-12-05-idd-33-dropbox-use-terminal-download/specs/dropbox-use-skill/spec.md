## MODIFIED Requirements

### Requirement: the skill's action lists are closed and place each subcommand

`plugin/skills/dropbox-use/SKILL.md` SHALL contain four lists of actions in this order: done directly, asked first, done only by the user, never done. Each list SHALL state that it is closed. `dropbox-fix.sh local-status` and `dropbox-fix.sh terminal-result` SHALL appear only in the done-directly list, and `dropbox-fix.sh download` and `dropbox-fix.sh download-via-terminal` SHALL appear only in the asked-first list. The done-only-by-the-user list SHALL hold the Finder "Make Available Offline" step and the step of opening a file with `open` in the user's own Terminal; Claude SHALL NOT run `open` on a Dropbox file.

#### Scenario: subcommands sit in their lists

- **WHEN** the skill file is read
- **THEN** `local-status` and `terminal-result` are listed under done directly, `download` and `download-via-terminal` under asked first, and none of them appears in another list

##### Example: list membership

| Item | Expected list |
| --- | --- |
| `dropbox-fix.sh local-status` | done directly |
| `dropbox-fix.sh terminal-result` | done directly |
| `dropbox-fix.sh download` | asked first |
| `dropbox-fix.sh download-via-terminal` | asked first |
| Finder "Make Available Offline" | done only by the user |
| opening a file with `open` | done only by the user |
| touching `nucleus.sqlite3` | never done |

##### Example: Claude does not run open

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the `open` row of the done-only-by-the-user list
- **THEN** the row contains the words Claude 不替使用者跑 followed by `open`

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

## REMOVED Requirements

### Requirement: the skill hands the download to the user when the materialization policy is off

**Reason**: MacHelpdesk/mac-dropbox#33: with the policy `off` or `default`, Claude now downloads through Terminal.app and hands the download to the user only in a closed list of fall-back cases.
**Migration**: See "the skill downloads through Terminal.app when the materialization policy is off or default".

## ADDED Requirements

### Requirement: the skill downloads through Terminal.app when the materialization policy is off or default

`plugin/skills/dropbox-use/SKILL.md` SHALL say that a plain read downloads an online-only file only when `local-status` reports a `materialize_policy` other than `off`, and SHALL NOT say without that condition that a plain read downloads the file. When `local-status` reports `materialize_policy=off` or `materialize_policy=default`, the skill SHALL tell Claude not to run `download`, to ask first, then to run `download-via-terminal`, read the result with `terminal-result`, and run `local-status` again. It SHALL hand the download to the user's Finder step in exactly these four cases, stated as a closed list: (a) `download-via-terminal` exits 6; (b) `terminal-result` still reports `started=no` after waiting; (c) the Terminal download reports `exit_code=5`; (d) files are still online-only after a second `download-via-terminal` run (that run ends with `exit_code=2`, or `local-status` then reports `online_only` above 0); a first run that ends with `exit_code=2` SHALL be followed by `local-status` and, when files remain online-only, by one more `download-via-terminal` run with the same consent. The exit-code table for `download` SHALL keep a row for exit code 5. The third task of Step 0 (download and measure again) SHALL be completed only after `local-status` reports `online_only=0`, with the note `經 Terminal.app 下載` or `由使用者下載`.

#### Scenario: policy off in the skill text

- **WHEN** the skill file is read
- **THEN** it routes `materialize_policy=off` and `default` to `download-via-terminal` and `terminal-result`, lists the four fall-back cases as a closed list, and keeps exit code 5 in the download table

##### Example: off routes to Terminal

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 2
- **THEN** the line that handles `materialize_policy=off` also names `materialize_policy=default`, `download-via-terminal` and `terminal-result`; the download exit-code table has a row whose first cell is `5`; and the file does not contain the sentence `一般的讀取本來就會讓那個檔案下載`

##### Example: the four fall-back cases

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the fall-back list
- **THEN** it states that the list is closed, has exactly four rows, and the rows name exit 6, `started=no`, `exit_code=5` and `exit_code=2` respectively, and the section names the Finder offline wording

##### Example: Step 0 completes after the download

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the Step 0 section
- **THEN** it names `materialize_policy` `off` or `default`, `online_only=0`, and the notes `經 Terminal.app 下載` and `由使用者下載`

---
### Requirement: the verification table records the Terminal.app route as measured

The verification table of `plugin/skills/dropbox-use/SKILL.md` SHALL have a row for downloading through Terminal.app that states the measurement of 2026-12-05 (macOS 27.3, Dropbox 282.3.8974): `materialize_policy=on` in a Terminal.app window opened through `osascript`, `off` inside a tmux started from Claude Code, and that in that window no read finished within the 300-second limit, while one small file became local after its read had failed. The row SHALL say that whether this route downloads files completely is unverified.

#### Scenario: the Terminal row

- **WHEN** the verification table is read
- **THEN** the Terminal.app row gives the date, the versions and the result, and says the complete download is unverified

##### Example: Terminal row wording

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the verification-table row that names `download-via-terminal`
- **THEN** the row contains `2026-12-05`, `282.3.8974`, `tmux` and `未驗證`
