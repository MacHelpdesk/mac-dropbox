## MODIFIED Requirements

### Requirement: the skill hands the download to the user when the materialization policy is off

`plugin/skills/dropbox-use/SKILL.md` SHALL say that a plain read downloads an online-only file only when `local-status` reports a `materialize_policy` other than `off`, and SHALL NOT say without that condition that a plain read downloads the file. When `local-status` reports `materialize_policy=off` or `materialize_policy=default`, the skill SHALL tell Claude not to run `download` and to give the user the done-only-by-the-user step (Finder, make available offline), then run `local-status` again. In that case the third task of Step 0 (download and measure again) SHALL be completed only after `local-status` reports `online_only=0`, with a note that the user downloaded the files. The exit-code table for `download` SHALL have a row for exit code 5.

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

##### Example: Step 0 completes after the user downloads

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the Step 0 section
- **THEN** it names `materialize_policy` `off` or `default`, `online_only=0`, and the note `由使用者下載`
