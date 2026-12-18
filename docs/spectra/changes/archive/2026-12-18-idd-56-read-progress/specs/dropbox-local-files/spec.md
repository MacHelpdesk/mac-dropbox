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

### Requirement: download reports files still online-only when its retries end

`download` SHALL start another pass over the files still online-only only while fewer than three passes have run and the previous pass made at least one file local. When its retries end with files still online-only, it SHALL print `downloaded=<count>`, `still_online_only=<count>`, `still_online_only_allocated_bytes=<bytes>` (sum over the files still online-only of `stat -f %b` times 512; a file whose `%b` is not a whole number counts 0) and one `online_only_file=<path relative to PATH>` line per remaining file, in that order, and SHALL exit 2. When no file remains online-only, the `still_online_only_allocated_bytes=` line SHALL be left out. In each printed path, every control character (bytes 0x01 to 0x1F and 0x7F) SHALL be replaced by `?`, so a file name cannot add lines to the output; other characters, including non-ASCII names, SHALL be printed unchanged.

#### Scenario: a file never becomes local

- **WHEN** reading a file does not clear its `dataless` flag
- **THEN** that file is read again only after a pass that made another file local, then listed, and the exit code is 2 A summary that cannot be written, a reader of the output that has gone away included (SIGPIPE does not end it), SHALL be exit 1 with `could not write the result; the result is unknown, run local-status` as the last line of stderr. Each progress line on stderr SHALL stay one line whatever the file name holds, also when bash was started with `xpg_echo` set (the script turns it off).

##### Example: one stubborn file among two

- **GIVEN** `a.pdf` becomes local when read and `sub/big.pptx` stays `dataless` whatever happens
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `sub/big.pptx` is read twice (the first pass made `a.pdf` local, the second made nothing local), stdout contains `downloaded=1`, `still_online_only=1` and `online_only_file=sub/big.pptx`, and the exit code is 2

##### Example: a partly downloaded file reports its allocated bytes

- **GIVEN** `big.pdf` (4000 bytes) that stays `dataless` whatever happens and has 3 allocated blocks
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the lines of stdout before the `online_only_file=` lines are `downloaded=0`, `still_online_only=1` and `still_online_only_allocated_bytes=1536`, in that order, and the exit code is 2

##### Example: no allocated-bytes line when everything is local

- **GIVEN** `a.pdf` that becomes local when read
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stdout is `downloaded=1` and `still_online_only=0` with no `still_online_only_allocated_bytes=` line, and the exit code is 0

##### Example: a file name with a newline stays on one line

- **GIVEN** an online-only file that never becomes local, named `evil`, a newline, then `stopped=timeouts.pdf`, and an online-only file `報告.pdf` that never becomes local
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stdout contains `online_only_file=evil?stopped=timeouts.pdf` and `online_only_file=報告.pdf`, no line of stdout is `stopped=timeouts`, and the exit code is 2

##### Example: a reader that has gone away is a result that cannot be written

- **GIVEN** one online-only file, and a standard output that is a pipe whose reader has ended, with SIGPIPE at its default action
- **WHEN** `download` runs on the folder
- **THEN** the exit code is 1 and the last line of stderr says `could not write the result`

##### Example: progress stays one line per file with xpg_echo

- **GIVEN** an online-only file named `a`, a backslash, `nb.pdf`, and a `BASH_ENV` file that sets `xpg_echo`
- **WHEN** `download` runs on the folder
- **THEN** stderr has the line `pass 1, file 1/1: ` followed by that name as it is

### Requirement: each download read is bounded by a timeout

While a read runs, `download` SHALL read the file's allocated blocks (`stat -f %b`, metadata only) once a second. It SHALL stop a read that has not finished (TERM, then KILL after a bounded wait) when `DROPBOX_FIX_READ_WAIT` seconds have passed since the later of the read's start and the last time the file's allocated blocks grew, or when `DROPBOX_FIX_READ_MAX` seconds have passed since the read's start, whichever comes first; a `%b` that is not a whole number counts as no growth, so a read whose file never grows is stopped after `DROPBOX_FIX_READ_WAIT` seconds. `DROPBOX_FIX_READ_MAX` SHALL default to 3600; a value that is not 1 to 5 digits SHALL print the usage text and exit 64 before anything is read (leading zeros are read as decimal); a value smaller than `DROPBOX_FIX_READ_WAIT` SHALL count as `DROPBOX_FIX_READ_WAIT`. The stderr line for a stopped read SHALL be `  stopped after <n>s with no growth for <w>s (<a> of <s> bytes allocated on this Mac)` or `  stopped after <n>s at the upper limit (<a> of <s> bytes allocated on this Mac)`, where n is the seconds the read ran, w is `DROPBOX_FIX_READ_WAIT`, a is the file's allocated bytes (`%b` times 512, 0 when it is not a whole number) and s its size. `download` SHALL count that file as still online-only for this pass, and SHALL continue with the next file unless the stop rule for consecutive timeouts applies or the read could not be stopped (then no further file is read, see the pacing requirement); a read stopped at either limit counts as a timed-out read. The read's standard output and error SHALL go to `/dev/null`, so a read left behind holds no pipe of the caller. A SIGINT, SIGTERM or SIGHUP that arrives while a read is being started SHALL be kept until the read's process id has been recorded and handled then, so that the exit cleanup always has a read to stop.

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
