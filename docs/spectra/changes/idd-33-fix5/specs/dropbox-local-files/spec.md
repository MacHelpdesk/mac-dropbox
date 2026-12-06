## MODIFIED Requirements

### Requirement: download-via-terminal runs download from a private run folder

`dropbox-fix.sh download-via-terminal PATH` SHALL accept PATH under the same rules as `download` (exit 1 otherwise) and SHALL print the usage text and exit 64 without PATH. `DROPBOX_FIX_OSA_WAIT` (default 60) and `DROPBOX_FIX_PAUSE` (default 180) SHALL each be 1 to 5 digits when set, an empty value included; otherwise it SHALL print the usage text and exit 64. When PATH holds no online-only file it SHALL print `online_only=0` and exit 0 without calling `osascript`; when free space is smaller than the online-only total it SHALL exit 4 without calling `osascript`. Its contract: what it hands over and everything the run writes (work lists, output, messages, the stop reason) stay in the run folder it creates inside `~/.local/state/mac-dropbox/runs` under the physical home folder. It SHALL create the runs folder with mode 700 when it is missing, SHALL NOT change the mode of an existing one, and SHALL exit 1 without calling `osascript` when the runs folder or the new run folder is a symbolic link, is not owned by the current user, is not mode 700, or shows any ACL entry (an ACL that cannot be read counts as one). No level from the physical home folder down to the runs folder may be a symbolic link; the runs folder's physical path (as `cd -P` and `pwd -P` give it) SHALL be the one used and handed to Terminal; and every folder from `/` down to it SHALL be owned by the current user or root, not writable by its group or others unless the sticky bit is set, and without an ACL entry that allows anything (entries that only deny are accepted, as every macOS home folder carries `group:everyone deny delete`; an ACL that cannot be read counts as one that allows). Otherwise it SHALL exit 1 without calling `osascript`. Only other accounts are guarded against, and processes of the current user are trusted. When the lock folder `runs/lock` is held by a runner that is still running it SHALL print the holder's run id on stderr and exit 9 without creating a run or calling `osascript`; a stale lock (its `pid` is not running, or it has no `pid` 60 seconds after it was made) SHALL be removed and reported on stderr. The scan's file lists SHALL be kept in the new run folder, which is removed again when nothing is started. The run folder is named by an 8-character run id of letters and digits and holds the marker file `mac-dropbox-run`, `path` (the physical PATH, NUL-terminated, byte for byte), `pause` (the pause in seconds), copies of `dropbox-fix.sh` and `iopolicy.js` taken at that moment, and `runner.sh` (content that does not depend on PATH); the marker, `path`, `pause` and both copies SHALL be mode 400 and `runner.sh` mode 500, so that editing or updating the plugin while a download runs does not change the script the run executes; when any of this fails, or when the copy of `dropbox-fix.sh` does not pass `bash -n`, it SHALL remove the run folder, print a reason on stderr and exit 1 without calling `osascript`. It SHALL run `osascript -` with a fixed AppleScript on standard input and the path of `runner.sh` as its only argument, built into the Terminal `do script` command with `quoted form of`, so that neither PATH nor the run folder appears in the AppleScript source. On success it SHALL print `run_id=<id>` and exit 0. When `osascript` exits non-zero it SHALL claim the run for cancelling as `terminal-cancel` does; when the claim is cancel it SHALL remove the run, print a reason on stderr and exit 6 without printing `run_id=`; when the runner has the claim it SHALL print `run_id=<id>` and exit 0; otherwise it SHALL print `run_id=<id>` and exit 6. When it is interrupted while `osascript` runs, it SHALL cancel the run when it can and otherwise print `run_id=<id>`. When `osascript` has not ended within `DROPBOX_FIX_OSA_WAIT` seconds it SHALL stop it within a bounded time, say on stderr whether it stopped, print `run_id=<id>` and exit 6.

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
- **THEN** the exit code is 0, stdout has an 8-character `run_id=`, the stub was called once and received exactly `-` and `<run folder>/runner.sh`, its standard input contains `quoted form of` and `do script` and neither the folder name nor the run folder, the `path` file holds the folder, the run folder holds byte-identical copies of `dropbox-fix.sh` and `iopolicy.js`, the run folder is mode 700, `path` and the copy of `dropbox-fix.sh` are mode 400, `runner.sh` is mode 500, `pause` holds 180, and no file was read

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

##### Example: an open runs folder is refused and left as it is

- **GIVEN** a Dropbox folder with one online-only file and an existing `runs` folder with mode 755
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` and then `dropbox-fix.sh terminal-result zzzz9999` run
- **THEN** the first exits 1 with no Terminal call, and the mode of `runs` is still 755 after both

##### Example: a copy that does not parse is refused

- **GIVEN** a copy of the plugin's scripts folder whose `dropbox-fix.sh` ends with a line that does not parse, and a Dropbox folder with one online-only file
- **WHEN** that `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr says the copy does not parse, the stubbed `osascript` records no Terminal call, and the runs folder is empty

##### Example: a trailing newline is kept

- **GIVEN** a Dropbox folder holding an online-only file named `b.pdf` followed by a newline and another online-only file named `b.pdf`
- **WHEN** `dropbox-fix.sh download-via-terminal` runs on the path of the first one
- **THEN** the exit code is 0, reading the run folder's `path` file up to a NUL succeeds, and it holds that path with its trailing newline

##### Example: any ACL entry is refused

- **GIVEN** a Dropbox folder with one online-only file and a `runs` folder of mode 700 with the ACL entry `everyone deny delete`
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` and `dropbox-fix.sh terminal-result zzzz9999` run
- **THEN** both exit 1 and the stubbed `osascript` records no Terminal call

##### Example: a second Terminal download is refused

- **GIVEN** a Dropbox folder with one online-only file and `runs/lock` holding the pid of a running process and the run id `held0001`
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 9, stderr names `held0001`, the stubbed `osascript` records no Terminal call, and the runs folder holds only `lock`

##### Example: a stale lock is removed

- **GIVEN** a Dropbox folder with one online-only file, a policy of `on`, and `runs/lock` holding the pid of a process that has ended
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs and its runner is run
- **THEN** the launcher exits 0 and says on stderr that a stale lock was removed, the run's `exit_code` holds `0`, and `runs/lock` is gone afterwards

##### Example: a group-writable folder on the way is refused

- **GIVEN** a Dropbox folder with one online-only file and `~/.local` with mode 775
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr names `.local` as changeable by another account, and the stubbed `osascript` records no Terminal call

##### Example: a linked level is refused

- **GIVEN** a Dropbox folder with one online-only file and `~/.local/state/mac-dropbox` as a symbolic link to an empty mode-700 folder elsewhere
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr names a symbolic link, the folder elsewhere is still empty, and the stubbed `osascript` records no Terminal call

##### Example: a deny-only ACL on the home folder is accepted

- **GIVEN** a Dropbox folder with one online-only file and the ACL entry `group:everyone deny delete` on the home folder
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs, and again after the entry `everyone allow add_file` replaces it
- **THEN** the first exits 0 with one Terminal call and the second exits 1

##### Example: the path handed to Terminal is physical

- **GIVEN** a Dropbox folder with one online-only file
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the second argument given to the stubbed `osascript` is the run's `runner.sh` under the physical path of the runs folder

---
### Requirement: the Terminal runner claims the run and checks what it runs

`runner.sh` SHALL work inside its own folder and SHALL first check the contract: its folder and the runs folder above it belong to the current user, are mode 700 and show no ACL entry; otherwise it SHALL exit 8 without writing anything. It SHALL then create the symbolic link `claim` pointing to `runner` and read it back; when `claim` already exists (as anything), or is not then a link to `runner`, it SHALL exit 0 without reading anything. It SHALL record its process id in `pid`, then take the lock by creating the folder `../lock` and writing its pid and run id into it (removing a stale lock once, as `download-via-terminal` defines it); when another runner holds the lock it SHALL write the reason to `output`, publish `9` as `exit_code` and read no file. It SHALL release the lock when it ends. It SHALL then check that `path` holds exactly one NUL-terminated path and `pause` exactly one line of 1 to 5 digits; otherwise it SHALL write the reason to `output`, publish `8` as `exit_code` and read no file. Otherwise it SHALL run `/bin/bash ./dropbox-fix.sh download <path>` from its folder, never the plugin's own copy, with `DROPBOX_FIX_PAUSE` set to the pause and `DROPBOX_FIX_RUN_DIR` set to its folder, so that `download` keeps its work lists in `work` inside the folder and records the time of each read in `last-read` in the runs folder; it SHALL write standard output to `output` and standard error to `messages`, and publish the exit status as `exit_code` by writing a temporary file and renaming it only when the write succeeded. It SHALL NOT print file names in the Terminal window.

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

##### Example: the runner does nothing when the claim is a folder

- **GIVEN** a run created by `download-via-terminal` with a folder named `claim` in it
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** the exit code is 0 and no file is read

##### Example: runner refuses a path file with more than one path

- **GIVEN** a run created by `download-via-terminal` whose `path` file has a second NUL-terminated path appended
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** `exit_code` holds `8`, `output` says the path file does not hold exactly one path, and no file is read

##### Example: the runner keeps messages apart from the output

- **GIVEN** a run created by `download-via-terminal` for a Dropbox folder with `a.pdf` online-only and a policy of `on`
- **WHEN** `runner.sh` is run with `/bin/bash` and then `terminal-result` reads the run
- **THEN** `messages` contains `pass 1, file 1/1`, `output` does not, and the result contains `--- download messages ---`

##### Example: runner writes nothing in a folder outside the contract

- **GIVEN** a run created by `download-via-terminal` whose folder was changed to mode 755
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** the exit status is 8, no `exit_code`, `claim` or `pid` is written, and no file is read

##### Example: the runner refuses while another holds the lock

- **GIVEN** a run created by `download-via-terminal` and `runs/lock` holding the pid of a running process
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** `exit_code` holds `9`, `output` names another Terminal download, no file is read, and the lock still holds the other pid
