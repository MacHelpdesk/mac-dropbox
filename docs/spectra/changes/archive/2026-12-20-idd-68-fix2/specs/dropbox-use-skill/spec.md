## MODIFIED Requirements

### Requirement: the skill passes on that a check for a restart did not run

Where `plugin/skills/dropbox-use/SKILL.md` describes how a download compares the pid of `fileproviderd`, for the direct `download` and for the Terminal run, it SHALL say that a lookup that fails skips that check (or, at the start, every check of the run) while the download goes on, and name the start of the line that stderr then holds, `fileproviderd could not be looked up (pgrep failed`, after leading spaces are taken off, so that a file name with the same words in a progress line does not count. It SHALL tell Claude to tell the user, for a line that ends in `will not be noticed`, that a restart was not checked for during the whole download, and for one that ends in `was not checked this time`, that one check was skipped and that the next lookup that works is still compared with the pid of the start.

#### Scenario: a download whose check was skipped

- **WHEN** a line of a download's messages starts with `fileproviderd could not be looked up (pgrep failed`
- **THEN** Claude tells the user, also when the exit code is 0

##### Example: a check that did not run is passed on

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section on the direct download and the Terminal section of Step 3
- **THEN** in each, the line that names `fileproviderd could not be looked up` also says `告訴使用者` and `去掉開頭的空格之後` and names `will not be noticed` and `was not checked this time`
