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

##### Example: Claude does not run open

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the `open` row of the done-only-by-the-user list
- **THEN** the row contains the words Claude 不替使用者跑 followed by `open`
