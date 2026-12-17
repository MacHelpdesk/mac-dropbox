## MODIFIED Requirements

### Requirement: the Terminal route's subcommands are named for the request

`plugin/scripts/dropbox-fix.sh` SHALL name the three subcommands of the Terminal route `request-download`, `request-result` and `request-cancel`. It SHALL NOT accept the names they had before 0.11.0 (`download-via-terminal`, `terminal-result`, `terminal-cancel`): called with one of them it SHALL print the usage and exit 64 without opening Terminal or reading a run. No tracked file outside `CHANGELOG.md`, `README.md`, `docs/spectra/changes/` and this spec SHALL contain an old name, the messages of `dropbox-run` included. `plugin/data/dropbox-run.pin` SHALL name version 0.11.0 or later, the first version of the tool whose messages use the new names. The row of the asked-first list of the skill for `request-download` SHALL tell Claude to say that the window only reads and that Dropbox does the download. `plugin/skills/dropbox-use/SKILL.md` and `README.md` SHALL say that the Terminal window only reads the files and that Dropbox does the download.

#### Scenario: an old name is used

- **GIVEN** a caller that still uses a name from before 0.11.0
- **WHEN** it runs the script with that name
- **THEN** the script prints the usage and exits 64

##### Example: old names are refused and gone

- **GIVEN** the repository at this commit
- **WHEN** a test runs `dropbox-fix.sh` with the old name of `request-download` and a path and with the other two old names and a well-formed run id, searches the tracked files outside `CHANGELOG.md`, `README.md`, `docs/spectra/changes/` and this spec for the old names, and reads the pin
- **THEN** each call exits 64 and prints the usage, which names `dropbox-fix.sh request-download PATH`, on standard error, the search runs and finds nothing, the pin names 0.11.0 or later, the asked-first row for `request-download` names `只讀檔` and `下載由 Dropbox 做`, the section of the skill on `request-download` names `只是讀檔` and `抓檔案的是 Dropbox`, and `README.md` names `Terminal 視窗裡只讀檔`
