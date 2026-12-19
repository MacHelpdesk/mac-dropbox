## MODIFIED Requirements

### Requirement: the skill's Terminal waiting rule states how long a growing read can last

In the Terminal section of `plugin/skills/dropbox-use/SKILL.md`, the rule for a run that has started and not finished (the line that starts with `` - `started=yes`、`finished=no` ``) SHALL keep the waiting budget of 300 plus 180 seconds per online-only file plus five minutes, and SHALL say that 300 is the limit for a read that makes no progress, that a read that keeps making progress can last up to 3600 seconds so the waiting can end before the download, that the Terminal route usually runs with these default limits because the environment Claude sets does not reach the new Terminal window and Claude cannot change them for it, and that limits the user has exported (`export`) in their own shell startup files apply there instead, which was read from the code (the runner passes the environment of the shell Terminal opens) and not measured on a real Terminal. The line SHALL NOT name `DROPBOX_FIX_READ_WAIT` or `DROPBOX_FIX_READ_MAX`, and SHALL NOT say that the route always runs with the default limits.

#### Scenario: a Terminal run outlasts the waiting

- **WHEN** Claude waits for a Terminal run that has started and not finished
- **THEN** the skill tells it that a growing read can outlast the waiting, that Claude cannot change the limits for that route, and that the user's own shell settings can

##### Example: the Terminal waiting rule names the longest read

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the line that starts with `` - `started=yes`、`finished=no` ``
- **THEN** it contains `300 + 180`, `3600`, `可能會比下載先結束`, `通常`, `改不了`, `shell 設定檔`, `匯出` and `沒有在真的 Terminal 量過`, and contains none of `一律`, `DROPBOX_FIX_READ_WAIT` and `DROPBOX_FIX_READ_MAX`
