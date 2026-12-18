## ADDED Requirements

### Requirement: the skill's Terminal waiting rule states how long a growing read can last

In the Terminal section of `plugin/skills/dropbox-use/SKILL.md`, the rule for a run that has started and not finished (the line that starts with `` - `started=yes`、`finished=no` ``) SHALL keep the waiting budget of 300 plus 180 seconds per online-only file plus five minutes, and SHALL say that 300 is the limit for a read that makes no progress, that a read that keeps making progress can last up to 3600 seconds so the waiting may end before the download, and that the Terminal route always runs with these default limits because Claude cannot change them for it. The line SHALL NOT name `DROPBOX_FIX_READ_WAIT` or `DROPBOX_FIX_READ_MAX`.

#### Scenario: a Terminal run outlasts the waiting

- **WHEN** Claude waits for a Terminal run that has started and not finished
- **THEN** the skill tells it that a growing read can outlast the waiting and that the limits cannot be changed for that route

##### Example: the Terminal waiting rule names the longest read

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the line that starts with `` - `started=yes`、`finished=no` ``
- **THEN** it contains `300 + 180`, `3600`, `可能會比下載先結束` and `改不了`, and contains neither `DROPBOX_FIX_READ_WAIT` nor `DROPBOX_FIX_READ_MAX`
