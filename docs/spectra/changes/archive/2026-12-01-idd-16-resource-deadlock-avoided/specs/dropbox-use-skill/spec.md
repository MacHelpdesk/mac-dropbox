## ADDED Requirements

### Requirement: the skill hands the download to the user when the materialization policy is off

`plugin/skills/dropbox-use/SKILL.md` SHALL say that a plain read downloads an online-only file only when `local-status` reports a `materialize_policy` other than `off`, and SHALL NOT say without that condition that a plain read downloads the file. When `local-status` reports `materialize_policy=off`, the skill SHALL tell Claude not to run `download` and to give the user the done-only-by-the-user step (Finder, make available offline), then run `local-status` again. The exit-code table for `download` SHALL have a row for exit code 5.

#### Scenario: policy off in the skill text

- **WHEN** the skill file is read
- **THEN** it names `materialize_policy=off`, routes that case to the user's Finder step, lists exit code 5, and no longer states unconditionally that a plain read downloads a file

##### Example: off hand-off wording

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test searches it
- **THEN** it finds `materialize_policy=off`, a row in the download exit-code table whose first cell is `5`, and the Finder offline wording in the section that handles `off`, and it does not find the sentence `一般的讀取本來就會讓那個檔案下載`
