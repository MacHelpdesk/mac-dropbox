## MODIFIED Requirements

### Requirement: terminal-result reports a run by its id

`dropbox-fix.sh terminal-result RUN_ID [SECONDS]` SHALL print the usage text and exit 64 when RUN_ID is not 8 ASCII letters or digits, or when a given SECONDS is not 1 to 5 digits (SECONDS defaults to 0 only when omitted). Without a verified tool it SHALL exit 10; otherwise `dropbox-run result` SHALL locate the run through the runs folder checked by descriptor exactly as for `download-via-terminal` (the levels on the way included) without creating any folder or changing any mode (no runs folder means exit 1), and SHALL exit 1 without removing anything when the run folder does not meet the contract (a symbolic link, not owned by the current user, not mode 700, or any ACL entry), or lacks a regular, non-link marker file. It SHALL set an ignored SIGINT, SIGTERM or SIGHUP back to its default and block the three from its start; it SHALL wait at most SECONDS seconds for `exit_code`, stopping early when the run is cancelled and looking for a signal at least every 100 ms, and a signal SHALL end it with 128 plus the signal number, nothing printed and the run untouched; when the run folder disappears while it waits it SHALL say so on stderr and exit 1. Without `exit_code` it SHALL print `started=yes` when `claim` points to `runner` (followed by `interrupted=yes` when `pid` holds 1 to 10 digits that are a process id above 0 and name a process that no longer exists, with a note on stderr that the lock is released when the reads it started end), otherwise `started=no` (and `cancelled=yes` when `claim` points to `cancel`), then `finished=no`, and exit 0. When the runner's process no longer exists it SHALL look for `exit_code` once more before it reports anything: a runner publishes its status and then ends, and a run that has its status is reported as finished, never as interrupted. Every lookup of a name SHALL tell three results apart, found, absent (only "no such file") and failed: when `exit_code`, the run folder while waiting, `claim` (its lookup or the reading of the link), `output` or `messages` cannot be looked up for any other reason, it SHALL say on stderr which one cannot be checked, keep the run and exit 1, and never take the name as absent; a claim that cannot be read is not reported as `started=no`. With `exit_code` it SHALL exit 1 and keep the folder when `exit_code` is a symbolic link, not a regular file, unreadable, or not one or more digits optionally followed by newlines (the digits are printed as they are written and never used as a number, so neither their count nor the size of the file has a limit), or when `output` or `messages` exists but is not a regular file or cannot be read, or `output` is missing (neither file has a size limit); it SHALL read `exit_code`, `output` and `messages` to their end while holding the run lock, the lock under which a run is removed, so that another `terminal-result` of the same run cannot remove one of them between two of these reads; when the lock cannot be taken, or `exit_code` is gone once it is held (another result read and removed the run meanwhile), it SHALL say so on stderr, print nothing and exit 1. The looks that decide whether the run has finished are under the same lock: `exit_code` and `claim` SHALL be looked at together while holding the run lock, and the run folder SHALL then be checked to be still in the runs folder; when it is gone (another `terminal-result` or a `terminal-cancel` removed the run while this one waited for the lock) it SHALL say on stderr that the run was removed by another result or a cancel while this one was reading it, print nothing and exit 1, so a run that is being removed is never reported as unfinished. When the lock cannot be taken for these looks it SHALL say so, print nothing and exit 1. It SHALL then write the pieces one after another without joining them into one copy (so a large result is held in memory once; the stop reason is found by walking the output once without a list of its lines, and its value is compared as bytes with the four known reasons, never decoded, whatever its length), printing `started=yes`, `finished=yes`, `exit_code=<n>`, `stopped=<reason>` when a line of `output` starts with `stopped=` (the first such line; the reason as written when it is `timeouts`, `fast_failures`, `fileproviderd_restarted` or `read_not_stopped`, otherwise `unknown`, an empty value included), the line `--- download output ---`, the content of `output` unchanged, a newline when the output is not empty and does not end with one, the line `--- download messages ---`, the content of `messages` unchanged, then, only when every one of these writes succeeded, remove the run as `terminal-cancel` does (under the run lock, looking at everything before removing anything), and exit 0; when the run lock cannot be taken for the removal, or the removal removes nothing or leaves something, the result has been printed all the same, stderr says what was left and the exit code is 0. The run can then be read again by its id when nothing was removed, and when the removal failed before the three result files, which are removed after everything else of the run; when it fails at one of the three result files (`messages`, then `output`, then `exit_code`), stderr names the file and reading the same result again is not promised; when a write fails it SHALL say so on stderr, keep the run and exit 1. It SHALL write no file outside the run folder while doing so.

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
- **THEN** stdout contains `finished=yes`, `exit_code=2`, `--- download output ---` and `still_online_only=1`, the folder no longer exists, the exit code is 0, and `$TMPDIR` holds no new file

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
- **THEN** the exit code is 0, stdout contains `started=yes`, `interrupted=yes` and `finished=no`, and stderr does not contain `rm`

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

##### Example: a result whose run cannot be removed can be read again

- **GIVEN** a finished run with `claim` pointing to `runner`, `exit_code` 0, an `output`, `messages`, and a file that is not the run's
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs twice
- **THEN** both exit 0 and print the same result, stderr of the first says nothing of the run was removed, and the run folder still holds `claim`, `exit_code`, the marker, `messages`, `output` and the other file

##### Example: a link where a file of the run belongs is not removed

- **GIVEN** a finished run whose `path` is a symbolic link to a file elsewhere
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** the exit code is 0, stdout contains `finished=yes`, the link is still there, and so are the marker and `exit_code`

##### Example: an exit status of any length is reported

- **GIVEN** finished runs whose `exit_code` holds `123456`, and 100 digits; and a started run whose `pid` holds `99999999999`
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs on each
- **THEN** the first two exit 0 and print `exit_code=` with the digits as written, and the third prints `finished=no` without `interrupted=yes`

##### Example: a large result is printed byte for byte

- **GIVEN** a finished run with `exit_code` 2, an `output` of about 3 MB that does not end with a newline and holds `stopped=timeouts` in the middle of a line, and `messages` of about 2 MB
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** the exit code is 0, stdout is exactly the three status lines (no `stopped=` line), the output separator, the output, a newline, the messages separator and the messages, and the run folder is removed

##### Example: a name that cannot be looked up is not absent

- **GIVEN** a run folder, a name that does not exist in it, a name that does, and a name longer than the file system allows
- **WHEN** `DropboxRunCore` looks each up
- **THEN** the first is absent, the second is found, and the third is failed, not absent

##### Example: an interrupt ends a wait for a result

- **GIVEN** a run folder with the marker and `claim` pointing to `runner`, and `dropbox-fix.sh terminal-result <id> 30` started in the background of a shell without job control (which starts it with SIGINT ignored)
- **WHEN** it receives SIGINT, SIGTERM or SIGHUP a second and a half later
- **THEN** it ends within a few seconds with exit code 130, 143 or 129, prints nothing, and the run is still there

##### Example: the result is removed last

- **GIVEN** a finished run with `claim` pointing to `runner`, a `path` file, and a `work` folder of mode 500 that holds a file; and another finished run whose `path` file carries an ACL entry that denies deleting it
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs twice on each, and a third time on the first after `work` is made mode 700
- **THEN** every call exits 0 and prints the same result; after the first call the run still holds `claim`, `exit_code`, the marker, `messages` and `output` (with `work`, or with `path`), and stderr says the result, claim and marker are kept; the third call removes the run

##### Example: a runs folder that forbids removal keeps the whole run

- **GIVEN** a finished run in a runs folder that carries the user append-only flag
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs twice
- **THEN** both exit 0 and print the same result, stderr of the first says nothing of the run was removed, and the run still holds `claim`, `exit_code`, the marker, `messages` and `output`

##### Example: a finished run is read under the run lock

- **GIVEN** a finished run, and a process that holds `flock` on the run folder for three seconds, then removes the whole run folder and lets go a second later
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs while the lock is held; and, twenty times, two `terminal-result <id>` run at the same moment on a fresh finished run
- **THEN** the first prints nothing while the lock is held, then exits 1 with nothing on stdout and stderr saying the run was removed by another result; and it never prints `finished=no`; of each pair at least one prints `finished=yes`, every one that exits 0 printed the exit code and the messages, and every other one exits 1 and printed nothing

##### Example: a claim that cannot be read is not a claim of another kind

- **GIVEN** a run folder without `claim`, with `claim` pointing to `runner`, and a descriptor that is not open
- **WHEN** `DropboxRunCore` reads the claim through each
- **THEN** the first is no claim, the second is runner, and the third is unknown (which the plain reading reports as another kind, and `result` as exit 1)

##### Example: an exit status of 5000 digits

- **GIVEN** a finished run whose `exit_code` holds 5000 digits, and another whose `output` starts with a `stopped=` line whose value is about 3 MB long
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs on each
- **THEN** the first exits 0 and prints the 5000 digits as written; the second exits 0, prints `stopped=unknown` before the output, and the output follows unchanged

##### Example: a stop reason of any length is compared as bytes

- **GIVEN** an output whose first line is `stopped=` followed by 8 MB of one letter, one whose value is a known reason followed by one more letter, one whose value is not valid UTF-8, and outputs holding each of the four known reasons
- **WHEN** `DropboxRunCore` looks for the stop reason
- **THEN** the first three are `unknown` and each of the others is the reason as written

### Requirement: the Terminal route uses a verified dropbox-run tool or none

`dropbox-fix.sh` SHALL find the `dropbox-run` tool for `download-via-terminal`, `terminal-result` and `terminal-cancel` in this order and nowhere else: `DROPBOX_FIX_TOOL` when it is set (an absolute path to an executable regular file; set but empty, or not absolute, is no tool; it is the development and test seam and, like `$HOME`, comes from the same user, who is trusted); otherwise the pin file `plugin/data/dropbox-run.pin`, which holds exactly the two lines `version=<1 to 3 dot-separated numbers>` and `sha256=<64 lowercase hex digits>`, together with `~/.local/share/mac-dropbox/bin/dropbox-run-<version>`, a regular file that is not a symbolic link. The installed file SHALL NOT be run where it lies: `dropbox-fix.sh` SHALL read it once into a new folder made with `mktemp -d` as `~/.local/share/mac-dropbox/tool.XXXXXX` (mode 700, owned by the current user), next to the installed file and not under `$TMPDIR` (the folders on the way to it are the ones the installed file already depends on, so a `$TMPDIR` that another account can write to has no say in which file is started after the check), reading at most one byte more than 64 MiB and stopping the read after 20 seconds, take the SHA-256 of that copy with `/usr/bin/shasum` (by its full path, not through `PATH`), and run the copy only when it equals the pinned one. Before the copy is made, every ACL entry of the new folder SHALL be removed (an entry inherited from the install folder could let another account add or take away a file in it after the check), and the folder SHALL be the current user's, not a symbolic link, and empty; the copy SHALL be created as a new file (noclobber). The process that reads the installed file SHALL be known to the exit cleanup, which kills it, so that a wrapper that ends while the read is blocked takes the read with it; after the time limit the read is killed and not waited for; a copy larger than 64 MiB, a read that does not end in time, or a path that is not a regular file SHALL be refused with exit 10 and the copy removed (the type check and the read are two lookups of the path, not one descriptor: a file swapped in between is caught by the SHA-256, and the time limit keeps a FIFO from hanging the read); the copy and its folder SHALL be removed when the subcommand ends, whatever its outcome: by the wrapper as long as the tool has not been started, and by the tool itself once it runs (the wrapper names the folder in `DROPBOX_FIX_TOOL_COPY_DIR`; the tool removes it only when its last component starts with `tool.`, it is the folder of the tool's own executable and it belongs to the current user, and leaves anything else alone). A tool ended by SIGKILL leaves the folder behind, and nothing clears it later. When the pinned tool is installed but its checked copy cannot be prepared, the subcommand SHALL exit 1, not 10, and SHALL say on stderr that the tool is installed, that nothing was run, and that this is not a case for `install-tool` or for the Finder route; these are exactly six cases: the private folder cannot be created; the folder that was created cannot be made the current user's alone (its ACL cannot be removed, it is not the current user's, it is a symbolic link, or it is not empty); the installed file cannot be read into the copy; the size of the copy cannot be read; the SHA-256 of the copy cannot be taken; the copy cannot be made mode 500. A size or a digest that could not be taken is not a size that is too large or a digest that differs: only what was measured is exit 10. Every exit 10 SHALL name the next step on stderr. For `download-via-terminal`: `install-tool` or the Finder route when the pinned tool is not installed, is not a regular file, is larger than the limit or does not match the pin, and the Finder route alone when there is no pin or `DROPBOX_FIX_TOOL` is not usable. For `terminal-result` and `terminal-cancel`, which have a run id, the Finder route SHALL NOT be named: the message SHALL say that this run cannot be read or cancelled without the tool, that it may still start or be reading, and not to download the same files in Finder, and SHALL end with `Run install-tool, then ask again` in the first group of cases and with `Report this message` in the second. The trust of the installed file is the trust of the plugin's own scripts, as the maintainer decided on 2026-12-06: both live in folders of the current user, and neither has the folders on the way to it checked level by level. An install folder that another account can write to (mode 0777, for example) is therefore outside what is guarded, as a plugin folder with that mode is: the checked copy is made in it, and nothing here claims to protect that setting. The checked copy makes sure that only bytes matching the pin ever run; what it does not check (the install folder itself and the single read of the installed file before the copy exists) has the same trust as the plugin. The wrappers SHALL replace themselves with the tool (`exec`), so that the tool has the wrapper's process id, a SIGINT, SIGTERM or SIGHUP sent to the wrapper is received by the tool itself, and the tool's exit status is the subcommand's; nothing is passed on and nothing is waited for (a shell that stays to pass signals on cannot tell when its child has become the tool: bash 3.2 does not hold signals back across a fork, and a signal sent right after it was measured to be lost more often than not). Until the `exec` the wrapper SHALL keep its own traps and the exit cleanup of the private copy: a signal that arrives before the tool is started ends the wrapper with 128 plus the signal number, the tool is not started and the copy is removed. `launch`, `result` and `cancel` set an ignored SIGINT, SIGTERM or SIGHUP back to its default, so a signal the wrapper was started ignoring (as SIGINT is for a command that a shell runs in the background) reaches the tool as well. When no tool is found these subcommands SHALL say why on stderr and exit 10 without creating, changing or removing anything outside that private folder; the pin file is written by the release step and is absent until a release. `dropbox-fix.sh install-tool` SHALL exit 10 without a pin file; otherwise it SHALL download the Release asset `dropbox-run` of tag `v<version>` of MacHelpdesk/mac-dropbox with `curl` (given `--max-time 300`, run in the background and waited for, so that a signal to the wrapper is handled at once and the exit cleanup stops `curl`) into a temporary file in that bin folder (created with mode 700); it SHALL exit 1 before creating anything when the path of the destination holds a line break (`installed=<path>` is one line), and exit 1 saying so when the SHA-256 of the download cannot be taken; and only when its SHA-256 equals the pinned one and nothing other than a regular file is at the destination SHALL it make it mode 755 and rename it to `dropbox-run-<version>` with `rename(2)` (called through `/usr/bin/osascript`, not `mv`: something that becomes a folder at the destination after that check makes the rename fail instead of taking the file in), print `installed=<path>` and exit 0; otherwise it SHALL exit 1. The temporary file SHALL be removed on every way out other than a completed rename, a signal during the download included.

#### Scenario: no tool means no Terminal

- **WHEN** neither `DROPBOX_FIX_TOOL` nor a pinned, matching binary exists
- **THEN** the Terminal subcommands exit 10 and change nothing

##### Example: no pin, exit 10

- **GIVEN** a copy of the plugin without `data/dropbox-run.pin`, `DROPBOX_FIX_TOOL` unset, and a Dropbox folder with one online-only file
- **WHEN** `download-via-terminal <folder>`, `terminal-result abcd1234` and `install-tool` run
- **THEN** each exits 10, the stubbed `osascript` records no call, and `~/.local` does not exist

##### Example: a binary that does not match the pin is not used

- **GIVEN** a pin file naming version `1.0.0` and the SHA-256 of `good`, and `~/.local/share/mac-dropbox/bin/dropbox-run-1.0.0` holding other bytes
- **WHEN** `download-via-terminal <folder>` runs
- **THEN** the exit code is 10 and stderr says the installed tool does not match

##### Example: the installed tool runs only as a checked copy

- **GIVEN** a pin naming the SHA-256 of the built tool, the tool installed with mode 600, and a Dropbox folder whose files are all local
- **WHEN** `download-via-terminal <folder>` runs, and again after one byte is appended to the installed file
- **THEN** the first exits 0 with `online_only=0` (the copy ran, although the installed file is not executable), the second exits 10 and says the tool does not match, and no private copy (`tool.XXXXXX`) is left under `~/.local/share/mac-dropbox` after either

##### Example: install-tool checks the download

- **GIVEN** a pin file naming the SHA-256 of `good`, and a `curl` stub that writes `bad`
- **WHEN** `dropbox-fix.sh install-tool` runs, and again with a `curl` stub that writes `good`
- **THEN** the first exits 1 and leaves no file in the bin folder, and the second exits 0, prints `installed=`, and leaves a mode-755 `dropbox-run-1.0.0` holding `good`

##### Example: a FIFO or an oversized file at the install path

- **GIVEN** a pin naming the SHA-256 of the built tool, and at the install path first a FIFO, then a file of 64 MiB plus 10 bytes
- **WHEN** `download-via-terminal <folder>` runs for each
- **THEN** both exit 10 within a few seconds, the second says the file is larger than the limit, no private copy is left under `~/.local/share/mac-dropbox`, and the stubbed `osascript` records no call

##### Example: the checked copy is made next to the installed file

- **GIVEN** a pin naming the SHA-256 of the built tool, that tool installed, `TMPDIR` set to an empty folder, a Dropbox folder with one online-only file, and a `find` that records, while the scan runs, what `$TMPDIR` holds and which `tool.*` folders `~/.local/share/mac-dropbox` holds with their modes
- **WHEN** `download-via-terminal <folder>` runs
- **THEN** the exit code is 0 with a `run_id=`, the recording shows nothing in `$TMPDIR` and exactly one folder `~/.local/share/mac-dropbox/tool.XXXXXX` of mode 700, and afterwards neither place holds anything of it

##### Example: an installed tool that cannot be prepared is exit 1

- **GIVEN** a pin naming the SHA-256 of the built tool and that tool installed; first `~/.local/share/mac-dropbox` with mode 555, then the installed file with mode 000, then the installed file removed, then holding other bytes; and, with the tool installed again, a sandbox profile that forbids starting `/usr/bin/shasum`, then one that forbids `/usr/bin/stat`
- **WHEN** `download-via-terminal <folder>`, `terminal-result abcd1234` and `terminal-cancel abcd1234` run for the first, `download-via-terminal <folder>` for the next three, `terminal-cancel abcd1234` under each profile, and `install-tool` (with a `curl` stub that writes the pinned bytes) under the profile that forbids `/usr/bin/shasum`
- **THEN** the first three and the second exit 1 with nothing on stdout and stderr saying the tool is installed and that this is not a case for install-tool or for the Finder route; the third and fourth exit 10 and name `install-tool`; the stubbed `osascript` records no Terminal call; under the profiles `terminal-cancel` exits 1, says that the SHA-256, or the size, of the checked copy could not be taken and that this is not a case for install-tool or for the Finder route, and leaves no private copy; `install-tool` exits 1, says the SHA-256 of the download could not be taken, prints nothing and leaves the bin folder empty; where the sandbox cannot be used these cases are skipped

##### Example: install-tool leaves one regular file and no download

- **GIVEN** a pin file naming the SHA-256 of `good`, and a `curl` stub that writes `good`
- **WHEN** `dropbox-fix.sh install-tool` runs, and again after the installed file was overwritten with other bytes
- **THEN** both exit 0, the first prints `installed=<bin folder>/dropbox-run-1.0.0`, the destination is a regular file holding `good`, and the bin folder holds nothing else

##### Example: a folder that appears at the destination after the check

- **GIVEN** a pin file naming the SHA-256 of `good`, a `curl` stub that writes `good`, and a `BASH_ENV` file whose DEBUG trap makes a folder at the destination right before the download is made executable
- **WHEN** `dropbox-fix.sh install-tool` runs
- **THEN** the exit code is 1, no `installed=` line is printed, stderr says it could not install, the folder at the destination is empty, and the bin folder holds nothing else

##### Example: install-tool interrupted during the download

- **GIVEN** a pin file naming the SHA-256 of `good`, and a `curl` stub that writes part of the file, records its path, its pid and its `--max-time` value, and then sleeps for 60 seconds
- **WHEN** `dropbox-fix.sh install-tool` runs and receives SIGTERM while `curl` runs
- **THEN** it ends within 3 seconds with exit code 143, nothing is printed, the bin folder is empty, the `curl` stub is no longer running, and `--max-time` was 300

##### Example: the wrapper becomes the tool

- **GIVEN** `DROPBOX_FIX_TOOL` naming a script that records its pid, its arguments and the SIGTERM or SIGHUP it gets, and exits 7 or 8
- **WHEN** `dropbox-fix.sh terminal-cancel abcd1234` is started in the background and its pid receives SIGTERM, or SIGHUP, once the script has recorded its pid
- **THEN** the pid the script recorded is the pid of the started `dropbox-fix.sh`, its arguments are `cancel abcd1234`, the exit status is 7 for SIGTERM and 8 for SIGHUP, the script recorded that signal, and no process of it is left

##### Example: the tool removes its own checked copy

- **GIVEN** a pin naming the SHA-256 of the built tool, that tool installed, and a run folder with `claim` pointing to `runner`
- **WHEN** `terminal-result <id> 30` runs and receives SIGTERM while it waits; then `terminal-result <id>` runs to its end; then again with `DROPBOX_FIX_TOOL_COPY_DIR` naming another `tool.` folder that holds a file `dropbox-run`
- **THEN** while the first waits, the command line of its pid is `<...>/.local/share/mac-dropbox/tool.XXXXXX/dropbox-run result <id> 30` and exactly one such folder exists; it exits 143 and the folder is gone; the second exits 0 and leaves no such folder; the installed file is unchanged; and the other folder and its file are left alone

##### Example: a signal before the tool is started starts nothing

- **GIVEN** an installed "tool" that is a script recording that it ran, pinned by its own SHA-256, and a `BASH_ENV` file whose DEBUG trap sends SIGTERM to the wrapper right before one command of `run_tool`: its first, or the `exec`
- **WHEN** `dropbox-fix.sh terminal-cancel abcd1234` runs with each of the two, and once more without the trap
- **THEN** with the trap the exit code is 143, the script did not run and no `tool.XXXXXX` folder is left; without it the script ran

##### Example: the copy folder carries no inherited ACL

- **GIVEN** an install folder `~/.local/share/mac-dropbox` with an ACL entry that lets everyone add and delete files and that new folders inherit (a folder made there by hand shows it), and an installed "tool" that is a script, pinned by its own SHA-256, recording the long listing and the content of the folder it runs from
- **WHEN** `dropbox-fix.sh terminal-cancel abcd1234` runs
- **THEN** the recorded listing shows mode `drwx------` without an ACL mark and no ACL entry, and the folder held `dropbox-run` and nothing else; where the volume takes no ACLs the test is skipped

##### Example: the read of the installed file ends with the wrapper

- **GIVEN** a pin naming the SHA-256 of the built tool, that tool installed, and a `BASH_ENV` file whose DEBUG trap replaces the installed file with a FIFO right before the read starts, after the check that it is a regular file
- **WHEN** `download-via-terminal <folder>` runs and receives SIGTERM once the read is blocked; and runs again, left alone
- **THEN** the first ends within 3 seconds with exit code 143; the second ends after about 20 seconds with exit code 10 and says the read did not finish; and after either no `head` reading the installed path is left, no `tool.XXXXXX` folder is left, and the stubbed `osascript` records no Terminal call

##### Example: a home folder whose path holds a line break

- **GIVEN** a pin file, a home folder whose name holds a line break, and a `curl` stub that records its calls
- **WHEN** `dropbox-fix.sh install-tool` runs
- **THEN** the exit code is 1, nothing is printed, stderr says the path holds a line break, `curl` was not called, and nothing was created under that home folder

##### Example: without the tool a run is not sent to Finder

- **GIVEN** a copy of the plugin and a Dropbox folder with one online-only file; first no pin file, then a pin with nothing installed, then the installed file holding other bytes; and `DROPBOX_FIX_TOOL` set to a relative name
- **WHEN** `terminal-result abcd1234`, `terminal-cancel abcd1234` and `download-via-terminal <folder>` run for each
- **THEN** every one exits 10; stderr of the first two says not to download the same files in Finder, does not name the Finder route, and ends with `Report this message` without a pin or with the unusable `DROPBOX_FIX_TOOL` and with `Run install-tool, then ask again` otherwise; stderr of `download-via-terminal` ends with `use the Finder route` (after `run install-tool, or` in the last two of the three states) and says nothing about a run; and the stubbed `osascript` records no Terminal call
