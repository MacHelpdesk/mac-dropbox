## MODIFIED Requirements

### Requirement: download paces its reads and stops when fileproviderd restarts

`download` SHALL read one file at a time and, before every read after the first, wait `DROPBOX_FIX_PAUSE` seconds (default 0; a value that is not 1 to 5 digits SHALL print the usage text and exit 64; leading zeros are read as decimal), printing `  pausing <n>s` on stderr. When run by the Terminal runner (`DROPBOX_FIX_RUN_DIR` and `DROPBOX_FIX_TOOL` set), it SHALL keep the pacing record `last-read` in the runs folder through `dropbox-run pace`, and run outside the runner it SHALL neither call the tool nor read the clock for it. Before its first read it SHALL ask `pace wait PAUSE` how many seconds are left, in every run by the runner and with a pause of 0 as well (the answer is then 0 and nothing waits), and wait them, saying `pausing <n>s since the last read of an earlier run` on stderr; an answer that is not a number counts as the full pause. Before every read it SHALL run `pace mark pending`, and after every read that ended (finished, failed or stopped within its limit) `pace mark done`; a read that could not be stopped leaves `pending`. `dropbox-run pace` SHALL locate the runs folder as the parent of `DROPBOX_FIX_RUN_DIR`, opened by descriptor and checked against the contract. It looks for no signal, so it SHALL let SIGINT, SIGTERM and SIGHUP through with their default action instead of holding them as the other subcommands do: a signal ends it, also while it is blocked writing its answer. The record is exactly one line `mac-dropbox-pace 1 <boot session uuid> <nanoseconds> <pending|done>`, where the uuid is `kern.bootsessionuuid` and the nanoseconds are `CLOCK_MONOTONIC`; it SHALL be written to `last-read.tmp` and renamed with `renameat`, so that a folder in its place makes the write fail instead of receiving the file. `pace wait` SHALL answer the pause minus the seconds since a `done` record of the same boot session, rounded up and kept between 0 and the pause, and the full pause for anything else (no record, `pending`, another boot, a time ahead of the clock, more or fewer fields, extra bytes, a record that is not a regular file). A record that cannot be written SHALL be removed with a note on stderr, and so SHALL anything in its place that is not a folder (a FIFO, a socket, a symbolic link): `pace mark` then exits 0 and the next run waits the full pause. A folder in its place is not removed; when the record cannot be removed, or whether it is still there cannot be looked up (an error other than not existing), `pace mark` SHALL exit 1 and the run SHALL stop with exit 1. A pause that is cut short SHALL stop the run with exit 1 and the line `the pause was cut short; nothing more was read` on stderr, whether the shell sees the `sleep` fail first or runs its signal trap first: a SIGINT, SIGTERM or SIGHUP (closing the Terminal window, which the runner passes on) that reaches `download` while it is pausing, before the first read or between two files, run by the runner or directly, is exit 1 and not 128 plus the signal number (bash runs the trap when the `sleep` has ended, so a signal sent to the shell alone takes effect at the end of that pause); outside a pause it is 128 plus the signal number as before. When it waited, it SHALL compare `fileproviderd`'s pid before the first read as well. It SHALL note the pid of the current user's `fileproviderd` before the first read and compare it after every read and every pause; when it differs it SHALL read no further file, print `stopped=fileproviderd_restarted` before `downloaded=`, say on stderr that `fileproviderd` changed, and exit 2. When none runs at the start, this check SHALL be skipped. When the lookup itself fails (`pgrep` exits with a status other than 0 or 1), `download` SHALL NOT take that for a change: it SHALL go on, say on stderr that `fileproviderd` could not be looked up, with `pgrep`'s exit status, and that a restart was not checked for this time, and compare again at the next check; when the lookup at the start fails, it SHALL say on stderr, with `pgrep`'s exit status, that a restart will not be noticed, and skip the check for the whole run. `pgrep`'s own error stays on stderr in both cases. When a read cannot be stopped after its time limit it SHALL read no further file, print `stopped=read_not_stopped` and exit 2. These two reasons SHALL take precedence over `timeouts` and `fast_failures`: a lower-ranked reason never replaces a higher one.

#### Scenario: Dropbox's daemon restarts during a download

- **WHEN** `fileproviderd`'s pid changes after a read
- **THEN** `download` stops before the next file and exits 2

##### Example: a pause between files

- **GIVEN** a Dropbox folder with `a.pdf` and `b.pdf` online-only and a policy of `on`
- **WHEN** `DROPBOX_FIX_PAUSE=1 dropbox-fix.sh download <folder>` runs, and then `DROPBOX_FIX_PAUSE=x dropbox-fix.sh download <folder>`
- **THEN** the first exits 0 with exactly one `pausing 1s` line on stderr and takes at least one second, and the second exits 64

##### Example: a direct download calls no clock

- **GIVEN** a Dropbox folder with `a.pdf` and `b.pdf` online-only, a policy of `on`, and `date` and `DROPBOX_FIX_TOOL` stubs that record their calls
- **WHEN** `dropbox-fix.sh download <folder>` runs without `DROPBOX_FIX_RUN_DIR`
- **THEN** the exit code is 0 and neither stub was called

##### Example: fileproviderd restarts during the download

- **GIVEN** a Dropbox folder with `a.pdf` and `b.pdf` online-only, a policy of `on`, and a `pgrep` stub that answers 100 and then 200
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 2, stdout contains `stopped=fileproviderd_restarted`, exactly one file is read, and stderr says `fileproviderd changed`

##### Example: a restart outranks fast failures

- **GIVEN** a Dropbox folder with four online-only files whose reads fail at once, a policy of `on`, and a `pgrep` stub whose answer changes after the third read
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 2, stdout contains `stopped=fileproviderd_restarted`, and three files are read

##### Example: a second run waits before its first read

- **GIVEN** a Dropbox folder with `a.pdf` online-only and a policy of `on`, a first run started with `DROPBOX_FIX_PAUSE=2` and its runner run, then `b.pdf` online-only and a second run started with `DROPBOX_FIX_PAUSE=4`
- **WHEN** the second runner is run
- **THEN** both runs end with `exit_code` 0, `runs/last-read` ends with `done` after the first, the second run's `messages` say it is pausing since the last read of an earlier run, the time from the second runner's start to the `dd` stub's recorded start of `b.pdf` is at least two seconds, and `$TMPDIR` holds no new file

##### Example: a restart while waiting for the pause

- **GIVEN** a run created with `DROPBOX_FIX_PAUSE=2` for a Dropbox folder with `a.pdf` online-only, a `done` record written just before, and a `pgrep` stub that answers 100 and then 200
- **WHEN** its runner is run
- **THEN** `exit_code` holds 2, `output` contains `stopped=fileproviderd_restarted`, and no file is read

##### Example: records that are not trusted wait the full pause

- **GIVEN** `runs/last-read` that is missing, holds `pending`, holds a `done` record of another boot session, holds a `done` record ahead of the clock, holds a valid record followed by a second line, or is a folder
- **WHEN** `dropbox-run pace wait 7` runs for each
- **THEN** each prints `7`

##### Example: a recent record shortens the wait

- **GIVEN** `runs/last-read` holding a `done` record of the current boot session written three seconds ago
- **WHEN** `dropbox-run pace wait 7` runs
- **THEN** it prints `4` or `5`

##### Example: a record that cannot be written is removed

- **GIVEN** a run, `runs/last-read` holding a `done` record, and a folder named `last-read.tmp` in the runs folder
- **WHEN** its runner is run
- **THEN** `messages` say the time of the reads could not be recorded, and `runs/last-read` no longer exists

##### Example: a folder in place of the record is not written into

- **GIVEN** a run and a folder named `last-read` in the runs folder
- **WHEN** its runner is run
- **THEN** `messages` say the time of the reads could not be recorded and the run stops with `exit_code` 1, and the folder `last-read` holds nothing

##### Example: the tool shortens the wait after a recent record

- **GIVEN** a run folder in a runs folder that meets the contract
- **WHEN** `dropbox-run pace mark done` runs, two seconds pass, and `dropbox-run pace wait 30` runs, then `pace mark pending` and `pace wait 30`
- **THEN** the first wait is less than 30 and the second is 30

##### Example: a pause cut short is exit 1

- **GIVEN** runs created with `DROPBOX_FIX_PAUSE=20` and a policy of `on`: one for a folder with `a.pdf` online-only and no pacing record, one for a folder with `a.pdf` and `b.pdf` online-only and a `done` record of this boot from long ago; and a direct `DROPBOX_FIX_PAUSE=3 dropbox-fix.sh download <folder>` with two online-only files
- **WHEN** each runner receives SIGTERM while its download is pausing (before the first read; between the two files), and the direct download's shell receives SIGTERM while it is pausing
- **THEN** each run's `exit_code` holds 1 and its `messages` say the pause was cut short, no file was read in the first and one in the second, whose `messages` do not name an earlier run; the direct download exits 1, says the pause was cut short, has read one file and prints no summary; and a direct download that receives SIGTERM during a read exits 143

##### Example: a paced download with a pause of 0 still asks

- **GIVEN** a Dropbox folder with `a.pdf` online-only, a policy of `on`, a `DROPBOX_FIX_TOOL` stub that records how it is called and answers `0` to `pace wait`, and `DROPBOX_FIX_RUN_DIR` set
- **WHEN** `DROPBOX_FIX_PAUSE=0 dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 0 with `downloaded=1`, the stub's first call is `pace wait 0` and it was called so exactly once, and stderr has no `pausing` line

##### Example: the tool answers the whole pause for a record it cannot trust

- **GIVEN** a run folder in a runs folder that meets the contract
- **WHEN** `dropbox-run pace wait 30` runs with no `last-read`, with a `done` record of this boot from long ago, of another boot, followed by a second line, without its newline, with a `pending` record, with a folder in place of the record, and, with the record from long ago in place again, after the run folder is changed to mode 755; and `pace wait 0` runs
- **THEN** the record from long ago gives `0` while the run folder meets the contract and `30` once it is mode 755, `pace wait 0` gives `0`, every other case gives `30`, and the folder in place of the record is left empty

##### Example: a FIFO in place of the record is removed, a folder is not

- **GIVEN** a run folder in a runs folder that meets the contract, and `runs/last-read` first as a FIFO, then as a folder
- **WHEN** `dropbox-run pace mark done` runs for each
- **THEN** for the FIFO it exits 0, says the next run will wait the full pause and removes it, `pace wait 30` then gives `30` and the next `pace mark done` writes a record; for the folder it exits 1, says the record could be neither written nor removed, and leaves the folder

##### Example: a closed window during a pause is exit 1

- **GIVEN** runs created with `DROPBOX_FIX_PAUSE=20` and a policy of `on`: one for a folder with `a.pdf` online-only and no pacing record, one for a folder with `a.pdf` and `b.pdf` online-only and a `done` record of this boot from long ago; and a direct `dropbox-fix.sh download <folder>` whose read of `a.pdf` does not end
- **WHEN** each runner receives SIGHUP while its download is pausing (before the first read; between the two files), and the direct download's shell receives SIGHUP during the read
- **THEN** each run's `exit_code` holds 1 and its `messages` say the pause was cut short, no file was read in the first (and its `work` folder is removed) and one in the second; the direct download exits 129, does not say the pause was cut short, and leaves no read running and no temporary file

##### Example: pace ends on a signal

- **GIVEN** a run folder in a runs folder that meets the contract, and a pipe that is full and that nobody reads
- **WHEN** `dropbox-run pace wait 30` runs with that pipe as its standard output and receives SIGTERM a second later
- **THEN** it was still running after that second (blocked on the write), and it is ended by SIGTERM within three seconds

##### Example: a pid lookup that fails does not stop the download

- **GIVEN** a Dropbox folder with `a.pdf` and `b.pdf` online-only, a policy of `on`, and a `pgrep` stub that answers 100, fails with exit 3, and answers 100 again
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 0, `downloaded=2` is printed and no `stopped=`, and stderr has one line that says `fileproviderd could not be looked up`, names exit status 3 and says `was not checked this time`, `pgrep`'s own error, and none that says `fileproviderd changed`

##### Example: a restart is seen at the next lookup that works

- **GIVEN** a Dropbox folder with three online-only files, a policy of `on`, and a `pgrep` stub that answers 100, fails with exit 3, and then answers 200
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 2, stdout contains `stopped=fileproviderd_restarted`, and two files are read

##### Example: a pid lookup that fails at the start skips the check

- **GIVEN** a Dropbox folder with `a.pdf` and `b.pdf` online-only, a policy of `on`, and a `pgrep` stub that fails with exit 2 and then answers 100 and 200
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 0, `downloaded=2` is printed and no `stopped=`, and stderr has one line that says `fileproviderd could not be looked up`, names exit status 2 and says `will not be noticed`, and `pgrep`'s own error, and `pgrep` was not called again

##### Example: fileproviderd is gone during the download

- **GIVEN** a Dropbox folder with three online-only files, a policy of `on`, and a `pgrep` stub that answers 100 and then exits 1
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 2, stdout contains `stopped=fileproviderd_restarted`, one file is read, and stderr says `fileproviderd changed (pid 100 -> none)` and not `could not be looked up`

##### Example: no fileproviderd at the start skips the check

- **GIVEN** a Dropbox folder with `a.pdf` and `b.pdf` online-only, a policy of `on`, and a `pgrep` stub that exits 1 and then answers 100 and 200
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 0, `downloaded=2` is printed and no `stopped=`, and stderr does not say `could not be looked up`
