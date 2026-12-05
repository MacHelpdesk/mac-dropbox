## MODIFIED Requirements

### Requirement: the skill downloads through Terminal.app when the materialization policy is off or default

`plugin/skills/dropbox-use/SKILL.md` SHALL say that a plain read downloads an online-only file only when `local-status` reports a `materialize_policy` other than `off`, and SHALL NOT say without that condition that a plain read downloads the file. When `local-status` reports `materialize_policy=off` or `materialize_policy=default`, the skill SHALL tell Claude not to run `download`, to ask first, then to run `download-via-terminal`, read the result with `terminal-result`, and run `local-status` again. It SHALL hand the download to the user's Finder step in exactly these four cases, stated as a closed list: (a) `download-via-terminal` exits 6 without printing `run_dir=`; (b) `terminal-result` still reports `started=no` after waiting, including the run of an exit 6 that printed `run_dir=`; (c) the Terminal download reports `exit_code=5`; (d) files are still online-only after a second `download-via-terminal` run (that run ends with `exit_code=2`, or `local-status` then reports `online_only` above 0); after the first run ends, whatever its exit code and whatever `stopped=` it printed, Claude SHALL run `local-status` and, when files remain online-only, run `download-via-terminal` once more with the same consent; `stopped=` lines SHALL be treated as diagnostics only. When a run has started but not finished within the bound the skill states, Claude SHALL stop waiting and tell the user, without starting the Finder step on its own. The Terminal section SHALL NOT tell Claude to change `DROPBOX_FIX_READ_WAIT`. The exit-code table for `download` SHALL keep a row for exit code 5 and have a row for exit code 7. The third task of Step 0 (download and measure again) SHALL be completed only after `local-status` reports `online_only=0`, with the note `經 Terminal.app 下載` or `由使用者下載`.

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

##### Example: attempts are counted

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the Terminal section of Step 3
- **THEN** it names `第一次` and `第二次`, does not contain `DROPBOX_FIX_READ_WAIT` or `常常`, and does not contain `不要再跑 \`download-via-terminal\``; and the download exit-code table has a row whose first cell is `7`
