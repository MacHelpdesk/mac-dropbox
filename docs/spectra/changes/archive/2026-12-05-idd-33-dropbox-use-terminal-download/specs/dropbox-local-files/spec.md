## ADDED Requirements

### Requirement: download-via-terminal runs download in a new Terminal.app window

`dropbox-fix.sh download-via-terminal PATH` SHALL accept PATH under the same rules as `download` (exit 1 otherwise) and SHALL print the usage text and exit 64 without PATH. When PATH holds no online-only file it SHALL print `online_only=0` and exit 0 without calling `osascript`. When free space is smaller than the online-only total it SHALL print both numbers on stderr and exit 4 without calling `osascript`. Otherwise it SHALL create a run folder named `mac-dropbox-dl.XXXXXX` under `${TMPDIR:-/tmp}` holding a marker file `mac-dropbox-run`, a file `path` with the physical PATH, a file `script` with the absolute path of `dropbox-fix.sh`, and `runner.sh`, whose content SHALL NOT depend on PATH. It SHALL run `osascript -` with a fixed AppleScript on standard input and the path of `runner.sh` as its only argument; the AppleScript SHALL build the Terminal `do script` command with `quoted form of` from that argument, so that neither PATH nor the run folder appears in the AppleScript source. On success it SHALL print `run_dir=<folder>` and exit 0. When `osascript` exits non-zero it SHALL print a reason on stderr, remove the run folder and exit 6. When `osascript` has not ended within `DROPBOX_FIX_OSA_WAIT` seconds (default 60) it SHALL stop it, print a reason on stderr, print `run_dir=<folder>` (the window can still start) and exit 6.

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

---
### Requirement: the Terminal runner records the download

`runner.sh` SHALL locate its files from its own path, SHALL create `started` first, SHALL run `/bin/bash <script> download <path>` with standard output and standard error written to `output`, SHALL write that command's exit status to `exit_code` by writing a temporary file and renaming it, and SHALL then exit. It SHALL NOT print file names in the Terminal window.

#### Scenario: a finished run

- **WHEN** `runner.sh` runs to the end
- **THEN** `started`, `output` and `exit_code` exist in its folder

##### Example: runner records the download

- **GIVEN** a run folder created by `download-via-terminal` for a Dropbox folder with `a.pdf` online-only, a materialization policy of `on`, and reading a file clearing its `dataless` flag
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** `started` exists, `exit_code` holds `0`, and `output` contains `downloaded=1`

---
### Requirement: terminal-result reports a Terminal run

`dropbox-fix.sh terminal-result RUN_DIR [SECONDS]` SHALL refuse, with exit 1 and without removing anything, a RUN_DIR whose name does not start with `mac-dropbox-dl.`, that is a symbolic link, or that does not hold the marker file `mac-dropbox-run`. SECONDS SHALL be a whole number (default 0); otherwise it SHALL print the usage text and exit 64. It SHALL wait at most SECONDS seconds for `exit_code` to appear. It SHALL print `started=yes` or `started=no` and `finished=yes` or `finished=no`. When `exit_code` exists it SHALL also print `exit_code=<n>`, then the content of `output` unchanged, and SHALL remove RUN_DIR. It SHALL exit 0 whenever it read a run folder.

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

- **GIVEN** a folder named `plain` without the marker file
- **WHEN** `dropbox-fix.sh terminal-result <folder>` runs
- **THEN** the exit code is 1 and the folder still exists
