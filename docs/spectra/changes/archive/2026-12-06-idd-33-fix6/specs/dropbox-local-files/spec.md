## MODIFIED Requirements

### Requirement: download-via-terminal runs download from a private run folder

`dropbox-fix.sh download-via-terminal PATH` SHALL accept PATH under the same rules as `download` (exit 1 otherwise) and SHALL print the usage text and exit 64 without PATH. `DROPBOX_FIX_OSA_WAIT` (default 60) and `DROPBOX_FIX_PAUSE` (default 180) SHALL each be 1 to 5 digits when set, an empty value included; otherwise it SHALL print the usage text and exit 64. When PATH holds no online-only file it SHALL print `online_only=0` and exit 0 without calling `osascript`; when free space is smaller than the online-only total it SHALL exit 4 without calling `osascript`. Its contract: what it hands over and everything the run writes (work lists, output, messages, the stop reason) stay in the run folder it creates inside `~/.local/state/mac-dropbox/runs` under the physical home folder (the `osascript` error text included); the lock and `last-read` stay in the runs folder. It SHALL create the runs folder with mode 700 when it is missing, SHALL NOT change the mode of an existing one, and SHALL exit 1 without calling `osascript` when the runs folder or the new run folder is a symbolic link, is not owned by the current user, its whole mode (sticky and set-id bits included) is not exactly 0700, or it shows any ACL entry (an ACL that cannot be read counts as one). The folders SHALL be checked from `/` down, each before the next is looked at or created, so that nothing is created under a folder that fails: every folder of the home folder's physical path and every level below it up to the runs folder SHALL be owned, by user id, by the current user or root, not writable by its group or others unless the sticky bit is set, and without an ACL entry that allows anything; every ACL line SHALL parse as an entry that denies, and anything else, or an ACL that cannot be read, counts as one that allows (deny-only entries are accepted because macOS commonly gives home folders `group:everyone deny delete`). No level below the home folder may be a symbolic link. A level created at the same moment by another launcher is accepted when it then passes the check. The runs folder's physical path (as `cd -P` and `pwd -P` give it) SHALL equal the path that was checked, and it is the one used and handed to Terminal. Otherwise it SHALL exit 1 without calling `osascript`. Only other accounts are guarded against, and processes of the current user are trusted. When the lock folder `runs/lock` exists it SHALL exit 9 without calling `osascript`, checking before it creates a run and again just before it calls `osascript` (removing the run it made): when the pid in the lock is running it SHALL name the run on stderr; otherwise the lock was left behind, and it SHALL say so on stderr with the commands to check (`ps -p`, `pgrep -f` on the run folder) and to remove it (`rm -r` of the lock). It SHALL NOT remove a lock. The scan's file lists SHALL be kept in the new run folder, which is removed again when nothing is started. The run folder is named by an 8-character run id of letters and digits and holds the marker file `mac-dropbox-run`, `path` (the physical PATH, NUL-terminated, byte for byte), `pause` (the pause in seconds), copies of `dropbox-fix.sh` and `iopolicy.js` taken at that moment, and `runner.sh` (content that does not depend on PATH); the marker, `path`, `pause` and both copies SHALL be mode 400 and `runner.sh` mode 500, so that editing or updating the plugin while a download runs does not change the script the run executes; when any of this fails, or when the copy of `dropbox-fix.sh` does not pass `bash -n`, it SHALL remove the run folder, print a reason on stderr and exit 1 without calling `osascript`. From the moment the run folder exists, an interruption SHALL cancel the run when it can. It SHALL run `osascript -` with a fixed AppleScript on standard input and the path of `runner.sh` as its only argument, built into the Terminal `do script` command with `quoted form of`, so that neither PATH nor the run folder appears in the AppleScript source. On success it SHALL print `run_id=<id>` and exit 0; when that line cannot be written it SHALL print the id on stderr and exit 1. When `osascript` exits non-zero it SHALL claim the run for cancelling as `terminal-cancel` does; when the claim is cancel it SHALL remove the run as far as `terminal-cancel` can (the run stays cancelled when something is left), print a reason on stderr and exit 6 without printing `run_id=`; when the runner has the claim it SHALL print `run_id=<id>` and exit 0; otherwise it SHALL print `run_id=<id>` and exit 6. When it is interrupted while `osascript` runs, it SHALL cancel the run when it can and otherwise print `run_id=<id>`. When `osascript` has not ended within `DROPBOX_FIX_OSA_WAIT` seconds it SHALL stop it within a bounded time, say on stderr whether it stopped, print `run_id=<id>` and exit 6.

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

- **GIVEN** a Dropbox folder with one online-only file, a run created by `download-via-terminal`, and then the ACL entry `everyone deny delete` on the `runs` folder
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` and `dropbox-fix.sh terminal-result <id>` run
- **THEN** both exit 1, the stubbed `osascript` records no further Terminal call, and the same `terminal-result` exits 0 again once the entry is removed

##### Example: a second Terminal download is refused

- **GIVEN** a Dropbox folder with one online-only file and `runs/lock` holding the pid of a running process and the run id `held0001`
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 9, stderr names `held0001`, the stubbed `osascript` records no Terminal call, and the runs folder holds only `lock`

##### Example: a group-writable folder on the way is refused

- **GIVEN** a Dropbox folder with one online-only file and `~/.local` with mode 775
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr names `.local` as changeable by another account, the stubbed `osascript` records no Terminal call, and nothing is created under `~/.local/state`

##### Example: a linked level is refused

- **GIVEN** a Dropbox folder with one online-only file and `~/.local/state/mac-dropbox` as a symbolic link to an empty mode-700 folder elsewhere
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr names a symbolic link, the folder elsewhere is still empty, and the stubbed `osascript` records no Terminal call

##### Example: a deny-only ACL on the home folder is accepted

- **GIVEN** a Dropbox folder with one online-only file and the ACL entry `group:everyone deny delete` on the home folder
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs, and again after the entry `everyone allow add_file` replaces it
- **THEN** the first exits 0 with one Terminal call, the second exits 1 with no further call, and an allow entry that cannot be set while the deny entry could fails the test

##### Example: the path handed to Terminal is physical

- **GIVEN** a Dropbox folder with one online-only file
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the home folder's path differs from its physical path, and the second argument given to the stubbed `osascript` is the run's `runner.sh` under the physical path of the runs folder

##### Example: a lock left behind is refused, not removed

- **GIVEN** a Dropbox folder with one online-only file, a policy of `on`, and `runs/lock` holding the pid of a process that has ended and the run id `left0001`
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 9, stderr says the lock was left behind and gives `ps -p <pid>` and `rm -r`, the lock still holds the pid, and the stubbed `osascript` records no Terminal call

##### Example: a lock taken during the scan is seen before Terminal

- **GIVEN** a Dropbox folder with one online-only file and a `find` that creates `runs/lock` with a running pid while it lists
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 9, the stubbed `osascript` records no Terminal call, and the runs folder holds only `lock`

##### Example: a runs folder with the sticky bit is refused

- **GIVEN** a Dropbox folder with one online-only file and a `runs` folder with mode 1700
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1 and the stubbed `osascript` records no Terminal call

##### Example: a run id that cannot be printed

- **GIVEN** a Dropbox folder with one online-only file
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs with its standard output closed
- **THEN** the exit code is 1 and stderr contains `run_id=`

---
### Requirement: the Terminal runner claims the run and checks what it runs

`runner.sh` SHALL work inside its own folder and SHALL first check the contract: its folder and the runs folder above it belong to the current user, have the whole mode exactly 0700 and show no ACL entry; otherwise it SHALL exit 8 without writing anything. When `claim` exists in any form (a link included) it SHALL exit 0 without writing anything. It SHALL record its process id in `pid`, then create the symbolic link `claim` pointing to `runner` and read it back exactly; when that fails or the link is not exactly `runner`, it SHALL exit 0 without reading anything. It SHALL then take the lock by creating the folder `../lock` and writing its pid and run id into it, never taking over an existing lock: when the lock exists it SHALL write the reason to `output`, publish `9` as `exit_code` and read no file; when the lock cannot be created or recorded for another reason it SHALL publish `8`. It SHALL then check that `path` holds exactly one NUL-terminated path and `pause` exactly one line of 1 to 5 digits; otherwise it SHALL release the lock, write the reason to `output`, publish `8` as `exit_code` and read no file. When the download ends it SHALL release the lock before it publishes the exit code. When the runner is ended before that, the lock stays for the user to clear. Otherwise it SHALL run `/bin/bash ./dropbox-fix.sh download <path>` from its folder, never the plugin's own copy, with `DROPBOX_FIX_PAUSE` set to the pause and `DROPBOX_FIX_RUN_DIR` set to its folder, so that `download` keeps its work lists in `work` inside the folder and records the time of each read in `last-read` in the runs folder; it SHALL write standard output to `output` and standard error to `messages`, and publish the exit status as `exit_code` by writing a temporary file and renaming it only when the write succeeded. It SHALL NOT print file names in the Terminal window.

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

##### Example: the runner releases the lock before its result

- **GIVEN** a run created by `download-via-terminal` for a Dropbox folder with `a.pdf` online-only and a policy of `on`
- **WHEN** `runner.sh` is run with `/bin/bash` and then `download-via-terminal` runs again for another online-only file
- **THEN** the run's `exit_code` holds 0, `runs/lock` is gone, and the second launch exits 0

---
### Requirement: terminal-result reports a run by its id

`dropbox-fix.sh terminal-result RUN_ID [SECONDS]` SHALL print the usage text and exit 64 when RUN_ID is not 8 ASCII letters or digits, or when a given SECONDS is not 1 to 5 digits (SECONDS defaults to 0 only when omitted). It SHALL locate the run in the runs folder checked exactly as for `download-via-terminal` (the folders on the way included) without creating any folder or changing any mode (no runs folder means exit 1), and SHALL exit 1 without removing anything when the run folder does not meet the contract (a symbolic link, not owned by the current user, not mode 700, or any ACL entry), or lacks a regular, non-link marker file. It SHALL wait at most SECONDS seconds for `exit_code`, stopping early when the run is cancelled; when the run folder disappears while it waits it SHALL say so on stderr and exit 1. Without `exit_code` it SHALL print `started=yes` when `claim` points to `runner` (followed by `interrupted=yes` when `pid` names a process that no longer exists), otherwise `started=no` (and `cancelled=yes` when `claim` points to `cancel`), then `finished=no`, and exit 0. With `exit_code` it SHALL exit 1 and keep the folder when `exit_code` is a symbolic link, not a regular file, unreadable or not only digits, or when `output` or `messages` exists but is not a regular file or cannot be read, or `output` is missing; it SHALL read both before printing anything, then print `started=yes`, `finished=yes`, `exit_code=<n>`, `stopped=<reason>` when `output` has a line starting `stopped=` (the reason as written when it is `timeouts`, `fast_failures`, `fileproviderd_restarted` or `read_not_stopped`, otherwise `unknown`, an empty value included), the line `--- download output ---`, the content of `output` unchanged, a newline when the output does not end with one, the line `--- download messages ---`, the content of `messages` unchanged, then, only when every one of these writes succeeded, remove the run as `terminal-cancel` does, and exit 0; when a write fails it SHALL say so on stderr, keep the run and exit 1. The `stopped=` line SHALL be found by reading the output's lines in the shell, so that no failing helper program can make a reason disappear. When the runner is no longer running and there is no `exit_code`, `interrupted=yes` SHALL be printed and stderr SHALL say that its lock may be left behind.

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

##### Example: the stop reason is reported before the output

- **GIVEN** a finished run whose `output` starts with `stopped=fileproviderd_restarted`, and another whose `output` starts with `stopped=something_else`
- **WHEN** `terminal-result` reads each
- **THEN** the lines before `--- download output ---` hold `stopped=fileproviderd_restarted` for the first and `stopped=unknown` for the second

##### Example: an interrupted run

- **GIVEN** a run folder with the marker, `claim` pointing to `runner`, no `exit_code`, and `pid` naming a process that has ended
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** the exit code is 0 and stdout contains `started=yes`, `interrupted=yes` and `finished=no`

##### Example: a run removed while waiting

- **GIVEN** a run folder with the marker and `claim` pointing to `runner` that is removed three seconds later
- **WHEN** `dropbox-fix.sh terminal-result <id> 8` runs
- **THEN** the exit code is 1 and stderr says the run was removed while waiting

##### Example: a lookup creates nothing

- **GIVEN** a home folder without `~/.local`
- **WHEN** `terminal-result zzzz9999` and `terminal-cancel zzzz9999` run
- **THEN** both exit 1 and `~/.local` still does not exist

##### Example: an empty stop reason is unknown

- **GIVEN** a finished run whose `output` holds a line `stopped=` with no value
- **WHEN** `terminal-result` reads it
- **THEN** the lines before `--- download output ---` hold `stopped=unknown`

##### Example: messages that are not a file are refused

- **GIVEN** a finished run whose `messages` is a folder
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** the exit code is 1, no `finished=` line is printed, and the run folder is kept

##### Example: a result that cannot be written keeps the run

- **GIVEN** a finished run with `exit_code` 0 and an `output`
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs with its standard output closed
- **THEN** the exit code is 1 and the run folder is kept

---
### Requirement: terminal-cancel cancels a run that has not started

`dropbox-fix.sh terminal-cancel RUN_ID` SHALL locate the run as `terminal-result` does. It SHALL create `claim` pointing to `cancel` only when no `claim` exists in any form, and SHALL then read the claim back exactly (a target with anything more than `cancel` or `runner` counts as other). When `claim` is a link to `cancel` it SHALL remove the run's own entries (its files and the `scan` and `work` folders), then `claim`, then the marker, then the folder with `rmdir`; when an entry cannot be removed, or one of the run's file names is taken by something else, it SHALL keep `claim` and the marker, so the run stays cancelled and can still be found by its id, and when `claim` cannot be removed it SHALL keep the marker. It SHALL then print `cancelled=yes` and exit 0; a runner started later finds `claim` or no folder and reads nothing. When `claim` is a link to `runner` it SHALL print `cancelled=no` and `started=yes`, keep the folder and exit 0. When `claim` is anything else (a folder, or a link to anything else) it SHALL change nothing and exit 1.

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

##### Example: a cancel whose cleanup fails stays cancelled

- **GIVEN** a run folder with the marker and a `path` file that cannot be removed (immutable flag)
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs
- **THEN** the exit code is 0, stdout contains `cancelled=yes`, `claim` still points to `cancel`, and the marker is still there

##### Example: a claim that is a folder

- **GIVEN** a run folder with the marker and a folder named `claim`
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs
- **THEN** the exit code is 1, stdout has no `cancelled=` line, and the `claim` folder is still empty

---
### Requirement: download paces its reads and stops when fileproviderd restarts

`download` SHALL read one file at a time and, before every read after the first, wait `DROPBOX_FIX_PAUSE` seconds (default 0; a value that is not 1 to 5 digits SHALL print the usage text and exit 64; leading zeros are read as decimal), printing `  pausing <n>s` on stderr; when run by the Terminal runner (`DROPBOX_FIX_RUN_DIR` set), it SHALL keep `last-read` in the runs folder: before its first read it SHALL wait, saying so on stderr, until the pause plus one second has passed since the recorded time when the record is a number not in the future, and the full pause otherwise (no record, `pending`, anything else, an unreadable record, or a clock that went back); it SHALL then write `pending` and, after every read, the time. A record that cannot be written SHALL be removed, and when it cannot be removed either the run SHALL stop with exit 1. A pause that is cut short SHALL stop the run with exit 1. When it waited, it SHALL compare `fileproviderd`'s pid before the first read as well. Run outside the runner it keeps no record between runs. It SHALL note the pid of the current user's `fileproviderd` before the first read and compare it after every read and every pause; when it differs it SHALL read no further file, print `stopped=fileproviderd_restarted` before `downloaded=`, say on stderr that `fileproviderd` changed, and exit 2. When no `fileproviderd` pid can be read at the start, this check SHALL be skipped. When a read cannot be stopped after its time limit it SHALL read no further file, print `stopped=read_not_stopped` and exit 2. These two reasons SHALL take precedence over `timeouts` and `fast_failures`: a lower-ranked reason never replaces a higher one.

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

##### Example: a restart outranks fast failures

- **GIVEN** a Dropbox folder with four online-only files whose reads fail at once, a policy of `on`, and a `pgrep` stub whose answer changes after the third read
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 2, stdout contains `stopped=fileproviderd_restarted`, and three files are read


##### Example: a second run waits after the first run's last read

- **GIVEN** a Dropbox folder with `a.pdf` online-only and a policy of `on`, a first run started with `DROPBOX_FIX_PAUSE=2` and its runner run, then `b.pdf` online-only and a second run started with `DROPBOX_FIX_PAUSE=6`
- **WHEN** the second runner is run
- **THEN** both runs end with `exit_code` 0, `runs/last-read` holds a number after the first, the second run's `messages` say it is pausing since the last read of an earlier run, it takes at least one second, and `$TMPDIR` is empty

##### Example: a restart while waiting for the pause

- **GIVEN** a run created with `DROPBOX_FIX_PAUSE=2` for a Dropbox folder with `a.pdf` online-only, `runs/last-read` holding the current time, and a `pgrep` stub that answers 100 and then 200
- **WHEN** its runner is run
- **THEN** `exit_code` holds 2, `output` contains `stopped=fileproviderd_restarted`, and no file is read

##### Example: a pause with a leading zero

- **GIVEN** a run created with `DROPBOX_FIX_PAUSE=08` and `runs/last-read` holding a time seven seconds ago
- **WHEN** its runner is run
- **THEN** `exit_code` holds 0 and `messages` has no arithmetic error

##### Example: an unreadable record waits the full pause

- **GIVEN** a run created with `DROPBOX_FIX_PAUSE=1` and `runs/last-read` that is a folder
- **WHEN** its runner is run
- **THEN** `messages` say `pausing 1s since the last read of an earlier run`

##### Example: no record waits the whole pause

- **GIVEN** a run created with `DROPBOX_FIX_PAUSE=1` and no `runs/last-read`
- **WHEN** its runner is run
- **THEN** `messages` say `pausing 1s since the last read of an earlier run` and `exit_code` holds 0

##### Example: a record in the future waits the whole pause

- **GIVEN** a run created with `DROPBOX_FIX_PAUSE=1` and `runs/last-read` holding a time an hour from now
- **WHEN** its runner is run
- **THEN** `messages` say `pausing 1s since the last read of an earlier run`

##### Example: a record that cannot be written is removed

- **GIVEN** a run, `runs/last-read` holding the current time, and a folder named `last-read.tmp` in the runs folder
- **WHEN** its runner is run
- **THEN** `messages` say the time of the reads could not be recorded, and `runs/last-read` no longer exists

---
### Requirement: a scan that cannot read every file stops download

When the scan is incomplete as `local-status` defines it (the listing fails, sorting fails, a list file cannot be written or read, or a file's flags cannot be read), `download` and `download-via-terminal` SHALL read no file, SHALL NOT call `osascript`, SHALL print the number of errors on stderr, and SHALL exit 7. The check SHALL run before the `online_only=0` check, so a partial scan is never reported as nothing to download. During `download`, a file whose flags cannot be read after its read SHALL be counted as still online-only, and when a list of files being downloaded cannot be written or read in full (the list cannot be opened, the number of entries read differs from the number counted, or its last entry has no NUL), or a line of the result cannot be written, it SHALL print no summary, say so on stderr and exit 1. The result SHALL be built and checked before any of it is printed.

#### Scenario: a folder that cannot be listed

- **WHEN** `download` runs on a folder with a subfolder that cannot be listed
- **THEN** it reads nothing and exits 7

##### Example: unreadable subfolder stops download

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and a subfolder that cannot be listed
- **WHEN** `dropbox-fix.sh download <folder>` and `dropbox-fix.sh download-via-terminal <folder>` run
- **THEN** both exit with 7, no file is read, and the stubbed `osascript` records no Terminal call

##### Example: sorting fails

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and a `sort` that exits 1
- **WHEN** `dropbox-fix.sh local-status <folder>` and `dropbox-fix.sh download <folder>` run
- **THEN** local-status prints `scan_errors=1` and download exits 7

##### Example: a list entry without its NUL is a scan error

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and a `sort` that appends an entry without a NUL
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout contains a `scan_errors=` line with a value above 0
