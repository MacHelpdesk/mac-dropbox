## MODIFIED Requirements

### Requirement: local-status reports online-only files by the dataless flag

`dropbox-fix.sh local-status PATH` SHALL count regular files under PATH, SHALL treat a file as online-only exactly when `stat -f %Sf` lists `dataless`, and SHALL print `files=`, `online_only=`, `online_only_bytes=` (sum of the online-only files' `st_size`), `online_only_allocated_bytes=` (sum over the online-only files of `stat -f %b` times 512: the space their data already takes on this Mac; a file whose `%b` is not a whole number counts 0), `free_bytes=` (free space on PATH's volume as `df -Pk` reports it, converted to bytes, so a multiple of 1024) and `materialize_policy=` (the value `iopolicy.js` prints for this process: `default`, `off`, `on` or `unknown`), one per line in that order. The name says allocated, not downloaded: whether the allocated space equals the bytes downloaded is not measured. When the scan is incomplete it SHALL also print `scan_errors=<n>` after `online_only_allocated_bytes=`, where n counts one for the listing when `find` exits non-zero or prints anything (however many lines), one when sorting fails or a list file cannot be written or read, and one for each file whose flags cannot be read; with no errors that line SHALL be left out. When the free space cannot be read, the `free_bytes=` line SHALL be left out and the other five lines SHALL keep their order. It SHALL NOT read any file's content and SHALL exit 0.

#### Scenario: count online-only files without reading them

- **WHEN** `local-status` runs on a Dropbox folder that holds both local and online-only files
- **THEN** it prints the six lines, exits 0, and no file content is read

##### Example: two of three files online-only

- **GIVEN** a Dropbox folder holding `a.pdf` (1000 bytes, flags `compressed,dataless`, 2 allocated blocks), `sub/b.docx` (500 bytes, flags `dataless`, 0 allocated blocks) and `c.txt` (20 bytes, no flags), 5000 KB available as reported by `df -Pk`, and a materialization policy of `default`
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout is `files=3`, `online_only=2`, `online_only_bytes=1500`, `online_only_allocated_bytes=1024`, `free_bytes=5120000`, `materialize_policy=default`, the exit code is 0, and the stubbed read records no calls

##### Example: policy off is reported

- **GIVEN** a Dropbox folder with one online-only file and a materialization policy of `off`
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** the last line of stdout is `materialize_policy=off` and the exit code is 0

##### Example: unreadable subfolder reported

- **GIVEN** a Dropbox folder holding `a.pdf` and a subfolder that cannot be listed
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout contains `scan_errors=1` and the exit code is 0

##### Example: the listing counts as one error

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and two subfolders that cannot be listed
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout contains `scan_errors=1`

##### Example: find fails without a message

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and a `find` that lists the files and then exits 1 without printing anything
- **WHEN** `dropbox-fix.sh local-status <folder>` and `dropbox-fix.sh download <folder>` run
- **THEN** local-status prints `scan_errors=1`, download exits 7, and no file is read

##### Example: a block count that is not a whole number adds 0 to the allocated bytes

- **GIVEN** a Dropbox folder holding `good.pdf` (2000 bytes, flags `dataless`, 3 allocated blocks) and `odd.pdf` (2000 bytes, flags `dataless`) whose `%b` prints `12a`; `good.pdf` comes first in the scan
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout contains `online_only=2` and `online_only_allocated_bytes=1536` (`odd.pdf` adds 0 and the sum is kept), stderr has neither `value too great` nor `syntax error`, and the exit code is 0

### Requirement: each download read is bounded by a timeout

While a read runs, `download` SHALL read the file's allocated blocks (`stat -f %b`, metadata only) once a second, and after each one-second pause it SHALL check that the read is still running and SHALL skip that sample when the read has ended, so a read that ends during a pause is not sampled again. The check and the sample are two steps, so a read that ends between them is still sampled once; the stop line and the sums of allocated bytes below read the blocks after a read has ended, by design. It SHALL stop a read that has not finished (TERM, then KILL after a bounded wait) when `DROPBOX_FIX_READ_WAIT` seconds have passed since the later of the read's start and the last time the file's allocated blocks grew, or when `DROPBOX_FIX_READ_MAX` seconds have passed since the read's start, whichever comes first; when both have passed by the same check (which a slow `stat` can cause), the stop SHALL count as the one whose time came first on the shell's clock, and as no growth when both came in the same second; a `%b` that is not a whole number counts as no growth, so a read whose file never grows is stopped after `DROPBOX_FIX_READ_WAIT` seconds. Each of the two times SHALL be measured both as the number of one-second polls and on the shell's clock (`SECONDS`), and the read SHALL stop as soon as either measure reaches the limit (on the clock, once it has passed the limit), so a slow `stat` does not stretch a limit beyond about one second plus one `stat`. The checks run between two `stat` calls, so a `stat` that does not return delays them (MacHelpdesk/mac-dropbox#59). The clock also counts time the Mac spends asleep: after a sleep longer than `DROPBOX_FIX_READ_WAIT` seconds, a read whose blocks have not grown at the first sample after waking is stopped, and the time asleep counts toward `DROPBOX_FIX_READ_MAX` (MacHelpdesk/mac-dropbox#61). `DROPBOX_FIX_READ_MAX` SHALL default to 3600; a value that is not 1 to 5 digits (an empty value included) SHALL print the usage text and exit 64 before anything is read (leading zeros are read as decimal); a value smaller than `DROPBOX_FIX_READ_WAIT` SHALL count as `DROPBOX_FIX_READ_WAIT`. The stderr line for a stopped read SHALL be `  stopped after <n>s with no growth for <w>s (<a> of <s> bytes allocated on this Mac)` or `  stopped after <n>s at the upper limit (<a> of <s> bytes allocated on this Mac)`, where n is the seconds the read ran (the number of polls, or the clock's count when that is more than one larger), w is `DROPBOX_FIX_READ_WAIT`, a is the file's allocated bytes (`%b` times 512, 0 when it is not a whole number) and s its size. The stderr line for a read that could not be stopped SHALL be `  could not be stopped after <n>s with no growth for <w>s` or `  could not be stopped after <n>s at the upper limit`, with n and w as above. `download` SHALL count that file as still online-only for this pass, and SHALL continue with the next file unless the stop rule for consecutive timeouts applies or the read could not be stopped (then no further file is read, see the pacing requirement); a read stopped at either limit counts as a timed-out read. The read's standard output and error SHALL go to `/dev/null`, so a read left behind holds no pipe of the caller. A SIGINT, SIGTERM or SIGHUP that arrives while a read is being started SHALL be kept until the read's process id has been recorded and handled then, so that the exit cleanup always has a read to stop.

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
- **THEN** stderr has a line `  stopped after <n>s with no growth for 2s (1536 of 2000 bytes allocated on this Mac)` with n from 2 to 4, and the exit code is 2

##### Example: an upper limit that is not whole seconds is a usage error

- **GIVEN** a Dropbox folder with `a.pdf` online-only and `DROPBOX_FIX_READ_MAX=10m`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 64, stderr has the usage text, and no file is read

##### Example: a signal while a read is being started

- **GIVEN** a Dropbox folder with `a.pdf` online-only, a policy of `on`, a `dd` stub that records its pid and sleeps, and a `BASH_ENV` file whose DEBUG trap sends SIGTERM to `download` right before the line that records the read's process id, once the stub is running
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the trap sent the signal, the exit code is 143, it ends within 8 seconds, no summary is printed, and no `dd` stub is still running

##### Example: a block count that is not a whole number counts as no growth

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, `good.pdf` (2000 bytes, 3 allocated blocks) whose read returns and leaves it online-only, and `odd.pdf` (2000 bytes) whose read never returns and whose `%b` prints `12a`; `good.pdf` comes first
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line `  stopped after <n>s with no growth for 2s (0 of 2000 bytes allocated on this Mac)` with n from 2 to 4 and has neither `value too great` nor `syntax error`, stdout contains `still_online_only_allocated_bytes=1536` (`odd.pdf` adds 0 and the sum is kept), and the exit code is 2

##### Example: a slow stat does not stretch the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, and `still.pdf` whose read never returns, whose allocated blocks do not change, and whose `%b` reads take three seconds once its read has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line `  stopped after <n>s with no growth for 2s` with n from 4 to 6 (one poll, not two), and the exit code is 2

##### Example: a read that cannot be stopped names its limit

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, `DROPBOX_FIX_KILL_WAIT=1`, `stuck.pdf` whose read never returns, whose allocated blocks grow at its first two `%b` reads after its read starts and then stay the same, and which a `BASH_ENV` file reports as still running after TERM and KILL, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time (the read runs four seconds, not the two of the wait; stopping it takes two more)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  could not be stopped after 4s with no growth for 2s`, stdout contains `stopped=read_not_stopped`, and the exit code is 2

##### Example: leading zeros in the upper limit are decimal

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=08`, `grow.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line that starts with `  stopped after 8s at the upper limit` and no usage text, and the exit code is 2

##### Example: an empty upper limit is a usage error

- **GIVEN** a Dropbox folder with `a.pdf` online-only and `DROPBOX_FIX_READ_MAX` set to the empty string
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 64, stderr has the usage text, and no file is read

#### Scenario: a read makes progress

- **WHEN** a read has not finished after `DROPBOX_FIX_READ_WAIT` seconds but the file's allocated blocks keep growing
- **THEN** the read goes on until it finishes, until the blocks stop growing for `DROPBOX_FIX_READ_WAIT` seconds, or until `DROPBOX_FIX_READ_MAX` seconds have passed since it started

##### Example: a growing file is read past DROPBOX_FIX_READ_WAIT

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2` and `slow.pdf` whose read returns after about five seconds and makes it local, and whose allocated blocks grow by one at every `%b` read once its read has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `slow.pdf` is read once, stderr has a `done in` line and no `stopped after` line, stdout contains `downloaded=1` and `still_online_only=0`, and the exit code is 0

##### Example: a growing file is stopped at DROPBOX_FIX_READ_MAX

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=4`, and `grow.pdf` whose read never returns and whose allocated blocks grow by one at every `%b` read once its read has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the read of `grow.pdf` is stopped after four to six seconds, stderr has a line that starts with `  stopped after` and contains `at the upper limit`, stdout contains `still_online_only=1`, no read process is left running, and the exit code is 2

##### Example: an upper limit below the wait counts as the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=3`, `DROPBOX_FIX_READ_MAX=1`, `grow.pdf` whose read never returns and whose allocated blocks grow by one at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line that starts with `  stopped after 3s at the upper limit` (not after one), the run takes three seconds or more, and the exit code is 2

##### Example: a read that grows and then stops is stopped after the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, and `stall.pdf` whose read never returns and whose allocated blocks grow at its first two `%b` reads after its read starts and then stay the same
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line `  stopped after <n>s with no growth for 2s` with n from 4 to 6 (the wait counts from the last growth, not from the start), none that contains `at the upper limit`, the run ends within 20 seconds, and the exit code is 2

##### Example: a slow stat does not stretch the upper limit

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=3`, and `slowstat.pdf` whose read never returns, whose allocated blocks grow at every `%b` read once its read has started, and whose `%b` reads take three seconds once its read has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line `  stopped after <n>s at the upper limit` with n from 4 to 6 (one poll, not three), the run ends within 14 seconds, and the exit code is 2

##### Example: when both limits have passed, the stop line names the one that came first

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=5`, `late.pdf` whose read never returns and whose allocated blocks grow at the first `%b` read after its read starts and then stay the same, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause takes one second and each `%b` sample three (the growth is seen four seconds into the read, so the wait would end at six seconds and the upper limit at five; the next check, at eight seconds, finds both passed)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  stopped after 8s at the upper limit (<a> of 3000 bytes allocated on this Mac)`, none that contains `with no growth`, and the exit code is 2

##### Example: when the wait came first, the stop line names no growth

- **GIVEN** the same as the Example above but `DROPBOX_FIX_READ_MAX=7` (the wait would end at six seconds, the upper limit at seven)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  stopped after 8s with no growth for 2s (<a> of 3000 bytes allocated on this Mac)`, none that contains `at the upper limit`, and the exit code is 2

##### Example: when both came in the same second, the stop counts as no growth

- **GIVEN** the same as the Example above but `DROPBOX_FIX_READ_MAX=6` (the wait and the upper limit would both end at six seconds)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  stopped after 8s with no growth for 2s (<a> of 3000 bytes allocated on this Mac)`, none that contains `at the upper limit`, and the exit code is 2

##### Example: a read that cannot be stopped at the upper limit names it

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=3`, `DROPBOX_FIX_KILL_WAIT=1`, `stuck.pdf` whose read never returns, whose allocated blocks grow at every `%b` read once its read has started, and which a `BASH_ENV` file reports as still running after TERM and KILL, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample three seconds (the read runs four seconds, not the three of the upper limit; stopping it takes two more)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  could not be stopped after 4s at the upper limit`, stdout contains `stopped=read_not_stopped`, and the exit code is 2

##### Example: an upper limit of 0 counts as the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=0`, `grow.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line that starts with `  stopped after 2s at the upper limit` and no usage text, and the exit code is 2

##### Example: a read that ends during the pause is not sampled again

- **GIVEN** `quick.pdf` online-only whose read makes it local and ends during the first one-second pause of `read_one` (a `BASH_ENV` file lets the read end only once that pause has begun, and lets `read_one` go on only once the read has ended)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** no `%b` read of `quick.pdf` happens after its read ended, stdout contains `downloaded=1`, and the exit code is 0
