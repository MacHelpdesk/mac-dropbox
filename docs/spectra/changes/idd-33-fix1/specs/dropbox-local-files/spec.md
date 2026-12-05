## MODIFIED Requirements

### Requirement: local-status reports online-only files by the dataless flag

`dropbox-fix.sh local-status PATH` SHALL count regular files under PATH, SHALL treat a file as online-only exactly when `stat -f %Sf` lists `dataless`, and SHALL print `files=`, `online_only=`, `online_only_bytes=` (sum of the online-only files' `st_size`), `free_bytes=` (free space on PATH's volume as `df -Pk` reports it, converted to bytes, so a multiple of 1024) and `materialize_policy=` (the value `iopolicy.js` prints for this process: `default`, `off`, `on` or `unknown`), one per line in that order. When a file's flags cannot be read or `find` reports an error, it SHALL also print `scan_errors=<n>` (the number of such errors) after `online_only_bytes=`; with no errors that line SHALL be left out. When the free space cannot be read, the `free_bytes=` line SHALL be left out and the other four lines SHALL keep their order. It SHALL NOT read any file's content and SHALL exit 0.

#### Scenario: count online-only files without reading them

- **WHEN** `local-status` runs on a Dropbox folder that holds both local and online-only files
- **THEN** it prints the five lines, exits 0, and no file content is read

##### Example: two of three files online-only

- **GIVEN** a Dropbox folder holding `a.pdf` (1000 bytes, flags `compressed,dataless`), `sub/b.docx` (500 bytes, flags `dataless`) and `c.txt` (20 bytes, no flags), 5000 KB available as reported by `df -Pk`, and a materialization policy of `default`
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout is `files=3`, `online_only=2`, `online_only_bytes=1500`, `free_bytes=5120000`, `materialize_policy=default`, the exit code is 0, and the stubbed read records no calls

##### Example: policy off is reported

- **GIVEN** a Dropbox folder with one online-only file and a materialization policy of `off`
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** the last line of stdout is `materialize_policy=off` and the exit code is 0

##### Example: unreadable subfolder reported

- **GIVEN** a Dropbox folder holding `a.pdf` and a subfolder that cannot be listed
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout contains `scan_errors=1` and the exit code is 0

---
### Requirement: download-via-terminal runs download in a new Terminal.app window

`dropbox-fix.sh download-via-terminal PATH` SHALL accept PATH under the same rules as `download` (exit 1 otherwise) and SHALL print the usage text and exit 64 without PATH. When PATH holds no online-only file it SHALL print `online_only=0` and exit 0 without calling `osascript`. When free space is smaller than the online-only total it SHALL print both numbers on stderr and exit 4 without calling `osascript`. Before anything else it SHALL check `DROPBOX_FIX_OSA_WAIT`: a value that is not a whole number of 1 to 5 digits SHALL print the usage text and exit 64. When PATH holds a file whose flags cannot be read, or `find` reports an error, it SHALL print the count on stderr and exit 7 without calling `osascript`. Otherwise it SHALL resolve `${TMPDIR:-/tmp}` to a physical absolute path and SHALL exit 1 without calling `osascript` when that folder is not owned by the current user or by root, when it is writable by its group or others without the sticky bit, or when the run folder path holds a character outside `A-Z a-z 0-9 / . _ -`. It SHALL create a run folder named `mac-dropbox-dl.XXXXXX` under that folder holding a marker file `mac-dropbox-run`, a file `path` with the physical PATH, a file `script` with the absolute path of `dropbox-fix.sh`, and `runner.sh`, whose content SHALL NOT depend on PATH; when writing any of them fails it SHALL remove the run folder and exit 1 without calling `osascript`. PATH SHALL reach the `path` file byte for byte, a trailing newline included. It SHALL run `osascript -` with a fixed AppleScript on standard input and the path of `runner.sh` as its only argument; the AppleScript SHALL build the Terminal `do script` command with `quoted form of` from that argument, so that neither PATH nor the run folder appears in the AppleScript source. On success it SHALL print `run_dir=<folder>` and exit 0. When `osascript` exits non-zero it SHALL print a reason on stderr, remove the run folder and exit 6. When `osascript` has not ended within `DROPBOX_FIX_OSA_WAIT` seconds (default 60) it SHALL stop it within a bounded time, print a reason on stderr, print `run_dir=<folder>` (the window can still start) and exit 6.

#### Scenario: download handed to Terminal.app

- **WHEN** `download-via-terminal` runs on a folder with online-only files and enough space
- **THEN** it starts one `osascript` with a fixed script, prints `run_dir=`, and returns without reading any file itself

##### Example: nothing online-only, no Terminal

- **GIVEN** a Dropbox folder whose files are all local
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** stdout contains `online_only=0`, the stubbed `osascript` records no Terminal call, and the exit code is 0

##### Example: too little space, no Terminal

- **GIVEN** online-only files totalling 1500 bytes and 1 KB available
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** stderr names 1024 and 1500, the stubbed `osascript` records no Terminal call, and the exit code is 4

##### Example: AppleScript source holds no path

- **GIVEN** a Dropbox folder named `it's $(x) a` holding an online-only file `b'c d.pdf`, and an `osascript` stub that records its arguments and standard input and exits 0
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 0, stdout has a `run_dir=` line, the stub received exactly the arguments `-` and `<run folder>/runner.sh`, its standard input contains `quoted form of` and `do script` and contains neither the folder name nor the run folder, the run folder's `path` file holds the folder, and no file was read

##### Example: osascript refused

- **GIVEN** a Dropbox folder with one online-only file and an `osascript` stub that exits 1
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 6, stderr is not empty, and no `mac-dropbox-dl.` folder is left under `TMPDIR`

##### Example: osascript hangs

- **GIVEN** `DROPBOX_FIX_OSA_WAIT=2`, a Dropbox folder with one online-only file, and an `osascript` stub that sleeps for 30 seconds
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** it ends within 10 seconds with exit code 6, stdout has a `run_dir=` line, and the stub process is no longer running

##### Example: untrusted temporary folder refused

- **GIVEN** a Dropbox folder with one online-only file and `TMPDIR` set to a folder with mode 777 and no sticky bit
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr is not empty, the stubbed `osascript` records no Terminal call, and no `mac-dropbox-dl.` folder is created

##### Example: unsafe characters in the run folder path refused

- **GIVEN** a Dropbox folder with one online-only file and `TMPDIR` set to a private folder whose name contains a space
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1 and the stubbed `osascript` records no Terminal call

##### Example: relative temporary folder resolved

- **GIVEN** a Dropbox folder with one online-only file and `TMPDIR` set to a relative path of a private folder
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 0 and the argument the stubbed `osascript` received starts with `/`

##### Example: invalid wait value

- **GIVEN** a Dropbox folder with one online-only file and `DROPBOX_FIX_OSA_WAIT=x`
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 64 and the stubbed `osascript` records no Terminal call

##### Example: a trailing newline is kept

- **GIVEN** a Dropbox folder holding an online-only file named `b.pdf` followed by a newline and another online-only file named `b.pdf`
- **WHEN** `dropbox-fix.sh download-via-terminal` runs on the path of the first one
- **THEN** the exit code is 0 and the run folder's `path` file holds that path with its trailing newline

---
### Requirement: the Terminal runner records the download

`runner.sh` SHALL locate its files from its own path, SHALL create `started` first, SHALL run `/bin/bash <script> download <path>` with standard output and standard error written to `output`, SHALL write that command's exit status to a temporary file and rename it to `exit_code` only when the write succeeded, and SHALL then exit. It SHALL NOT print file names in the Terminal window.

#### Scenario: a finished run

- **WHEN** `runner.sh` runs to the end
- **THEN** `started`, `output` and `exit_code` exist in its folder

##### Example: runner records the download

- **GIVEN** a run folder created by `download-via-terminal` for a Dropbox folder with `a.pdf` online-only, a materialization policy of `on`, and reading a file clearing its `dataless` flag
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** `started` exists, `exit_code` holds `0`, and `output` contains `downloaded=1`

---
### Requirement: terminal-result reports a Terminal run

`dropbox-fix.sh terminal-result RUN_DIR [SECONDS]` SHALL remove every trailing slash from RUN_DIR and SHALL refuse, with exit 1 and without removing anything, a RUN_DIR that is a symbolic link, whose last component is not `mac-dropbox-dl.` followed by six letters or digits, that is not a folder owned by the current user, or whose marker file `mac-dropbox-run` is missing or not a regular file. SECONDS SHALL default to 0 only when it is omitted; a given SECONDS that is not 1 to 5 digits SHALL print the usage text and exit 64. It SHALL wait at most SECONDS seconds for `exit_code` to appear. It SHALL look for `exit_code` before `started` and print `started=yes` whenever `exit_code` exists. It SHALL print `started=yes` or `started=no` and `finished=yes` or `finished=no`. When `exit_code` exists it SHALL check that `exit_code` holds only digits and that `output` is a regular file; when either check fails it SHALL print a reason on stderr, keep RUN_DIR and exit 1. Otherwise it SHALL print `exit_code=<n>`, then the content of `output` unchanged, remove the files the run wrote (and no other file), remove RUN_DIR with `rmdir`, and exit 0. It SHALL exit 0 whenever it read a run folder that has not finished.

#### Scenario: polling a run

- **WHEN** `terminal-result` reads a run folder before and after the runner finishes
- **THEN** it first reports not finished, then reports the exit code and output and removes the folder

##### Example: not started

- **GIVEN** a run folder with the marker file and no `started`
- **WHEN** `dropbox-fix.sh terminal-result <folder>` runs
- **THEN** stdout contains `started=no` and `finished=no`, the folder still exists, and the exit code is 0

##### Example: started, not finished

- **GIVEN** a run folder with the marker file and `started` but no `exit_code`
- **WHEN** `dropbox-fix.sh terminal-result <folder> 1` runs
- **THEN** stdout contains `started=yes` and `finished=no`, the folder still exists, and the exit code is 0

##### Example: finished, then removed

- **GIVEN** a run folder with the marker file, `started`, `exit_code` holding `2`, and `output` holding `still_online_only=1`
- **WHEN** `dropbox-fix.sh terminal-result <folder>` runs
- **THEN** stdout contains `finished=yes`, `exit_code=2` and `still_online_only=1`, the folder no longer exists, and the exit code is 0

##### Example: folder without marker refused

- **GIVEN** a folder named `plain`, a folder named `mac-dropbox-dl.abcdef` without the marker file, a folder `mac-dropbox-dl.abcdef/sub` holding a marker file, and a symbolic link named `mac-dropbox-dl.zzzzzz` to a run folder
- **WHEN** `dropbox-fix.sh terminal-result` runs on each of them, the symbolic link given with two trailing slashes
- **THEN** each exit code is 1 and every folder still exists

##### Example: unreadable result kept

- **GIVEN** a run folder with the marker file, `started` and `exit_code` holding `0`, and no `output`
- **WHEN** `dropbox-fix.sh terminal-result <folder>` runs
- **THEN** the exit code is 1, stderr is not empty, and the folder still exists

##### Example: finished implies started

- **GIVEN** a run folder with the marker file, `exit_code` holding `0`, an empty `output`, and no `started`
- **WHEN** `dropbox-fix.sh terminal-result <folder>` runs
- **THEN** stdout contains `started=yes` and `finished=yes`

## ADDED Requirements

### Requirement: a scan that cannot read every file stops download

When a file's flags under PATH cannot be read or `find` reports an error, `download` and `download-via-terminal` SHALL read no file, SHALL NOT call `osascript`, SHALL print the number of errors on stderr, and SHALL exit 7. The check SHALL run before the `online_only=0` check, so a partial scan is never reported as nothing to download.

#### Scenario: a folder that cannot be listed

- **WHEN** `download` runs on a folder with a subfolder that cannot be listed
- **THEN** it reads nothing and exits 7

##### Example: unreadable subfolder stops download

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and a subfolder that cannot be listed
- **WHEN** `dropbox-fix.sh download <folder>` and `dropbox-fix.sh download-via-terminal <folder>` run
- **THEN** both exit with 7, no file is read, and the stubbed `osascript` records no Terminal call
