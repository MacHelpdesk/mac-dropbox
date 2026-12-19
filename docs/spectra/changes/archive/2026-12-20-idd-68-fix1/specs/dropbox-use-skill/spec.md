## ADDED Requirements

### Requirement: the skill passes on that a check for a restart did not run

Where `plugin/skills/dropbox-use/SKILL.md` describes how a download compares the pid of `fileproviderd`, for the direct `download` and for the Terminal run, it SHALL say that a lookup that fails skips that check (or, at the start, every check of the run) while the download goes on, name the words `fileproviderd could not be looked up` that stderr then holds, and tell Claude to tell the user that a restart of `fileproviderd` during the download was not fully checked for.

#### Scenario: a download whose check was skipped

- **WHEN** the messages of a download hold `fileproviderd could not be looked up`
- **THEN** Claude tells the user, also when the exit code is 0

##### Example: a check that did not run is passed on

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section on the direct download and the Terminal section of Step 3
- **THEN** in each, the line that names `fileproviderd could not be looked up` also says `告訴使用者`
