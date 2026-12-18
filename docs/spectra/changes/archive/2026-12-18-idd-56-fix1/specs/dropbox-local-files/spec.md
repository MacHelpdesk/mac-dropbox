## MODIFIED Requirements

### Requirement: each download read is bounded by a timeout

While a read runs, `download` SHALL read the file's allocated blocks (`stat -f %b`, metadata only) once a second. It SHALL stop a read that has not finished (TERM, then KILL after a bounded wait) when `DROPBOX_FIX_READ_WAIT` seconds have passed since the later of the read's start and the last time the file's allocated blocks grew, or when `DROPBOX_FIX_READ_MAX` seconds have passed since the read's start, whichever comes first; when both have passed by the same check (which a slow `stat` can cause), the stop SHALL count as the one whose time came first on the shell's clock, and as no growth when both came in the same second; a `%b` that is not a whole number counts as no growth, so a read whose file never grows is stopped after `DROPBOX_FIX_READ_WAIT` seconds. Each of the two times SHALL be measured both as the number of one-second polls and on the shell's clock (`SECONDS`), and the read SHALL stop as soon as either measure reaches the limit (on the clock, once it has passed the limit), so a slow `stat` does not stretch a limit beyond about one second plus one `stat`. The checks run between two `stat` calls, so a `stat` that does not return delays them (MacHelpdesk/mac-dropbox#59). The clock also counts time the Mac spends asleep: after a sleep longer than `DROPBOX_FIX_READ_WAIT` seconds, a read whose blocks have not grown at the first sample after waking is stopped, and the time asleep counts toward `DROPBOX_FIX_READ_MAX` (MacHelpdesk/mac-dropbox#61). `DROPBOX_FIX_READ_MAX` SHALL default to 3600; a value that is not 1 to 5 digits (an empty value included) SHALL print the usage text and exit 64 before anything is read (leading zeros are read as decimal); a value smaller than `DROPBOX_FIX_READ_WAIT` SHALL count as `DROPBOX_FIX_READ_WAIT`. The stderr line for a stopped read SHALL be `  stopped after <n>s with no growth for <w>s (<a> of <s> bytes allocated on this Mac)` or `  stopped after <n>s at the upper limit (<a> of <s> bytes allocated on this Mac)`, where n is the seconds the read ran (the number of polls, or the clock's count when that is more than one larger), w is `DROPBOX_FIX_READ_WAIT`, a is the file's allocated bytes (`%b` times 512, 0 when it is not a whole number) and s its size. The stderr line for a read that could not be stopped SHALL be `  could not be stopped after <n>s with no growth for <w>s` or `  could not be stopped after <n>s at the upper limit`, with n and w as above. `download` SHALL count that file as still online-only for this pass, and SHALL continue with the next file unless the stop rule for consecutive timeouts applies or the read could not be stopped (then no further file is read, see the pacing requirement); a read stopped at either limit counts as a timed-out read. The read's standard output and error SHALL go to `/dev/null`, so a read left behind holds no pipe of the caller. A SIGINT, SIGTERM or SIGHUP that arrives while a read is being started SHALL be kept until the read's process id has been recorded and handled then, so that the exit cleanup always has a read to stop.

#### Scenario: a read hangs

- **WHEN** a read does not finish within `DROPBOX_FIX_READ_WAIT` seconds and the file's allocated blocks do not grow
- **THEN** that read is stopped and the remaining files are still processed

##### Example: hanging read stopped after two seconds

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `hang.pdf` whose read never returns, and `a.pdf` that becomes local when read
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** each read of `hang.pdf` is stopped after about two seconds, `a.pdf` is downloaded, stdout contains `online_only_file=hang.pdf`, no read process is left running, and the exit code is 2

##### Example: a stopped read names the limit and the allocated bytes

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2` and `hang.pdf` (2000 bytes) whose read never returns and which has 3 allocated blocks that do not change
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  stopped after 2s with no growth for 2s (1536 of 2000 bytes allocated on this Mac)` and the exit code is 2

##### Example: an upper limit that is not whole seconds is a usage error

- **GIVEN** a Dropbox folder with `a.pdf` online-only and `DROPBOX_FIX_READ_MAX=10m`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 64, stderr has the usage text, and no file is read

##### Example: a signal while a read is being started

- **GIVEN** a Dropbox folder with `a.pdf` online-only, a policy of `on`, a `dd` stub that records its pid and sleeps, and a `BASH_ENV` file whose DEBUG trap sends SIGTERM to `download` right before the line that records the read's process id, once the stub is running
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the trap sent the signal, the exit code is 143, it ends within 8 seconds, no summary is printed, and no `dd` stub is still running

##### Example: a block count that is not a whole number counts as no growth

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, and `odd.pdf` (2000 bytes) whose read never returns and whose `%b` prints `12a`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line `  stopped after <n>s with no growth for 2s (0 of 2000 bytes allocated on this Mac)` with n from 2 to 4, and the exit code is 2

##### Example: a slow stat does not stretch the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, and `still.pdf` whose read never returns, whose allocated blocks do not change, and whose `%b` reads take three seconds once its read has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line `  stopped after <n>s with no growth for 2s` with n from 4 to 6 (one poll, not two), and the exit code is 2

##### Example: a read that cannot be stopped names its limit

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_KILL_WAIT=1`, and `stuck.pdf` whose read never returns, whose allocated blocks do not change, and which a `BASH_ENV` file reports as still running after TERM and KILL
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a line `  could not be stopped after <n>s with no growth for 2s` with n from 2 to 4, stdout contains `stopped=read_not_stopped`, and the exit code is 2

##### Example: leading zeros in the upper limit are decimal

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=08`, and `hang.pdf` whose read never returns and whose allocated blocks do not change
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line that contains `with no growth for 2s` and no usage text, and the exit code is 2

##### Example: an empty upper limit is a usage error

- **GIVEN** a Dropbox folder with `a.pdf` online-only and `DROPBOX_FIX_READ_MAX` set to the empty string
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 64, stderr has the usage text, and no file is read

#### Scenario: a read makes progress

- **WHEN** a read has not finished after `DROPBOX_FIX_READ_WAIT` seconds but the file's allocated blocks keep growing
- **THEN** the read goes on until it finishes, until the blocks stop growing for `DROPBOX_FIX_READ_WAIT` seconds, or until `DROPBOX_FIX_READ_MAX` seconds have passed since it started

##### Example: a growing file is read past DROPBOX_FIX_READ_WAIT

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2` and `slow.pdf` whose read returns after about five seconds and makes it local, and whose allocated blocks grow by one at every `stat`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `slow.pdf` is read once, stderr has a `done in` line and no `stopped after` line, stdout contains `downloaded=1` and `still_online_only=0`, and the exit code is 0

##### Example: a growing file is stopped at DROPBOX_FIX_READ_MAX

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=4`, and `grow.pdf` whose read never returns and whose allocated blocks grow by one at every `stat`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the read of `grow.pdf` is stopped after four to six seconds, stderr has a line that starts with `  stopped after` and contains `at the upper limit`, stdout contains `still_online_only=1`, no read process is left running, and the exit code is 2

##### Example: an upper limit below the wait counts as the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=3`, `DROPBOX_FIX_READ_MAX=1`, and `grow.pdf` whose read never returns and whose allocated blocks grow by one at every `stat`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the read of `grow.pdf` is stopped at the upper limit after three seconds or more, not after one, and the exit code is 2

##### Example: a read that grows and then stops is stopped after the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, and `stall.pdf` whose read never returns and whose allocated blocks grow at its first four `%b` reads and then stay the same
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line `  stopped after <n>s with no growth for 2s` with n from 4 to 6 (the wait counts from the last growth, not from the start), none that contains `at the upper limit`, the run ends within 20 seconds, and the exit code is 2

##### Example: a slow stat does not stretch the upper limit

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=3`, and `slowstat.pdf` whose read never returns, whose allocated blocks grow at every `%b` read, and whose `%b` reads take three seconds once its read has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line `  stopped after <n>s at the upper limit` with n from 4 to 6 (one poll, not three), the run ends within 14 seconds, and the exit code is 2

##### Example: when both limits have passed, the stop line names the one that came first

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=5`, and `late.pdf` whose read never returns, whose `%b` reads take three seconds once its read has started, and whose allocated blocks grow at its first three `%b` reads and then stay the same (the growth is seen about four seconds into the read, so the wait would end at about six seconds and the upper limit at five; the next check, at about eight seconds, finds both passed)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line that contains `at the upper limit` and none that contains `with no growth`, and the exit code is 2
