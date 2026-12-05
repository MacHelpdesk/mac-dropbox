## MODIFIED Requirements

### Requirement: a scan that cannot read every file stops download

When `find` exits with an error or prints one, when sorting the file list fails, or when a file's flags under PATH cannot be read, `download` and `download-via-terminal` SHALL read no file, SHALL NOT call `osascript`, SHALL print the number of errors on stderr, and SHALL exit 7. The check SHALL run before the `online_only=0` check, so a partial scan is never reported as nothing to download. During `download`, a file whose flags cannot be read after its read SHALL be counted as still online-only.

#### Scenario: a folder that cannot be listed

- **WHEN** `download` runs on a folder with a subfolder that cannot be listed
- **THEN** it reads nothing and exits 7

##### Example: unreadable subfolder stops download

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and a subfolder that cannot be listed
- **WHEN** `dropbox-fix.sh download <folder>` and `dropbox-fix.sh download-via-terminal <folder>` run
- **THEN** both exit with 7, no file is read, and the stubbed `osascript` records no Terminal call

## REMOVED Requirements

### Requirement: download-via-terminal runs download in a new Terminal.app window

**Reason**: The run folder moves from `$TMPDIR` to a private folder under the home folder and is named by a run id (MacHelpdesk/mac-dropbox#33, the maintainer's decision of 2026-12-05).
**Migration**: See "download-via-terminal runs download from a private run folder".

### Requirement: the Terminal runner records the download

**Reason**: The runner now claims the run and checks its folder and the script before reading anything.
**Migration**: See "the Terminal runner claims the run and checks what it runs".

### Requirement: terminal-result reports a Terminal run

**Reason**: terminal-result now takes a run id instead of a path.
**Migration**: See "terminal-result reports a run by its id".

## ADDED Requirements

### Requirement: download-via-terminal runs download from a private run folder

`dropbox-fix.sh download-via-terminal PATH` SHALL accept PATH under the same rules as `download` (exit 1 otherwise) and SHALL print the usage text and exit 64 without PATH. `DROPBOX_FIX_OSA_WAIT` (default 60) and `DROPBOX_FIX_PAUSE` (default 180) SHALL each be 1 to 5 digits when set, an empty value included; otherwise it SHALL print the usage text and exit 64. When PATH holds no online-only file it SHALL print `online_only=0` and exit 0 without calling `osascript`; when free space is smaller than the online-only total it SHALL exit 4 without calling `osascript`. Otherwise it SHALL use the folder `~/.local/state/mac-dropbox/runs` (created with mode 700 when missing), resolved to its physical path, and SHALL exit 1 without calling `osascript` when that path holds a character other than ASCII letters, digits, `/`, `.`, `_` and `-`, when any folder from `/` down to it is owned by an account other than the current user and root, is writable by its group or others without the sticky bit, or has an ACL entry that allows writing, or when the folder itself is not a mode 700 folder of the current user. It SHALL create a run folder there named by an 8-character run id of letters and digits, mode 700, holding the marker file `mac-dropbox-run`, `path` (the physical PATH, NUL-terminated, byte for byte), `pause` (the pause in seconds), copies of `dropbox-fix.sh` and `iopolicy.js` taken at that moment, and `runner.sh` (content that does not depend on PATH); the marker, `path`, `pause` and both copies SHALL be mode 400 and `runner.sh` mode 500, so that editing or updating the plugin while a download runs does not change the script the run executes; when any of this fails, or when the copy of `dropbox-fix.sh` does not pass `bash -n`, it SHALL remove the run folder, print a reason on stderr and exit 1 without calling `osascript`. It SHALL run `osascript -` with a fixed AppleScript on standard input and the path of `runner.sh` as its only argument, built into the Terminal `do script` command with `quoted form of`, so that neither PATH nor the run folder appears in the AppleScript source. On success it SHALL print `run_id=<id>` and exit 0. When `osascript` exits non-zero it SHALL try to claim the run for cancelling (see the runner requirement); when that succeeds it SHALL remove the run folder, print a reason on stderr and exit 6 without printing `run_id=`; when the runner has already claimed the run it SHALL print `run_id=<id>` and exit 0. When `osascript` has not ended within `DROPBOX_FIX_OSA_WAIT` seconds it SHALL stop it within a bounded time, say on stderr whether it stopped, print `run_id=<id>` and exit 6.

#### Scenario: download handed to Terminal.app

- **WHEN** `download-via-terminal` runs on a folder with online-only files and enough space
- **THEN** it starts one `osascript` with a fixed script, prints `run_id=`, and reads no file itself

##### Example: nothing online-only, no Terminal

- **GIVEN** a Dropbox folder whose files are all local
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** stdout is `online_only=0`, the stubbed `osascript` records no Terminal call, and the exit code is 0

##### Example: too little space, no Terminal

- **GIVEN** online-only files totalling 1500 bytes and 1 KB available
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** stderr names 1024 and 1500, the stubbed `osascript` records no Terminal call, and the exit code is 4

##### Example: AppleScript source holds no path

- **GIVEN** a Dropbox folder named `it's $(x) a` holding an online-only file `b'c d.pdf`, and an `osascript` stub that records its arguments and standard input and exits 0
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 0, stdout has an 8-character `run_id=`, the stub received exactly `-` and `<run folder>/runner.sh`, its standard input contains `quoted form of` and `do script` and neither the folder name nor the run folder, the `path` file holds the folder, the run folder holds byte-identical copies of `dropbox-fix.sh` and `iopolicy.js`, the run folder is mode 700, `path` and the copy of `dropbox-fix.sh` are mode 400, `runner.sh` is mode 500, `pause` holds 180, and no file was read

##### Example: osascript refused

- **GIVEN** a Dropbox folder with one online-only file and an `osascript` stub that exits 1
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 6, stderr is not empty, stdout has no `run_id=`, and the runs folder is empty

##### Example: osascript error after the run started

- **GIVEN** a Dropbox folder with one online-only file, a policy of `on`, and an `osascript` stub that runs the runner and then exits 1
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 0, stdout has `run_id=`, and that run's `exit_code` holds 0

##### Example: osascript hangs

- **GIVEN** `DROPBOX_FIX_OSA_WAIT=2`, a Dropbox folder with one online-only file, and an `osascript` stub that records its pid and sleeps for 30 seconds
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** it ends within 10 seconds with exit code 6, stdout has `run_id=`, and the recorded stub process is no longer running

##### Example: invalid wait value

- **GIVEN** a Dropbox folder with one online-only file
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs with `DROPBOX_FIX_OSA_WAIT=x`, with `DROPBOX_FIX_OSA_WAIT` set to the empty string, and with `DROPBOX_FIX_PAUSE=x`
- **THEN** each exit code is 64 and the stubbed `osascript` records no Terminal call

##### Example: a folder on the way that others can change is refused

- **GIVEN** a Dropbox folder with one online-only file and a home folder with mode 777 and no sticky bit
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr says the folder can be changed by another account, and the stubbed `osascript` records no Terminal call

##### Example: unsafe characters in the run folder path refused

- **GIVEN** a home folder whose path contains a space and a Dropbox folder under it with one online-only file
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs with that home folder
- **THEN** the exit code is 1 and the stubbed `osascript` records no Terminal call

##### Example: a copy that does not parse is refused

- **GIVEN** a copy of the plugin's scripts folder whose `dropbox-fix.sh` ends with a line that does not parse, and a Dropbox folder with one online-only file
- **WHEN** that `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr says the copy does not parse, the stubbed `osascript` records no Terminal call, and the runs folder is empty

##### Example: a trailing newline is kept

- **GIVEN** a Dropbox folder holding an online-only file named `b.pdf` followed by a newline and another online-only file named `b.pdf`
- **WHEN** `dropbox-fix.sh download-via-terminal` runs on the path of the first one
- **THEN** the exit code is 0 and the run folder's `path` file holds that path with its trailing newline

---
### Requirement: the Terminal runner claims the run and checks what it runs

`runner.sh` SHALL work inside its own folder and SHALL first create the symbolic link `claim` pointing to `runner`; when `claim` already exists it SHALL exit 0 without reading anything. It SHALL then check that its folder belongs to the current user and is mode 700, that `path` and `pause` are complete (a NUL-terminated path, a pause of 1 to 5 digits), and that the copies `dropbox-fix.sh` and `iopolicy.js` in its folder are regular files, not symbolic links, owned by the current user and not writable by their group or others; when any check fails it SHALL write the reason to `output`, publish `8` as `exit_code` and read no file. Otherwise it SHALL run `/bin/bash ./dropbox-fix.sh download <path>` from its folder, never the plugin's own copy, with `DROPBOX_FIX_PAUSE` set to the pause, write standard output and standard error to `output`, and publish the exit status as `exit_code` by writing a temporary file and renaming it only when the write succeeded. It SHALL NOT print file names in the Terminal window.

#### Scenario: a finished run

- **WHEN** `runner.sh` runs to the end
- **THEN** `claim` points to `runner` and `output` and `exit_code` exist in its folder

##### Example: runner records the download

- **GIVEN** a run created by `download-via-terminal` for a Dropbox folder with `a.pdf` online-only, a policy of `on`, and reading a file clearing its `dataless` flag
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** `claim` points to `runner`, `exit_code` holds `0`, `output` contains `downloaded=1`, and `a.pdf` is read once

##### Example: runner does nothing after a cancel

- **GIVEN** a run created by `download-via-terminal` whose `claim` already points to `cancel`
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** the exit code is 0, no file is read and no `exit_code` is written

##### Example: the run keeps its copy when the plugin changes

- **GIVEN** a run created by a copy of the plugin's scripts folder for a Dropbox folder with `a.pdf` online-only and a policy of `on`, after which that `dropbox-fix.sh` is overwritten with a line that does not parse
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** `exit_code` holds `0` and `output` contains `downloaded=1`

##### Example: runner refuses an open run folder

- **GIVEN** a run created by `download-via-terminal` whose folder was changed to mode 755
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** `exit_code` holds `8` and no file is read

##### Example: runner refuses a script others can change

- **GIVEN** a run created by `download-via-terminal` whose copy of `dropbox-fix.sh` was changed to mode 666
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** `exit_code` holds `8`, `output` says the script can be changed by other accounts, and no file is read

---
### Requirement: terminal-result reports a run by its id

`dropbox-fix.sh terminal-result RUN_ID [SECONDS]` SHALL print the usage text and exit 64 when RUN_ID is not 8 ASCII letters or digits, or when a given SECONDS is not 1 to 5 digits (SECONDS defaults to 0 only when omitted). It SHALL locate the run in the runs folder checked as for `download-via-terminal` and SHALL exit 1 without removing anything when the run folder is a symbolic link, is not a mode 700 folder of the current user, or lacks a regular, non-link marker file. It SHALL wait at most SECONDS seconds for `exit_code`, stopping early when the run is cancelled. Without `exit_code` it SHALL print `started=yes` when `claim` points to `runner`, otherwise `started=no` (and `cancelled=yes` when `claim` points to `cancel`), then `finished=no`, and exit 0. With `exit_code` it SHALL exit 1 and keep the folder when `exit_code` is a symbolic link, not a regular file, unreadable or not only digits, or when `output` is a symbolic link, not a regular file or unreadable; otherwise it SHALL print `started=yes`, `finished=yes`, `exit_code=<n>`, the line `--- download output ---`, then the content of `output` unchanged, remove the files a run writes (and no other file), remove the folder with `rmdir`, and exit 0.

#### Scenario: polling a run

- **WHEN** `terminal-result` reads a run before and after the runner finishes
- **THEN** it first reports not finished, then reports the exit code and output and removes the run

##### Example: not started

- **GIVEN** a run folder with the marker file and no `claim`
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** stdout contains `started=no` and `finished=no`, the folder still exists, and the exit code is 0

##### Example: started, not finished

- **GIVEN** a run folder with the marker file and `claim` pointing to `runner`, and no `exit_code`
- **WHEN** `dropbox-fix.sh terminal-result <id> 1` runs
- **THEN** stdout contains `started=yes` and `finished=no` within a few seconds, and the exit code is 0

##### Example: finished, then removed

- **GIVEN** a run folder with the marker file, `claim` pointing to `runner`, `exit_code` holding `2`, and `output` holding `still_online_only=1`
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** stdout contains `finished=yes`, `exit_code=2`, `--- download output ---` and `still_online_only=1`, the folder no longer exists, and the exit code is 0

##### Example: unreadable result kept

- **GIVEN** a run folder with the marker file, `claim` pointing to `runner`, `exit_code` holding `0`, and no `output`
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** the exit code is 1, stderr is not empty, and the folder still exists

##### Example: a linked exit status is refused

- **GIVEN** a run folder with the marker file, an empty `output`, and `exit_code` as a symbolic link to a file holding `0`
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** the exit code is 1 and the folder still exists

##### Example: finished implies started

- **GIVEN** a run folder with the marker file, `exit_code` holding `0`, an empty `output`, and no `claim`
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** stdout contains `started=yes` and `finished=yes`

##### Example: run ids that are not runs are refused

- **GIVEN** a runs folder holding one run, and a symbolic link `linked01` in it pointing to a folder elsewhere that holds a marker, `exit_code` and `output`
- **WHEN** `terminal-result` runs with `abc`, with `../x/yy`, with an unknown 8-character id, with `linked01`, with the run after its marker is removed, with an empty SECONDS and with SECONDS `9999999`
- **THEN** the short id, the id with a slash and both SECONDS values exit 64; the unknown id, `linked01` and the run without a marker exit 1; and no folder is removed

---
### Requirement: terminal-cancel cancels a run that has not started

`dropbox-fix.sh terminal-cancel RUN_ID` SHALL locate the run as `terminal-result` does. It SHALL try to create `claim` pointing to `cancel`. When that succeeds it SHALL remove the run's files and folder as `terminal-result` does, print `cancelled=yes` and exit 0; the runner, started later, then finds `claim` or no folder and reads nothing. When `claim` already points to `runner` it SHALL print `cancelled=no` and `started=yes`, keep the folder and exit 0; when it already points to `cancel` it SHALL print `cancelled=yes` and exit 0.

#### Scenario: cancelling before Finder takes over

- **WHEN** `terminal-cancel` runs on a run that has not started and on one that has
- **THEN** the first is cancelled and removed, the second is reported as started and kept

##### Example: cancel before the runner starts

- **GIVEN** a run folder with the marker file and no `claim`
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs
- **THEN** stdout contains `cancelled=yes`, the folder no longer exists, and the exit code is 0

##### Example: cancel after the runner started

- **GIVEN** a run folder with the marker file and `claim` pointing to `runner`
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs
- **THEN** stdout contains `cancelled=no` and `started=yes`, the folder still exists, and the exit code is 0

---
### Requirement: download paces its reads and stops when fileproviderd restarts

`download` SHALL read one file at a time and, before every read after the first, wait `DROPBOX_FIX_PAUSE` seconds (default 0; a value that is not 1 to 5 digits SHALL print the usage text and exit 64), printing `  pausing <n>s` on stderr. It SHALL note the pid of the current user's `fileproviderd` before the first read and compare it after every read and every pause; when it differs it SHALL read no further file, print `stopped=fileproviderd_restarted` before `downloaded=`, say on stderr that `fileproviderd` changed, and exit 2. When no `fileproviderd` pid can be read at the start, this check SHALL be skipped.

#### Scenario: Dropbox's daemon restarts during a download

- **WHEN** `fileproviderd`'s pid changes after a read
- **THEN** `download` stops before the next file and exits 2

##### Example: a pause between files

- **GIVEN** a Dropbox folder with `a.pdf` and `b.pdf` online-only and a policy of `on`
- **WHEN** `DROPBOX_FIX_PAUSE=1 dropbox-fix.sh download <folder>` runs, and then `DROPBOX_FIX_PAUSE=x dropbox-fix.sh download <folder>`
- **THEN** the first exits 0 with exactly one `pausing 1s` line on stderr and takes at least one second, and the second exits 64

##### Example: fileproviderd restarts during the download

- **GIVEN** a Dropbox folder with `a.pdf` and `b.pdf` online-only, a policy of `on`, and a `pgrep` stub that answers 100 and then 200
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 2, stdout contains `stopped=fileproviderd_restarted`, exactly one file is read, and stderr says `fileproviderd changed`
