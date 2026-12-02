## MODIFIED Requirements

### Requirement: the skill's action lists are closed and place each subcommand

`plugin/skills/dropbox-use/SKILL.md` SHALL contain four lists of actions in this order: done directly, asked first, done only by the user, never done. Each list SHALL state that it is closed. `dropbox-fix.sh local-status` SHALL appear only in the done-directly list and `dropbox-fix.sh download` SHALL appear only in the asked-first list. The done-only-by-the-user list SHALL hold the Finder "Make Available Offline" step and the step of opening a file with `open` in the user's own Terminal; Claude SHALL NOT run `open` on a Dropbox file.

#### Scenario: subcommands sit in their lists

- **WHEN** the skill file is read
- **THEN** `local-status` is listed under done directly, `download` under asked first, and neither appears in another list

##### Example: list membership

| Item | Expected list |
| --- | --- |
| `dropbox-fix.sh local-status` | done directly |
| `dropbox-fix.sh download` | asked first |
| Finder "Make Available Offline" | done only by the user |
| opening a file with `open` | done only by the user |
| touching `nucleus.sqlite3` | never done |

---
### Requirement: the skill hands the download to the user when the materialization policy is off

`plugin/skills/dropbox-use/SKILL.md` SHALL say that a plain read downloads an online-only file only when `local-status` reports a `materialize_policy` other than `off`, and SHALL NOT say without that condition that a plain read downloads the file. When `local-status` reports `materialize_policy=off` or `materialize_policy=default`, the skill SHALL tell Claude not to run `download` and to give the user the done-only-by-the-user step (Finder, make available offline), then run `local-status` again. The exit-code table for `download` SHALL have a row for exit code 5.

#### Scenario: policy off in the skill text

- **WHEN** the skill file is read
- **THEN** it names `materialize_policy=off`, routes that case to the user's Finder step, lists exit code 5, and no longer states unconditionally that a plain read downloads a file

##### Example: off hand-off wording

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test searches it
- **THEN** it finds `materialize_policy=off`, a row in the download exit-code table whose first cell is `5`, and the Finder offline wording in the section that handles `off`, and it does not find the sentence `一般的讀取本來就會讓那個檔案下載`

##### Example: default is handed off like off

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 2
- **THEN** the line that handles `materialize_policy=off` also names `materialize_policy=default`
