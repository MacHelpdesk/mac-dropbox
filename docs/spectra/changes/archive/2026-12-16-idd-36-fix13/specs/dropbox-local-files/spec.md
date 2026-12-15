## MODIFIED Requirements

### Requirement: the Terminal runner claims the run and checks what it runs

`dropbox-run run RUNFOLDER` is what Terminal runs. It SHALL open RUNFOLDER and its parent by descriptor (`O_DIRECTORY`, `O_NOFOLLOW`) and check the contract on both: owned by the current user, whole mode exactly 0700, no ACL entry; otherwise it SHALL exit 8 without writing anything. Holding `flock` on the run folder itself (the run lock, which `terminal-cancel`, `terminal-result` and `download-via-terminal` also hold while they claim or remove a run), it SHALL check that the marker file is still there, then create the symbolic link `claim` pointing to `runner` with `symlinkat`, read it back exactly, and record its process id in `pid` (a new file: one that is already there is not written to) before it writes anything else; when the claim is made but `pid` cannot be written it SHALL settle this before it lets go of the run lock, so that nobody sees a claim without a process id while it is being settled: it SHALL publish the refusal (`output` holding `the runner did not start the download: could not record the runner's process id`, an empty `messages`, and `exit_code` holding 8), or, when one of these cannot be written, remove what it wrote of them (only the files this attempt created: whatever was already in the run folder, under these names or under `pid.tmp` and `exit_code.tmp`, is left as it was) and take its claim back, so that the run is as it was before the runner came and `terminal-cancel` can cancel it; either way it exits 8 and reads no file; when the marker is gone, `claim` already exists in any form, or the link read back is not exactly `runner`, it SHALL exit 0 without writing or reading anything. When the run lock cannot be taken, for any reason other than an interrupted call, it SHALL claim nothing, write nothing, read no file, say so on stderr and exit 8: nothing that belongs under the run lock is done without it. It SHALL then take the lock: open `../lock` (`O_NOFOLLOW`, created mode 600 when missing, a regular file of the current user) and `flock` it without waiting, trying five times 200 ms apart; when it stays held it SHALL refuse with `9`; when `lock` cannot be opened or is not such a file it SHALL refuse with `8`. With the lock it SHALL write `<run id> <pid>` into the lock file and cut the file to that length; when that fails it SHALL refuse with `8`. It SHALL then check that `path` holds exactly one non-empty path whose only NUL is its last byte and that `pause` is exactly one line of 1 to 5 digits; otherwise it SHALL refuse with `8`. To refuse, it SHALL, while holding the run lock and only as new files, create `output` holding the line `the runner did not start the download: <reason>` and an empty `messages`, and only when both were written SHALL it publish the code as `exit_code`; when they or the code cannot be written it SHALL publish nothing, give the run back and exit with the code. To give the run back, it SHALL remove, while holding the run lock, the files this attempt created, `pid` and `claim`, so that the run is as it was before it was claimed and `terminal-cancel` can cancel it. The same holds when `output` or `messages` cannot be created, and when the download cannot be started: `8` is published only when its reason was written to `output`. Before opening anything it SHALL fill a closed standard descriptor with `/dev/null` opened read-only. Otherwise it SHALL create `output` and `messages`, then start `/bin/bash ./dropbox-fix.sh download <path>` in the run folder with `posix_spawn`: in a new process group, with an empty signal mask and default dispositions, standard input from `/dev/null`, standard output to `output`, standard error to `messages` (so no file name reaches the Terminal window), the descriptor of the lock inherited as descriptor 9 (a number the download script does not use) and no other descriptor beyond the three standard ones, every spawn setting checked (a setting that fails stops the start), and the environment with `DROPBOX_FIX_RUN_DIR` set to the run folder, `DROPBOX_FIX_PAUSE` to the pause and `DROPBOX_FIX_TOOL` to the run's copy of `dropbox-run`. While the download runs it SHALL block SIGINT, SIGTERM and SIGHUP and forward each one it receives to the download's process group. When the download ends it SHALL publish its status (128 plus the signal number when it was killed by a signal) as `exit_code`, by writing `exit_code.tmp` and renaming it only when the write succeeded, and exit with that status. It SHALL NOT release the lock on behalf of the processes it started: the lock is released when the runner and every process holding the inherited descriptor have ended.

#### Scenario: a finished run

- **WHEN** `dropbox-run run` runs to the end
- **THEN** `claim` points to `runner` and `output` and `exit_code` exist in its folder

##### Example: runner records the download

- **GIVEN** a run created by `download-via-terminal` for a Dropbox folder with `a.pdf` online-only, a policy of `on`, and reading a file clearing its `dataless` flag
- **WHEN** `<tool> run <run folder>` runs
- **THEN** `claim` points to `runner`, `exit_code` holds `0`, `output` contains `downloaded=1`, and `a.pdf` is read once

##### Example: runner does nothing after a cancel

- **GIVEN** a run created by `download-via-terminal` whose `claim` already points to `cancel`
- **WHEN** `<tool> run <run folder>` runs
- **THEN** the exit code is 0, no file is read, and no `pid` or `exit_code` is written

##### Example: the run keeps its copy when the plugin changes

- **GIVEN** a run created by a copy of the plugin's scripts folder for a Dropbox folder with `a.pdf` online-only and a policy of `on`, after which that `dropbox-fix.sh` is overwritten with a line that does not parse
- **WHEN** `<tool> run <run folder>` runs
- **THEN** `exit_code` holds `0` and `output` contains `downloaded=1`

##### Example: the runner does nothing when the claim is a folder

- **GIVEN** a run created by `download-via-terminal` with a folder named `claim` in it
- **WHEN** `<tool> run <run folder>` runs
- **THEN** the exit code is 0 and no file is read

##### Example: runner refuses bad hand-off files

- **GIVEN** runs created by `download-via-terminal` whose `path` has a second NUL-terminated path appended, whose `path` is a single NUL, and whose `pause` holds `180` followed by a second line
- **WHEN** `<tool> run <run folder>` runs on each
- **THEN** each `exit_code` holds `8`, each `output` says which file is wrong, and no file is read

##### Example: the runner keeps messages apart from the output

- **GIVEN** a run created by `download-via-terminal` for a Dropbox folder with `a.pdf` online-only and a policy of `on`
- **WHEN** `<tool> run <run folder>` runs and then `terminal-result` reads the run
- **THEN** `messages` contains `pass 1, file 1/1`, `output` does not, and the result contains `--- download messages ---`

##### Example: runner writes nothing in a folder outside the contract

- **GIVEN** a run created by `download-via-terminal` whose folder was changed to mode 755
- **WHEN** `<tool> run <run folder>` runs
- **THEN** the exit status is 8, no `exit_code`, `claim` or `pid` is written, and no file is read

##### Example: the runner refuses while another holds the lock

- **GIVEN** a run created by `download-via-terminal` and a process holding `flock` on `runs/lock`
- **WHEN** `<tool> run <run folder>` runs
- **THEN** `exit_code` holds `9`, `output` names another Terminal download, and no file is read

##### Example: a read left behind keeps the lock

- **GIVEN** a run for a Dropbox folder with `a.pdf` online-only and a policy of `on`, and a `dd` stub that sleeps until a marker file appears
- **WHEN** `<tool> run <run folder>` is started; once the `dd` stub has recorded its own pid and its parent's, and the listing of the download's process group has been seen to hold the read, the runner, the download's shell and every other process of the download's process group that is neither the read nor a child of the read are killed with SIGKILL; a second run is launched once those are gone and the read is still running; the marker is created; and a third run is launched after `dd` ended
- **THEN** the second launch exits 9 while the read is still running and without a Terminal call, and the third exits 0 once the read has ended

##### Example: an interrupt reaches the download

- **GIVEN** a run for a Dropbox folder with `a.pdf` online-only, a policy of `on`, and a `dd` stub that sleeps for 30 seconds
- **WHEN** `<tool> run <run folder>` is started and receives SIGINT once `dd` has started
- **THEN** it ends within 10 seconds, `exit_code` holds a number other than 0, and no `dd` stub is still running

##### Example: a run lock that cannot be taken runs nothing

- **GIVEN** a run with its marker, and a handle of that run whose folder descriptor is not open, so that `flock` on it fails with an error other than an interrupted call
- **WHEN** `DropboxRunCore` runs a body under the run lock of that handle, and cancels the run through it
- **THEN** the body does not run, both report that the lock was not taken, and the run still has its marker and no `claim`

##### Example: a claimed run whose pid cannot be written is refused

- **GIVEN** a run created by `download-via-terminal` with a folder named `pid` in it
- **WHEN** `<tool> run <run folder>` runs, and then `terminal-result` reads the run
- **THEN** the runner exits 8, `exit_code` holds `8`, `output` says the runner's process id could not be recorded, no file is read, and the result reports `finished=yes` with `exit_code=8`

##### Example: a runner that can write neither its pid nor a refusal takes its claim back

- **GIVEN** a run created by `download-via-terminal` with folders named `pid` and `output` in it
- **WHEN** `<tool> run <run folder>` runs, then `terminal-result <id>`, then `terminal-cancel <id>`
- **THEN** the runner exits 8 and reads no file, the run has no `claim`, no `exit_code` and no `messages`; `terminal-result` exits 0 with `started=no` and `finished=no`; and `terminal-cancel` exits 0 and prints `cancelled=yes`

##### Example: the runner takes back only what it made

- **GIVEN** a run created by `download-via-terminal` with a folder named `pid` in it, and files `output` and `messages` that were already there, each holding a line of its own
- **WHEN** `<tool> run <run folder>` runs
- **THEN** the exit status is 8, `output` and `messages` hold what they held, the run has no `claim` and no `exit_code`, and no file is read; with folders named `pid` and `exit_code` and files `pid.tmp` and `exit_code.tmp` already there instead, both files hold what they held and the run has no `claim`, `output` or `messages`

##### Example: a refusal touches nothing that was there

- **GIVEN** a run whose `pause` is not a number, with a folder named `exit_code` and a file `exit_code.tmp` already there
- **WHEN** `<tool> run <run folder>` runs
- **THEN** it exits 8, `exit_code.tmp` holds what it held, and the run has no `claim`, `pid`, `output` or `messages`

##### Example: a runner that cannot open its files gives the run back

- **GIVEN** a run created by `download-via-terminal` with a file `messages` that was already there
- **WHEN** `<tool> run <run folder>` runs, then `terminal-result <id>` and `terminal-cancel <id>`
- **THEN** the runner exits 8, `messages` holds what it held, the run has no `claim`, `pid`, `output` or `exit_code`, and no file is read; `terminal-result` prints `started=no` and `finished=no`; and `terminal-cancel` prints `cancelled=yes` and leaves nothing

### Requirement: terminal-result reports a run by its id

`dropbox-fix.sh terminal-result RUN_ID [SECONDS]` SHALL print the usage text and exit 64 when RUN_ID is not 8 ASCII letters or digits, or when a given SECONDS is not 1 to 5 digits (SECONDS defaults to 0 only when omitted). When there is no tool to use it SHALL exit 10, and when the pinned tool is installed but its checked copy could not be prepared it SHALL exit 1; otherwise `dropbox-run result` SHALL locate the run through the runs folder checked by descriptor exactly as for `download-via-terminal` (the levels on the way included) without creating any folder or changing any mode (no runs folder means exit 1), and SHALL exit 1 without removing anything when the run folder does not meet the contract (a symbolic link, not owned by the current user, not mode 700, or any ACL entry), or lacks a regular, non-link marker file. It SHALL set an ignored SIGINT, SIGTERM or SIGHUP back to its default and block the three from its start; it SHALL wait at most SECONDS seconds for `exit_code`, stopping early when the run is cancelled and looking for a signal at least every 100 ms, and a signal SHALL end it with 128 plus the signal number, nothing printed and the run untouched (for a signal while it prints, see below); when the run folder disappears while it waits it SHALL say so on stderr and exit 1. Without `exit_code` it SHALL print `started=yes` when `claim` points to `runner` (followed by `interrupted=yes` when `pid` holds 1 to 10 digits that are a process id above 0 and name a process that no longer exists or belongs to another account, with a note on stderr that the lock is released when the reads it started end), otherwise `started=no` (and `cancelled=yes` when `claim` points to `cancel`), then `finished=no`, and exit 0. Whether the runner's process exists is judged from the content of `pid` as it was read under the lock in the last look, never from a read outside the lock. When that process no longer exists, or belongs to another account (the number was used again), it SHALL then look once more, under the run lock and in the same way as below, and report what that look finds: a runner publishes its status before it ends, so what is seen after it was gone is final. A run that has its status is reported as finished; a run whose folder is gone is exit 1 (removed by another result or a cancel); a run without a claim is reported as not started (the runner gave it back); only a run that still has the claim of its runner and no status is reported as interrupted. The two steps SHALL be in this order: in the other one a runner that finished between them would be reported as interrupted. When the process still exists, the report is what the last look found, also when another `terminal-result` removes the run after that look. Every lookup of a name SHALL tell three results apart, found, absent (only "no such file") and failed: when `exit_code`, the run folder, `claim` (its lookup or the reading of the link, for a run that has finished as well as for one that has not), `pid` of a run claimed by a runner, `output` or `messages` cannot be looked up for any other reason, it SHALL say on stderr which one cannot be checked, keep the run and exit 1, and never take the name as absent; a claim that cannot be read is not reported as `started=no`. With `exit_code` it SHALL exit 1 and keep the folder when `exit_code` is a symbolic link, not a regular file, unreadable, or not one or more digits optionally followed by newlines (the digits are printed as they are written and never used as a number, so neither their count nor the size of the file has a limit), or when `output` or `messages` exists but is not a regular file or cannot be read, or `output` is missing (neither file has a size limit); it SHALL read `exit_code`, `output` and `messages` to their end while holding the run lock, the lock under which a run is removed, so that another `terminal-result` of the same run cannot remove one of them between two of these reads; when the lock cannot be taken, or `exit_code` is gone once it is held (another result read and removed the run meanwhile), it SHALL say so on stderr, print nothing and exit 1. The looks that decide whether the run has finished are under the same lock: `exit_code`, `claim`, `pid` and the run folder's entry in the runs folder SHALL be looked at together while holding the run lock; when the folder is gone (another `terminal-result` or a `terminal-cancel` removed the run while this one waited for the lock) it SHALL say on stderr that the run was removed by another result or a cancel while this one was reading it, print nothing and exit 1, so a run that is being removed is never reported as unfinished or interrupted. An empty `pid` counts as none: `pid` is written under the run lock, so an empty one was left by a runner that was killed. A run whose `claim` points to `runner` and that has neither `pid` nor `exit_code` is not a run in progress (a runner writes its claim and its process id in one step under the run lock, and only a removal takes the process id away; what is left is a removal that stopped at the marker, or a runner that could write neither its process id nor a refusal and could not take its claim back either): it SHALL say on stderr that nothing is running the run and that `terminal-cancel` removes what is left, print nothing, not wait, and exit 1. Every time it takes the run lock (for these looks, for reading the result and for the removal) it SHALL try every 50 ms without blocking for at most 10 seconds, measured on a monotonic clock, looking for SIGINT, SIGTERM and SIGHUP between tries and once more right after a try that took the lock (a signal found then gives the lock back, nothing is done under it, and it counts as an interruption also when the 10 seconds have passed). While it prints, a result or a state with its note on stderr, SIGINT, SIGTERM and SIGHUP SHALL have their default action: one that is already waiting ends it before the first byte, and one that arrives later ends it at once, wherever it is in the printing, a write into a pipe that nobody reads included. The run is not touched before everything has been printed, so after such an end, when what was printed may be incomplete, it can be read again; the tool removes its private copy before it prints, because a process ended that way removes nothing. A try that takes the lock only after it has had to wait and after the 10 seconds have passed (the process was not run for a while) gives the lock back as well and counts as a lock that is still held. A signal found between the tries or after one ends it with 128 plus the signal number, nothing printed and the run untouched, with one exception: while it waits for the lock of the removal the result is already printed, so a signal there leaves the run to be read again and the exit code is 0. When the lock is still held after that time it SHALL say on stderr that the run is locked by another `terminal-result` or `terminal-cancel`, in a message whose last words are `; ask again`, change nothing and exit 1 (when this happens for the removal, the result is already printed: the exit code is 0 and the run is left to be read again). SECONDS bounds the waiting for a result only: time spent waiting for the run lock is not counted in it, so one call takes at most about SECONDS seconds plus up to 10 seconds for each time it takes the lock (at most four times in a call without SECONDS: for the look, for the look after the runner was gone, for the reading of the result, and for the removal; with SECONDS, once more for every look, one a second); how long the printing takes depends on the reader and has no limit; when the lock cannot be taken at all it SHALL say so, print nothing and exit 1. It SHALL then write the pieces one after another without joining them into one copy (so a large result is held in memory once; the stop reason is found by walking the output once without a list of its lines, and its value is compared as bytes with the four known reasons, never decoded, whatever its length), printing `started=yes`, `finished=yes`, `exit_code=<n>`, `stopped=<reason>` when a line of `output` starts with `stopped=` (the first such line; the reason as written when it is `timeouts`, `fast_failures`, `fileproviderd_restarted` or `read_not_stopped`, otherwise `unknown`, an empty value included), the line `--- download output ---`, the content of `output` unchanged, a newline when the output is not empty and does not end with one, the line `--- download messages ---`, the content of `messages` unchanged, then, only when every one of these writes succeeded, remove the run as `terminal-cancel` does (under the run lock, looking at everything before removing anything), and exit 0; when the run lock cannot be taken for the removal, or the removal removes nothing or leaves something, the result has been printed all the same, stderr says what was left and the exit code is 0. The run can then be read again by its id when nothing was removed, and when the removal failed before the three result files, which are removed after everything else of the run; when it fails at one of the three result files (`messages`, then `output`, then `exit_code`), stderr names the file and reading the same result again is not promised; when a write fails it SHALL say so on stderr, keep the run and exit 1. It SHALL write no file outside the run folder while doing so.

#### Scenario: polling a run

- **WHEN** `terminal-result` reads a run before and after the runner finishes
- **THEN** it first reports not finished, then reports the exit code and output and removes the run

##### Example: not started

- **GIVEN** a run folder with the marker file and no `claim`
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** stdout contains `started=no` and `finished=no`, the folder still exists, and the exit code is 0

##### Example: started, not finished

- **GIVEN** a run folder with the marker file, `claim` pointing to `runner`, `pid` naming a live process, and no `exit_code`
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

- **GIVEN** a run folder with the marker, `claim` pointing to `runner` and `pid` naming a live process, that is removed three seconds later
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

- **GIVEN** a run folder with the marker, `claim` pointing to `runner` and `pid` naming a live process, and `dropbox-fix.sh terminal-result <id> 30` started in the background of a shell without job control (which starts it with SIGINT ignored)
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

##### Example: a held run lock is waited for ten seconds and no longer

- **GIVEN** a run folder with the marker, `claim` pointing to `runner` and `pid` naming a live process, and another process that holds `flock` on the run folder
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs in the background and receives SIGTERM, SIGINT or SIGHUP a second later; then runs once more, left alone; and again after the other process has let go
- **THEN** each of the first three was still running after that second and ends within a few seconds with exit code 143, 130 or 129 and nothing printed; the fourth ends after 9 to 14 seconds with exit code 1, nothing printed and stderr saying the run is locked by another terminal-result or terminal-cancel, its last line ending with `; ask again`; the run still has its marker and its claim; and the last prints `started=yes` and `finished=no`

##### Example: a runner that ended after publishing is finished

- **GIVEN** a finished run whose `pid` names a process that has ended
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs
- **THEN** the exit code is 0 and stdout holds `finished=yes` and the exit code, and no `interrupted=yes`

##### Example: a runner's claim without a pid and without a result

- **GIVEN** a run folder with the marker and `claim` pointing to `runner`, and neither `pid` nor `exit_code`; and a second one whose marker carries an ACL entry that denies deleting it
- **WHEN** `terminal-result <id> 20` and then `terminal-cancel <id>` run on the first, and `terminal-cancel <id>` on the second
- **THEN** `terminal-result` exits 1 within 3 seconds, prints nothing, says nothing is running it and that terminal-cancel removes what is left, and leaves the run; `terminal-cancel` on the first exits 1, prints no `cancelled=` line, says what was left of it was removed, and the folder is gone; on the second it exits 1, says what is left could not be removed, and the run is still there

##### Example: a finished run whose removal stopped at the marker

- **GIVEN** a finished run with `pid`, whose marker carries an ACL entry that denies deleting it
- **WHEN** `terminal-result <id>` runs, then `terminal-result <id> 5`, and, once the entry is removed, `terminal-cancel <id>`
- **THEN** the first exits 0 and prints the result, leaving only `claim` and the marker; the second exits 1, prints nothing and says nothing is running the run; and `terminal-cancel` exits 1, says what was left was removed, and removes the folder

##### Example: a signal that is waiting when the run lock is taken

- **GIVEN** a run whose lock is free, and a thread that holds SIGTERM and has sent it to itself
- **WHEN** `DropboxRunCore` on that thread runs a body under the run lock with a time limit, and once more without a signal waiting
- **THEN** the first reports an interruption by SIGTERM, does not run the body and leaves the lock free; the second runs the body

##### Example: a signal while waiting for a lock that is then let go leaves the result unread

- **GIVEN** a finished run, and another process that holds `flock` on the run folder until a marker file appears
- **WHEN** `dropbox-fix.sh terminal-result <id>` runs in the background, receives SIGTERM a second later while it waits for the lock, the marker file is made right after, and `terminal-result <id>` runs once more
- **THEN** the first exits 143 and prints nothing, the run still holds `claim`, `exit_code`, the marker, `messages` and `output`, and the second exits 0 and prints the result

##### Example: a result is not written into a pipe nobody reads

- **GIVEN** a finished run, and a pipe that is full and that nobody reads
- **WHEN** `dropbox-run result <id>` runs with that pipe as its standard output and receives SIGTERM a second later; and `terminal-result <id>` runs afterwards
- **THEN** the first was still running after that second, is ended by SIGTERM (143 in a shell) within three seconds, and the pipe holds nothing but what filled it; the run still holds `claim`, `exit_code`, the marker, `messages` and `output`; and the second exits 0 and prints the result with its messages

##### Example: an empty process id is none

- **GIVEN** a run with the claim of a runner and an empty `pid`
- **WHEN** `terminal-result <id>` and then `terminal-cancel <id>` run
- **THEN** the first exits 1, prints nothing and says nothing is running it; the second says what was left was removed, and no run is left

##### Example: a process of another account is not the runner

- **GIVEN** a run with the claim of a runner, no status, and a `pid` that holds 1
- **WHEN** `terminal-result <id>` runs
- **THEN** it prints `started=yes`, `interrupted=yes` and `finished=no` and exits 0

##### Example: a state is not held by a full stderr

- **GIVEN** the same run, and a full pipe that nobody reads as standard error
- **WHEN** `dropbox-run result <id>` runs and receives SIGTERM a second later
- **THEN** it was still running after that second and is ended by SIGTERM within three seconds

##### Example: an interruption while a result is being printed keeps the run

- **GIVEN** a finished run whose `output` is 1 000 000 bytes, and a pipe that nobody reads
- **WHEN** `dropbox-run result <id>` runs with that pipe as its standard output and receives SIGTERM a second later; and `terminal-result <id>` runs afterwards
- **THEN** the first was still printing after that second and is ended by SIGTERM; the run still holds `claim`, `exit_code`, the marker, `messages` and `output`; and the second exits 0 and prints the whole output

##### Example: a try that takes the run lock after the limit gives it back

- **GIVEN** a run whose lock another descriptor holds and lets go during the pause after the first try, once the limit of one second has passed
- **WHEN** `DropboxRunCore` runs a body under the run lock with that limit, and once more with a free lock and a limit of 0
- **THEN** the first reports the lock as busy, does not run the body and leaves the lock free; the second runs the body

##### Example: an interruption is not reported as a busy lock

- **GIVEN** the same, with a SIGTERM that arrives during that pause
- **WHEN** `DropboxRunCore` runs a body under the run lock with that limit
- **THEN** it reports the interruption by SIGTERM, not a busy lock, and does not run the body
