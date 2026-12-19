# dropbox-local-files Specification

## Purpose

The `local-status` and `download` subcommands of `dropbox-fix.sh` tell whether files in a Dropbox folder on macOS are present on this Mac and download the ones that are online-only. They exist because online-only files report their full size and this macOS has no command-line download.

## Requirements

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


<!-- @trace
source: idd-64-fix1
updated: 2026-12-18
code:
  - CHANGELOG.md
  - CLAUDE.md
  - README.md
  - plugin/skills/dropbox-use/SKILL.md
tests:
  - tests/test_local.sh
  - tests/test_skill_use.sh
-->

---
### Requirement: both subcommands accept only paths inside a Dropbox folder under CloudStorage

`local-status` and `download` SHALL resolve PATH to a physical path (a relative PATH is resolved from the current folder, so a lone `-` names the folder `-`, never the previous folder) and SHALL accept it only when it lies under `$HOME/Library/CloudStorage/` inside a top-level folder whose name starts with `Dropbox`. Otherwise they SHALL print one reason line on stderr, read nothing, and exit 1; whatever the reason (a path that does not exist, a link to a file, a folder that cannot be entered, a path outside a Dropbox folder), a path named in that line has every control character replaced by `?` and the line is written with `printf` and a fixed format, not with `echo` (with bash's `xpg_echo` set, `echo` would turn a backslash and an `n` in a name into a line break), so that a name with a line break cannot add a line (the runner writes this line into `messages`, which `terminal-result` prints as it is).

#### Scenario: path outside Dropbox is refused before any read

- **WHEN** PATH does not resolve into a Dropbox folder under CloudStorage
- **THEN** the subcommand exits 1, prints the reason on stderr, and reads no file

##### Example: path scope cases

| PATH given | Exit | Notes |
| --- | --- | --- |
| `$HOME/Library/CloudStorage/Dropbox/work` | 0 | inside the Dropbox folder |
| `$HOME/Library/CloudStorage/Dropbox-Personal/work` | 0 | folder name starts with Dropbox |
| `$HOME/Documents/work` | 1 | not under CloudStorage |
| `$HOME/Library/CloudStorage/GoogleDrive-x/work` | 1 | another provider |
| `$HOME/Library/CloudStorage/Dropbox/link-out` where `link-out` is a symlink to `$HOME/Documents` | 1 | resolved physically, lands outside |
| `$HOME/Library/CloudStorage/Dropbox/missing` | 1 | does not exist |

##### Example: a lone dash is a folder

- **GIVEN** a Dropbox folder holding a subfolder named `-` with `a.pdf` online-only
- **WHEN** `dropbox-fix.sh local-status -` runs with the Dropbox folder as the current folder
- **THEN** the exit code is 0 and stdout contains `files=1` and `online_only=1`

##### Example: a path that does not exist is named on one line

- **GIVEN** a Dropbox folder and a path in it that does not exist, whose last component is `no`, a line break, and `stopped=timeouts`
- **WHEN** `dropbox-fix.sh local-status <path>` runs
- **THEN** the exit code is 1 and stderr is one line that contains `no?stopped=timeouts`

##### Example: every refusal of a path is one line

- **GIVEN** a Dropbox folder holding a link to a file whose name is `li`, a line break, and `stopped=timeouts`; and a folder outside Dropbox whose name is `out`, a line break, and `stopped=timeouts`
- **WHEN** `dropbox-fix.sh local-status <path>` runs for each
- **THEN** both exit 1, the first says it refuses a link to a file and the second that the path is not inside a Dropbox folder, and stderr of each is one line that contains `?stopped=timeouts`

##### Example: a refusal stays one line with xpg_echo

- **GIVEN** a Dropbox folder, a `BASH_ENV` file that sets `xpg_echo`, and a path in the folder that does not exist, whose last component is `no`, a backslash, `n`, and `stopped=timeouts`
- **WHEN** `dropbox-fix.sh local-status <path>` runs with that `BASH_ENV`
- **THEN** the exit code is 1 and stderr is one line that holds the backslash and the `n` as they are

---
### Requirement: download reads online-only files until none remain

Unless the materialization policy stops it (see "download reads nothing when the materialization policy is off"), `dropbox-fix.sh download PATH` SHALL read the content of every online-only file under PATH, one file at a time, and SHALL re-check the `dataless` flag after each pass. When no online-only file remains it SHALL print `downloaded=<count>` and `still_online_only=0` and exit 0, unless it stopped for `fileproviderd_restarted` or `read_not_stopped` (exit 2, see the pacing requirement). When PATH holds no online-only file it SHALL print `online_only=0`, read nothing, and exit 0. Before each read it SHALL print `pass <p>, file <i>/<n>: <path>` on stderr, where `<n>` is the number of files that pass reads, and after the read one of `  done in <s>s`, `  failed after <s>s`, `  stopped after <s>s` or `  could not be stopped after <s>s`; the path is printed as in `online_only_file=` lines. Stdout is unchanged by these lines.

#### Scenario: all online-only files become local

- **WHEN** `download` runs and every read makes its file local
- **THEN** it reports the number downloaded, reports zero still online-only, and exits 0

##### Example: two files downloaded in the first pass

- **GIVEN** a Dropbox folder with `a.pdf` and `sub/b.docx` online-only and `c.txt` local, where reading a file clears its `dataless` flag
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** exactly `a.pdf` and `sub/b.docx` are read once each, stdout contains `downloaded=2` and `still_online_only=0`, and the exit code is 0

##### Example: progress lines name each read and its result

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `a.pdf` that becomes local when read, `hang.pdf` (2000 bytes) whose read never returns, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr contains `pass 1, file 1/2: a.pdf`, a `  done in` line, `pass 1, file 2/2: hang.pdf`, and exactly two stop lines, one for each read of `hang.pdf` (`a.pdf` becomes local in pass 1, so pass 2 reads `hang.pdf` again), each exactly `  stopped after 2s with no growth for 2s (0 of 2000 bytes allocated on this Mac)`, and no stdout line starts with `pass `

##### Example: nothing to download

- **GIVEN** a Dropbox folder whose files are all local
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stdout contains `online_only=0`, no file is read, and the exit code is 0


<!-- @trace
source: idd-64-fix3
updated: 2026-12-19
code:
  - CHANGELOG.md
  - CLAUDE.md
  - README.md
tests:
  - tests/test_local.sh
-->

---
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


<!-- @trace
source: idd-56-read-progress
updated: 2026-12-18
code:
  - CHANGELOG.md
  - CLAUDE.md
  - README.md
  - plugin/.claude-plugin/plugin.json
  - plugin/scripts/dropbox-fix.sh
  - plugin/skills/dropbox-use/SKILL.md
tests:
  - tests/test_local.sh
  - tests/test_skill_use.sh
-->

---
### Requirement: download refuses when free space is smaller than the online-only total

Before its first read, `download` SHALL compare the online-only total (`st_size` sum) with the free space on PATH's volume. When free space is smaller it SHALL print both numbers on stderr, read nothing, and exit 4. The materialization-policy check runs first: when the policy is `off` or `default`, the exit code is 5 even if free space is also too small.

#### Scenario: not enough disk space

- **WHEN** free space is smaller than the online-only total
- **THEN** no file is read and the exit code is 4

##### Example: 1024 bytes free for 1500 bytes needed

- **GIVEN** online-only files totalling 1500 bytes and 1 KB available as reported by `df -Pk`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr names 1024 and 1500, the stubbed read records no calls, and the exit code is 4

##### Example: policy off with too little space

- **GIVEN** a Dropbox folder with `a.pdf` online-only, free space smaller than its size, and a materialization policy of `off`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** no file is read and the exit code is 5

---
### Requirement: each download read is bounded by a timeout

While a read runs, `download` SHALL read the file's allocated blocks (`stat -f %b`, metadata only) once a second, and after each one-second pause it SHALL check that the read is still running and SHALL skip that sample when the read has ended, so a read that ends during a pause is not sampled again. The check and the sample are two steps, so a read that ends between them is still sampled once; the stop line of a stopped read reads the blocks after the read has ended, and the `still_online_only_allocated_bytes` sum after each read has ended or could not be stopped, by design. It SHALL stop a read that has not finished (TERM, then KILL after a bounded wait) when `DROPBOX_FIX_READ_WAIT` seconds have passed since the later of the read's start and the last time the file's allocated blocks grew, or when `DROPBOX_FIX_READ_MAX` seconds have passed since the read's start, whichever comes first; when both have passed by the same check (which a slow `stat` can cause), the stop SHALL count as the one whose time came first on the shell's clock, and as no growth when both came in the same second; a `%b` that is not a whole number counts as no growth, so a read whose file never grows is stopped after `DROPBOX_FIX_READ_WAIT` seconds. Each of the two times SHALL be measured both as the number of one-second polls and on the shell's clock (`SECONDS`), and the read SHALL stop as soon as either measure reaches the limit (on the clock, once it has passed the limit), so a slow `stat` does not stretch a limit beyond about one second plus one `stat`. The checks run between two `stat` calls, so a `stat` that does not return delays them (MacHelpdesk/mac-dropbox#59). The clock also counts time the Mac spends asleep: after a sleep longer than `DROPBOX_FIX_READ_WAIT` seconds, a read whose blocks have not grown at the first sample after waking is stopped, and the time asleep counts toward `DROPBOX_FIX_READ_MAX` (MacHelpdesk/mac-dropbox#61). `DROPBOX_FIX_READ_MAX` SHALL default to 3600; a value that is not 1 to 5 digits (an empty value included) SHALL print the usage text and exit 64 before anything is read (leading zeros are read as decimal); a value smaller than `DROPBOX_FIX_READ_WAIT` SHALL count as `DROPBOX_FIX_READ_WAIT`. The stderr line for a stopped read SHALL be `  stopped after <n>s with no growth for <w>s (<a> of <s> bytes allocated on this Mac)` or `  stopped after <n>s at the upper limit (<a> of <s> bytes allocated on this Mac)`, where n is the seconds the read ran (the number of polls, or the clock's count when that is more than one larger), w is `DROPBOX_FIX_READ_WAIT`, a is the file's allocated bytes (`%b` times 512, 0 when it is not a whole number) and s its size. The stderr line for a read that could not be stopped SHALL be `  could not be stopped after <n>s with no growth for <w>s` or `  could not be stopped after <n>s at the upper limit`, with n and w as above. `download` SHALL count that file as still online-only for this pass, and SHALL continue with the next file unless the stop rule for consecutive timeouts applies or the read could not be stopped (then no further file is read, see the pacing requirement); a read stopped at either limit counts as a timed-out read. The read's standard output and error SHALL go to `/dev/null`, so a read left behind holds no pipe of the caller. A SIGINT, SIGTERM or SIGHUP that arrives while a read is being started SHALL be kept until the read's process id has been recorded and handled then, so that the exit cleanup always has a read to stop.

#### Scenario: a read hangs

- **WHEN** a read does not finish within `DROPBOX_FIX_READ_WAIT` seconds and the file's allocated blocks do not grow
- **THEN** that read is stopped and the remaining files are still processed

##### Example: hanging read stopped after two seconds

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `hang.pdf` (2000 bytes) whose read never returns, `a.pdf` that becomes local when read, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `hang.pdf` is read twice, stderr has exactly two stop lines, each exactly `  stopped after 2s with no growth for 2s (0 of 2000 bytes allocated on this Mac)`, the run ends within 15 seconds of wall time, `a.pdf` is downloaded, stdout contains `online_only_file=hang.pdf`, no read process is left running, and the exit code is 2

##### Example: a stopped read names the limit and the allocated bytes

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `hang.pdf` (2000 bytes) whose read never returns and which has 3 allocated blocks that do not change, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one line `  stopped after 2s with no growth for 2s (1536 of 2000 bytes allocated on this Mac)`, and the exit code is 2

##### Example: an upper limit that is not whole seconds is a usage error

- **GIVEN** a Dropbox folder with `a.pdf` online-only and `DROPBOX_FIX_READ_MAX=10m`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 64, stderr has the usage text, and no file is read

##### Example: a signal while a read is being started

- **GIVEN** a Dropbox folder with `a.pdf` online-only, a policy of `on`, a `dd` stub that records its pid and sleeps, and a `BASH_ENV` file whose DEBUG trap sends SIGTERM to `download` right before the line that records the read's process id, once the stub is running
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the trap sent the signal, the exit code is 143, it ends within 8 seconds, no summary is printed, and no `dd` stub is still running

##### Example: a block count that is not a whole number counts as no growth

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, `good.pdf` (2000 bytes, 3 allocated blocks) whose read returns and leaves it online-only, `odd.pdf` (2000 bytes) whose read never returns and whose `%b` prints `12a`, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started; `good.pdf` comes first (the scan sorts the paths by name)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr reads `good.pdf` first, has exactly one line `  stopped after 2s with no growth for 2s (0 of 2000 bytes allocated on this Mac)` and has neither `value too great` nor `syntax error`, stdout contains `still_online_only_allocated_bytes=1536` (`odd.pdf` adds 0 and the sum is kept), and the exit code is 2

##### Example: a slow stat does not stretch the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=3`, `DROPBOX_FIX_READ_MAX=60`, `still.pdf` whose read never returns and whose allocated blocks do not change, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and each of its `%b` reads three seconds (a slow `stat`; the one before the read starts does not count toward the limits), and that waits before each sample until the read of that file has started, and that counts the samples
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `read_one` takes exactly one `%b` sample of `still.pdf` (one poll, not three: the clock is at four seconds, one past the wait), stderr has exactly one stop line, which starts with `  stopped after 4s with no growth for 3s`, and the exit code is 2

##### Example: a clock exactly at the wait has not passed it

- **GIVEN** `DROPBOX_FIX_READ_WAIT=4`, `DROPBOX_FIX_READ_MAX=60`, `edge.pdf` (3000 bytes) whose read never returns and whose allocated blocks do not change, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample three seconds, and that waits before each sample until the read of that file has started (the first check finds the clock at four seconds and one poll, the second at eight and two)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `read_one` takes exactly two `%b` samples of `edge.pdf`, stderr has exactly one stop line, which is `  stopped after 8s with no growth for 4s (0 of 3000 bytes allocated on this Mac)`, and the exit code is 2

##### Example: a clock one second ahead of the polls reports the polls

- **GIVEN** `DROPBOX_FIX_READ_WAIT=1`, `DROPBOX_FIX_READ_MAX=60`, `edge.pdf` (3000 bytes) whose read never returns and whose allocated blocks do not change, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample one second, and that waits before each sample until the read of that file has started (the read is stopped after one poll, with the clock at two seconds)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one stop line, which is `  stopped after 1s with no growth for 1s (0 of 3000 bytes allocated on this Mac)`, and the exit code is 2

##### Example: a clock two seconds ahead of the polls reports the clock

- **GIVEN** the same as the Example above but with a `%b` sample that takes two seconds (the read is stopped after one poll, with the clock at three seconds)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one stop line, which is `  stopped after 3s with no growth for 1s (0 of 3000 bytes allocated on this Mac)`, and the exit code is 2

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

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=4`, `grow.pdf` whose read never returns and whose allocated blocks grow by one at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one stop line, which starts with `  stopped after 4s at the upper limit`, the run takes four to ten seconds of wall time, stdout contains `still_online_only=1`, no read process is left running, and the exit code is 2

##### Example: the blocks are read once after each pause

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=4`, `grow.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `stat -f %b` reads the blocks of `grow.pdf` exactly four times between the start of its read and its end, once after each of the four pauses, stderr has exactly one stop line, which starts with `  stopped after 4s at the upper limit`, and the exit code is 2

##### Example: an upper limit below the wait counts as the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=3`, `DROPBOX_FIX_READ_MAX=1`, `grow.pdf` whose read never returns and whose allocated blocks grow by one at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line that starts with `  stopped after 3s at the upper limit` (not after one), the run takes three seconds or more, and the exit code is 2

##### Example: a read that grows and then stops is stopped after the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, `stall.pdf` whose read never returns and whose allocated blocks grow at its first two `%b` reads after its read starts and then stay the same, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one stop line, which starts with `  stopped after 4s with no growth for 2s` (the wait counts from the last growth, at 2 seconds, not from the start), none that contains `at the upper limit`, the run ends within 20 seconds of wall time, and the exit code is 2

##### Example: a slow stat does not stretch the upper limit

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=3`, `slowstat.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample three seconds (a slow `stat`), and that waits before each sample until the read of that file has started, and that counts the samples
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `read_one` takes exactly one `%b` sample of `slowstat.pdf` (one poll, not three), stderr has exactly one stop line, which starts with `  stopped after 4s at the upper limit`, and the exit code is 2

##### Example: a clock exactly at the upper limit has not passed it

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=4`, `edge.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample three seconds, and that waits before each sample until the read of that file has started (the first check finds the clock at four seconds and one poll, the second at eight and two)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `read_one` takes exactly two `%b` samples of `edge.pdf`, stderr has exactly one stop line, which starts with `  stopped after 8s at the upper limit`, and the exit code is 2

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

- **GIVEN** `quick.pdf` online-only whose read makes it local, and a `BASH_ENV` file that lets the read end only after `read_one`'s loop has seen it running and before its first one-second pause, and lets `read_one` go on only once the read has ended (for `read_one` this is a read that ends during the pause: its next look at the read is the check after the pause)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** no `%b` read of `quick.pdf` happens after its read ended, stdout contains `downloaded=1`, and the exit code is 0


<!-- @trace
source: idd-66-fix1
updated: 2026-12-20
code:
  - CHANGELOG.md
  - CLAUDE.md
  - README.md
tests:
  - tests/test_local.sh
-->

---
### Requirement: download stops after three consecutive timed-out reads

When three reads in a row time out, `download` SHALL stop the whole run without reading further files, SHALL print `stopped=timeouts` before the counts, SHALL list every file still online-only, and SHALL exit 2. A read that finishes resets the count.

#### Scenario: an offline Mac

- **WHEN** every read times out
- **THEN** the run ends after the third timed-out read and the exit code is 2

##### Example: offline run stops after three timeouts

- **GIVEN** `DROPBOX_FIX_READ_WAIT=1` and five online-only files `c1.pdf` to `c5.pdf` whose reads never return
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** exactly three reads are started, stdout contains `stopped=timeouts`, `downloaded=0`, `still_online_only=5` and five `online_only_file=` lines, no read process is left running, and the exit code is 2

---
### Requirement: missing PATH is a usage error

`local-status` and `download` without a PATH argument SHALL print the usage text on stderr and exit 64.

#### Scenario: no argument

- **WHEN** either subcommand is called without PATH
- **THEN** it exits 64

##### Example: download with no argument

- **GIVEN** no PATH argument
- **WHEN** `dropbox-fix.sh download` runs
- **THEN** the usage text is printed on stderr and the exit code is 64

---
### Requirement: the materialization policy is read without changing it

`plugin/scripts/iopolicy.js` SHALL print exactly one word for the process that runs it: `default`, `off` or `on` for the values 0, 1 and 2 of `getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS)`, and `unknown` for any other value or when the call cannot be made. It SHALL NOT call `setiopolicy_np`.

#### Scenario: reading the policy

- **WHEN** `osascript -l JavaScript plugin/scripts/iopolicy.js` runs
- **THEN** it prints one of `default`, `off`, `on`, `unknown` and leaves the policy as it was

##### Example: one word, no setter

- **GIVEN** the script `plugin/scripts/iopolicy.js`
- **WHEN** a test runs it with the real `osascript` and reads its source
- **THEN** its output is one line equal to `default`, `off`, `on` or `unknown`, and the source does not contain `setiopolicy_np`

---
### Requirement: download reads nothing when the materialization policy is off or default

When PATH holds at least one online-only file and `iopolicy.js` prints `off` or `default`, `download` SHALL read no file, SHALL print `materialize_policy=<value>` on stdout and one line on stderr saying that this process cannot make File Provider download a file, and SHALL exit 5. The check SHALL run after the `online_only=0` check and before the free-space check. `default` follows the system default, which `man getiopolicy_np` gives as OFF. For `on` and `unknown`, `download` SHALL behave as before.

#### Scenario: policy off stops download before any read

- **WHEN** `download` runs with online-only files and the policy is `off`
- **THEN** no file is read and the exit code is 5

##### Example: two online-only files, policy off

- **GIVEN** a Dropbox folder with `a.pdf` and `sub/b.docx` online-only, where reading a file would clear its `dataless` flag, and a materialization policy of `off`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stdout contains `materialize_policy=off`, stderr is not empty, the stubbed read records no calls, both files stay `dataless`, and the exit code is 5

##### Example: policy unknown still downloads

- **GIVEN** a Dropbox folder with `a.pdf` online-only, where reading a file clears its `dataless` flag, and a materialization policy of `unknown`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `a.pdf` is read once, stdout contains `downloaded=1` and `still_online_only=0`, and the exit code is 0

##### Example: policy default

- **GIVEN** a Dropbox folder with `a.pdf` online-only, where reading a file would clear its `dataless` flag, and a materialization policy of `default`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stdout contains `materialize_policy=default`, the stubbed read records no calls, and the exit code is 5

##### Example: policy on downloads

- **GIVEN** a Dropbox folder with `a.pdf` online-only, where reading a file clears its `dataless` flag, and a materialization policy of `on`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `a.pdf` is read once, stdout contains `downloaded=1` and `still_online_only=0`, and the exit code is 0

---
### Requirement: download stops after three consecutive fast failures

`download` SHALL count a read as a fast failure when the read ends with an error that is not a timeout, within two seconds, and the file is still online-only afterwards. After three fast failures in a row it SHALL stop reading, leave the remaining files unread, print `stopped=fast_failures` before `downloaded=`, print one line on stderr saying that the reads are being refused rather than timing out, and exit 2. A read that makes its file local or times out SHALL reset the count.

#### Scenario: Dropbox refuses every read

- **WHEN** `download` runs and each read fails at once while the file stays online-only
- **THEN** it stops after the third such read

##### Example: four files refused

- **GIVEN** a Dropbox folder with `a.pdf`, `b.pdf`, `c.pdf` and `d.pdf` online-only, a materialization policy of `on`, and reads of all four failing at once
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stdout contains `stopped=fast_failures` and `still_online_only=4`, exactly three reads are recorded, stderr is not empty, and the exit code is 2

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

---
### Requirement: download-via-terminal runs download from a private run folder

`dropbox-fix.sh download-via-terminal PATH` SHALL accept PATH under the same rules as `download` (exit 1 otherwise) and SHALL print the usage text and exit 64 without PATH. `DROPBOX_FIX_OSA_WAIT` (default 60) and `DROPBOX_FIX_PAUSE` (default 180) SHALL each be 1 to 5 digits when set, an empty value included; otherwise it SHALL print the usage text and exit 64. When there is no tool to use it SHALL exit 10, and when the pinned tool is installed but its checked copy could not be prepared it SHALL exit 1 (the tool requirement tells the two apart); otherwise it SHALL run `dropbox-run launch` and exit with its status. When PATH holds no online-only file it SHALL print `online_only=0` and exit 0 without calling `osascript`; when free space is smaller than the online-only total it SHALL exit 4, and when the scan cannot read every file it SHALL exit 7, in both cases without calling `osascript`. Its contract: what it hands over and everything the run writes (work lists, output, messages, the stop reason, the `osascript` error text) stay in the run folder it creates inside `$HOME/.local/state/mac-dropbox/runs`; the lock and `last-read` stay in the runs folder. `launch` SHALL resolve `$HOME` to its physical path once, split it on the byte `/` (never on characters, so that a name starting with a combining mark stays a level of its own), and open every level of that path from `/`, and below it to the runs folder, by descriptor (`openat` with `O_DIRECTORY` and `O_NOFOLLOW`), each relative to the descriptor of the level above and checked through its own descriptor before the next is opened or created, so that nothing is created under a level that fails and no level is looked up again by name: every level of `$HOME` and below it up to `mac-dropbox` SHALL be owned, by user id, by the current user or root, not writable by its group or others unless the sticky bit is set, and its ACL, read with `acl_get_fd_np`, SHALL hold only entries whose tag is deny (deny-only entries are accepted, as the maintainer decided on 2026-12-06, because a deny entry only takes rights away and macOS commonly gives home folders `group:everyone deny delete`); an allow entry, an entry of any other tag, or an ACL that cannot be read SHALL fail the level. No level may be a symbolic link. A missing level below `$HOME` SHALL be created with mode 700 (`mkdirat`, then set to exactly 0700 whatever the umask); one created at the same moment by another launcher is accepted when it then passes the check. `dropbox-run` SHALL set its own umask to 077 before it does anything else, for every subcommand, so that a folder or a lock file it has just created can be opened again whatever umask it was started with, one that takes the owner's own bits away included (with umask 0700 a new folder would otherwise be mode 000 and could not be opened; with umask 0200 a new `lock` would be mode 400 and could not be opened for writing the next time); nothing that already exists is changed. The runs folder and the run folder SHALL be owned by the current user, have the whole mode (sticky and set-id bits included) exactly 0700 and have no ACL entry at all; the mode of an existing folder is never changed. When a check fails it SHALL say on stderr which level and why and exit 1 without calling `osascript`. Only other accounts are guarded against, and processes of the current user are trusted. The lock is the regular file `runs/lock` of the current user, mode 600 when created; it is held with `flock` by the runner and by the processes it starts, and the kernel releases it when the last of them ends, so a lock is never left behind and is never removed by any subcommand. `launch` SHALL try the lock without waiting before it creates a run and again just before it calls `osascript` (removing the run it made), releasing it at once; when it is held it SHALL say on stderr that another Terminal download, or a read it started, is still running, name the run recorded in the lock file when it is 8 letters or digits, say that the lock is released when they end, and exit 9 without calling `osascript`. A `lock` that is not a regular file of the current user SHALL exit 1. The run folder is named by an 8-character run id of letters and digits; `launch` SHALL create it with `mkdirat` mode 0700, then write the marker file `mac-dropbox-run` and copies, taken at that moment, of `dropbox-fix.sh`, `iopolicy.js` and of the `dropbox-run` binary itself, then run `/bin/bash -n` on the copy of `dropbox-fix.sh`, then run that copy's `preflight PATH` inside the run folder, in a process group of its own, which scans into `scan` there and removes it; when `launch` is interrupted during the scan, or the scan has printed more than 4096 bytes, it SHALL stop that whole process group within a bounded time (TERM to the group, then KILL to the group), so that nothing the scan started (`find`, `stat`) goes on after the run was removed; on more than 4096 bytes it SHALL do so at once and read nothing more, whether the scan is still running or has ended, and exit 1; when a signal is taken after the scan's leader has already ended, it SHALL send KILL to whatever is left of that group before it removes the run; when `preflight` reports `online_only=0`, exits 4, 7 or 1, `launch` SHALL remove the run and print or exit the same. It SHALL then write `path` (the physical PATH, NUL-terminated, byte for byte) and `pause` (one line); the marker, `path`, `pause` and the two script copies SHALL be mode 400 and the binary copy mode 500, so that editing or updating the plugin while a download runs does not change what the run executes. When any of this fails, or the copy of `dropbox-fix.sh` does not pass `bash -n`, it SHALL remove the run folder, print a reason on stderr and exit 1 without calling `osascript`. It SHALL run `/usr/bin/osascript -`, by that full path and not through `PATH` (a folder on `PATH` that another account can write to has no say in what asks Terminal; `DROPBOX_FIX_OSASCRIPT`, when it holds an absolute path, replaces it, which is how the tests put a stand-in there), with a fixed AppleScript on standard input and exactly two arguments, the run's copy of `dropbox-run` and the run folder, built into the Terminal `do script` command with `quoted form of` and the word `run` between them, so that neither PATH nor the run folder appears in the AppleScript source. Terminal runs that command with the user's own shell, and the quoting is that of a POSIX shell: fish reads a backslash inside single quotes differently, an interactive tcsh an exclamation mark. When the physical path of the run folder holds a backslash, an exclamation mark or a control character, `launch` SHALL therefore remove the run, say on stderr that the home folder's path holds one of these and that Terminal was not asked, and exit 1 without calling `osascript`; it SHALL check this only once the scan has found something to hand over, so every outcome of the scan (`online_only=0`, exit 4, exit 7) is the same with such a path. On success it SHALL print `run_id=<id>` and exit 0; when that line cannot be written it SHALL print the id on stderr and exit 1. When `osascript` exits non-zero it SHALL claim the run for cancelling as `terminal-cancel` does; when the claim is cancel it SHALL remove the run as far as `terminal-cancel` can, print a reason on stderr and exit 6 without printing `run_id=`; when the runner has the claim it SHALL print `run_id=<id>` and exit 0; otherwise it SHALL print `run_id=<id>` and exit 6. When `osascript` has not ended within `DROPBOX_FIX_OSA_WAIT` seconds it SHALL stop it within a bounded time (TERM, then KILL), say on stderr whether it stopped, print `run_id=<id>` and exit 6. `launch` SHALL set an ignored SIGINT, SIGTERM or SIGHUP back to its default, block the three from its start and look for them at fixed points (between steps, at least every 200 ms while it waits for a child, and again after a child has ended or been stopped, before its result is acted on), ignore SIGPIPE and check every write; the processes it starts SHALL get an empty signal mask. A closed standard descriptor SHALL be filled with `/dev/null` opened read-only before anything else is opened, so that no file lands on it and a write to a closed standard output still fails. A script that could not be written to `osascript` SHALL count as an `osascript` failure even when `osascript` exits 0; `launch` SHALL close its own copy of the read end of that pipe before it writes the script, so that the write fails when `osascript` has already closed its standard input instead of succeeding into a pipe nobody reads (a write that succeeds says the script is in the pipe, not that `osascript` read it). A signal that is already waiting SHALL decide the exit code before anything else does: before a held lock is reported at the first check (128 plus the signal number, not 9); on every way out between creating the run and asking Terminal (a held lock at the second check, a copy or a start that fails, the `bash -n` check, the scan and its results, `online_only=0` included), each of which removes the run first; when a step on the way to starting `osascript` fails (the pipe, the `osa.err` file, the start itself); once more after `osascript` has been started and before the script is written to it, where `osascript` is stopped and, when it has stopped, the run is removed and Terminal was asked for nothing; and while an `osascript` error is being handled, where what was done to the run is still said on stderr and its id still printed. Every removal of a run by `launch` SHALL happen under the run lock (`flock` on the run folder, see the runner requirement); when that lock cannot be taken, for any reason other than an interrupted call, nothing is removed or claimed and stderr says the run folder was left in place; after an `osascript` error or a signal while asking Terminal, stderr SHALL say that the run could not be locked and was left as it is (not that its claim is of another kind, which was never looked at), name `terminal-result` and `terminal-cancel`, and the run id SHALL be printed. A signal that arrives before `osascript` is started SHALL remove the run, and stderr SHALL say `interrupted; the run was removed` only when the removal succeeded; when it did not, stderr SHALL say that Terminal was not asked and that the run folder could not be removed; this holds as well when the scan has answered `online_only=0` and the signal is found after the run was removed or could not be: the exit code is 128 plus the signal number, `online_only=0` is not printed, and stderr says which of the two happened; one that arrives while `osascript` runs or after SHALL cancel the run when it can and otherwise print `run_id=<id>`; it SHALL then exit 128 plus the signal number.

#### Scenario: download handed to Terminal.app

- **WHEN** `download-via-terminal` runs on a folder with online-only files and enough space
- **THEN** it starts one `osascript` with a fixed script, prints `run_id=`, and reads no file itself

##### Example: nothing online-only, no Terminal

- **GIVEN** a Dropbox folder whose files are all local
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** stdout is `online_only=0`, the stubbed `osascript` records no Terminal call, the runs folder holds no run, and the exit code is 0

##### Example: too little space, no Terminal

- **GIVEN** online-only files totalling 1500 bytes and 1 KB available
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** stderr names 1024 and 1500, the stubbed `osascript` records no Terminal call, the runs folder holds no run, and the exit code is 4

##### Example: AppleScript source holds no path

- **GIVEN** a Dropbox folder named `it's $(x) a` holding an online-only file `b'c d.pdf`, and an `osascript` stub that records its arguments and standard input and exits 0
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 0, stdout has an 8-character `run_id=`, the stub was called once and received exactly `-`, `<run folder>/dropbox-run` and `<run folder>`, its standard input contains `quoted form of`, `do script` and `" run "` and neither the folder name nor the run folder, the `path` file holds the folder, the run folder holds byte-identical copies of `dropbox-fix.sh`, `iopolicy.js` and the tool, the run folder is mode 700, `path` and the copy of `dropbox-fix.sh` are mode 400, the tool copy is mode 500, `pause` holds 180, there is no `scan` folder, and no file was read

##### Example: osascript refused

- **GIVEN** a Dropbox folder with one online-only file and an `osascript` stub that exits 1
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 6, stderr is not empty, stdout has no `run_id=`, and the runs folder holds no run

##### Example: osascript error after the run started

- **GIVEN** a Dropbox folder with one online-only file, a policy of `on`, and an `osascript` stub that runs `<tool> run <run folder>` and then exits 1
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 0, stdout has `run_id=`, and that run's `exit_code` holds 0

##### Example: osascript hangs

- **GIVEN** `DROPBOX_FIX_OSA_WAIT=2`, a Dropbox folder with one online-only file, and an `osascript` stub that records its pid and sleeps for 30 seconds
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** it ends within 10 seconds with exit code 6, stdout has `run_id=`, and the recorded stub process is no longer running

##### Example: interrupted while osascript runs

- **GIVEN** a Dropbox folder with one online-only file and an `osascript` stub that sleeps for 30 seconds
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs and receives SIGTERM two seconds later
- **THEN** it ends within 8 seconds with exit code 143, stderr says the run was cancelled, and the runs folder holds no run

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
- **THEN** the exit code is 1, stderr says the copy does not parse, the stubbed `osascript` records no Terminal call, and the runs folder holds no run

##### Example: a trailing newline is kept

- **GIVEN** a Dropbox folder holding an online-only file named `b.pdf` followed by a newline and another online-only file named `b.pdf`
- **WHEN** `dropbox-fix.sh download-via-terminal` runs on the path of the first one
- **THEN** the exit code is 0, reading the run folder's `path` file up to a NUL succeeds, and it holds that path with its trailing newline

##### Example: any ACL entry on the runs folder is refused

- **GIVEN** a Dropbox folder with one online-only file, a run created by `download-via-terminal`, and then the ACL entry `everyone deny delete` on the `runs` folder
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` and `dropbox-fix.sh terminal-result <id>` run
- **THEN** both exit 1, the stubbed `osascript` records no further Terminal call, and the same `terminal-result` exits 0 again once the entry is removed

##### Example: a second Terminal download is refused while the lock is held

- **GIVEN** a Dropbox folder with one online-only file and a process that holds `flock` on `runs/lock`, whose content is `held0001 123`
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs, and again after that process ends
- **THEN** the first exits 9, stderr names `held0001` and says the lock is released when they end and gives no `rm` command, the stubbed `osascript` records no Terminal call, and the runs folder holds only `lock`; the second exits 0

##### Example: a group-writable folder on the way is refused

- **GIVEN** a Dropbox folder with one online-only file and `~/.local` with mode 775
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr names `.local` as changeable by another account, the stubbed `osascript` records no Terminal call, and `~/.local` holds nothing

##### Example: a linked level is refused

- **GIVEN** a Dropbox folder with one online-only file and `~/.local/state/mac-dropbox` as a symbolic link to an empty mode-700 folder elsewhere
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr names a symbolic link, the folder elsewhere is still empty, and the stubbed `osascript` records no Terminal call

##### Example: a deny-only ACL on the home folder is accepted

- **GIVEN** a Dropbox folder with one online-only file and the ACL entry `group:everyone deny delete` on the home folder
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs, and again after the entry `everyone allow add_file` replaces it
- **THEN** the first exits 0 with one Terminal call, the second exits 1 with no further call, and an allow entry that cannot be set while the deny entry could fails the test

##### Example: the path handed to Terminal is physical

- **GIVEN** a Dropbox folder with one online-only file and a home folder whose path differs from its physical path
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 0 and the third argument given to the stubbed `osascript` is the run folder under the physical path of the runs folder

##### Example: a lock taken during the scan is seen before Terminal

- **GIVEN** a Dropbox folder with one online-only file and a `find` that starts a background process holding `flock` on `runs/lock` while it lists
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

##### Example: ACL entries are read by tag

- **GIVEN** folders whose ACLs, set with `acl_set_fd_np`, hold no entry, one deny entry with no permission bits, one deny and one allow entry, and one allow entry
- **WHEN** `DropboxRunCore` checks each as a level on the way and as the runs folder
- **THEN** on the way the first two pass and the others fail; as the runs folder only the first passes

##### Example: a broken pipe on standard output

- **GIVEN** a Dropbox folder with one online-only file
- **WHEN** `download-via-terminal <folder>` runs with its standard output a pipe whose reader has closed it
- **THEN** the exit code is 1 and stderr contains `run_id=`

##### Example: a restrictive umask

- **GIVEN** a Dropbox folder with one online-only file and no `~/.local`
- **WHEN** `download-via-terminal <folder>` runs with umask 0177
- **THEN** the exit code is 0 and `~/.local` and the run folder are mode 700

##### Example: a name that starts with a combining mark is a level of its own

- **GIVEN** a group- and other-writable folder `x` whose child's name starts with U+0301 and holds the home folder
- **WHEN** `DropboxRunCore` opens the runs folder from that home folder
- **THEN** it refuses, names `/x` as changeable by another account, and creates nothing under the home folder

##### Example: a umask that takes the owner's bits away

- **GIVEN** a Dropbox folder with one online-only file, a policy of `on`, and no `~/.local`
- **WHEN** `download-via-terminal <folder>`, the runner and `terminal-result` run with umask 0700; and, in another home folder, `download-via-terminal <folder>` runs twice with umask 0200
- **THEN** with 0700 the launch exits 0, `~/.local`, `~/.local/state`, `~/.local/state/mac-dropbox`, `runs` and the run folder are mode 700, `lock`, `output` and `messages` are mode 600, and the result is read back with `exit_code=0`, `downloaded=1` and the progress line; with 0200 both launches exit 0 and `lock` is mode 600

##### Example: an interrupted scan leaves no process behind

- **GIVEN** a Dropbox folder with one online-only file and a `find` that records its pid and then sleeps for 60 seconds
- **WHEN** `download-via-terminal <folder>` runs and receives SIGTERM once `find` is running
- **THEN** it ends within 10 seconds with exit code 143, stderr says `interrupted; the run was removed`, the recorded `find` process is no longer running, nothing is printed on stdout, the stubbed `osascript` records no Terminal call, and the runs folder holds no run

##### Example: a signal that is waiting outranks a held lock

- **GIVEN** a Dropbox folder with one online-only file and a process that holds `flock` on `runs/lock`
- **WHEN** `dropbox-run launch` is started with SIGTERM blocked and already pending
- **THEN** the exit code is 143, not 9, the stubbed `osascript` records no Terminal call, and the runs folder holds only `lock`

##### Example: a script is not sent when nobody can read it

- **GIVEN** a pipe whose read end this process still holds, as after starting a child that has closed its standard input
- **WHEN** `DropboxRunCore` hands a script to that pipe
- **THEN** the hand-off reports failure and both ends are closed

##### Example: an osascript on PATH is not the one that asks Terminal

- **GIVEN** a Dropbox folder with one online-only file, `DROPBOX_FIX_OSASCRIPT` unset (and, a second time, set to the relative name `osascript`), a recording `osascript` stub first on `PATH`, and a sandbox profile that forbids starting `/usr/bin/osascript`
- **WHEN** `download-via-terminal <folder>` runs under that profile
- **THEN** the stub records no call, the exit code is 6, stderr says Terminal was not asked, no `run_id=` is printed and the runs folder holds no run; where the sandbox cannot be used the test is skipped

##### Example: osascript is run by its full path

- **GIVEN** `DROPBOX_FIX_OSASCRIPT` unset, set to `osascript`, set to the empty string, and set to `/tmp/stand-in`
- **WHEN** `DropboxRunCore` decides which `osascript` to start
- **THEN** it is `/usr/bin/osascript` for the first three and `/tmp/stand-in` for the last

##### Example: a scan that prints without end is stopped

- **GIVEN** a Dropbox folder with one online-only file and a script whose `preflight` starts a child that ignores SIGPIPE, records its own pid and the child's, and only then prints without end, as the child does once the pids are recorded
- **WHEN** `dropbox-run launch --script <that script>` runs
- **THEN** it ends within 15 seconds with exit code 1, stderr says the scan printed more than expected, nothing is printed on stdout, the stubbed `osascript` records no Terminal call, the runs folder holds no run, both pids were recorded, and neither the script nor its child is still running

##### Example: a scan whose leader has ended leaves nothing behind

- **GIVEN** a Dropbox folder with one online-only file and a script whose `preflight` starts a child and exits 0 only after the child has recorded that it stopped the launcher; the child keeps the scan's pipe open without writing, records its pid, stops the launcher with SIGSTOP, waits until the scan's leader is a zombie (ended and not yet reaped), records that state, sends SIGTERM to the launcher and lets it continue
- **WHEN** `dropbox-run launch --script <that script>` runs
- **THEN** the recorded state of the leader is a zombie, the exit code is 143, stderr says `interrupted; the run was removed`, the recorded child is no longer running, the stubbed `osascript` records no Terminal call, and the runs folder holds no run

##### Example: an interrupted launch says what happened to the run

- **GIVEN** a Dropbox folder with one online-only file, a runs folder that carries the user append-only flag (a run can be made in it and not removed), and a `find` that sends SIGTERM to the launcher and then sleeps
- **WHEN** `download-via-terminal <folder>` runs
- **THEN** the exit code is 143, stderr says that Terminal was not asked and that the run folder could not be removed and does not say `interrupted; the run was removed`, the run folder is still there, nothing is printed, and the stubbed `osascript` records no Terminal call

##### Example: an interrupted launch with nothing to download says what happened to the run

- **GIVEN** a Dropbox folder whose files are all local, and a `find` that starts a process which holds `flock` on the run folder until a marker file appears, so that the launcher waits when it removes the run
- **WHEN** `download-via-terminal <folder>` runs, receives SIGTERM once the scan's shell has ended and while the launcher waits for that lock, and the marker file is made
- **THEN** the scan's shell had ended before the signal was sent, the exit code is 143, `online_only=0` is not printed, stderr says `interrupted; the run was removed`, the runs folder holds no run, and the stubbed `osascript` records no Terminal call

##### Example: a home folder whose path a shell may read differently is not handed to Terminal

- **GIVEN** a home folder whose name holds a backslash, with a Dropbox folder holding one online-only file; the same when that file is not online-only; a home folder whose name holds an exclamation mark, with one online-only file; and the same in a home folder with neither
- **WHEN** `download-via-terminal <folder>` runs for each
- **THEN** the first exits 1, prints nothing, says the home folder's path holds a backslash and that Terminal was not asked, the stubbed `osascript` records no call and no run is left; the second prints `online_only=0` and exits 0; the third exits 1 and names the exclamation mark, with no Terminal call; the last exits 0 with one Terminal call

---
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

---
### Requirement: terminal-result reports a run by its id

`dropbox-fix.sh terminal-result RUN_ID [SECONDS]` SHALL print the usage text and exit 64 when RUN_ID is not 8 ASCII letters or digits, or when a given SECONDS is not 1 to 5 digits (SECONDS defaults to 0 only when omitted). When there is no tool to use it SHALL exit 10, and when the pinned tool is installed but its checked copy could not be prepared it SHALL exit 1; otherwise `dropbox-run result` SHALL locate the run through the runs folder checked by descriptor exactly as for `download-via-terminal` (the levels on the way included) without creating any folder or changing any mode (no runs folder means exit 1), and SHALL exit 1 without removing anything when the run folder does not meet the contract (a symbolic link, not owned by the current user, not mode 700, or any ACL entry), or lacks a regular, non-link marker file. It SHALL set an ignored SIGINT, SIGTERM or SIGHUP back to its default and block the three from its start; it SHALL wait at most SECONDS seconds for `exit_code`, stopping early when the run is cancelled and looking for a signal at least every 100 ms, and a signal SHALL end it with 128 plus the signal number, nothing printed and the run untouched (for a signal while it prints, see below); when the run folder disappears while it waits it SHALL say so on stderr and exit 1. Without `exit_code` it SHALL print `started=yes` when `claim` points to `runner` (followed by `interrupted=yes` when `pid` holds 1 to 10 digits that are a process id above 0 and name a process that no longer exists, with a note on stderr that the lock is released when the reads it started end), otherwise `started=no` (and `cancelled=yes` when `claim` points to `cancel`), then `finished=no`, and exit 0. Whether the runner's process exists is judged from the content of `pid` as it was read under the lock in the last look, never from a read outside the lock. When that process no longer exists (only "no such process" means that; a probe that is denied says nothing) it SHALL then look once more, under the run lock and in the same way as below, and report what that look finds: a runner publishes its status before it ends, so what is seen after it was gone is final. A run that has its status is reported as finished; a run whose folder is gone is exit 1 (removed by another result or a cancel); a run without a claim is reported as not started (the runner gave it back); only a run that still has the claim of its runner and no status is reported as interrupted. The two steps SHALL be in this order: in the other one a runner that finished between them would be reported as interrupted. When the process still exists, the report is what the last look found, also when another `terminal-result` removes the run after that look. Every lookup of a name SHALL tell three results apart, found, absent (only "no such file") and failed: when `exit_code`, the run folder, `claim` (its lookup or the reading of the link, for a run that has finished as well as for one that has not), `pid` of a run claimed by a runner, `output` or `messages` cannot be looked up for any other reason, it SHALL say on stderr which one cannot be checked, keep the run and exit 1, and never take the name as absent; a claim that cannot be read is not reported as `started=no`. With `exit_code` it SHALL exit 1 and keep the folder when `exit_code` is a symbolic link, not a regular file, unreadable, or not one or more digits optionally followed by newlines (the digits are printed as they are written and never used as a number, so neither their count nor the size of the file has a limit), or when `output` or `messages` exists but is not a regular file or cannot be read, or `output` is missing (neither file has a size limit); it SHALL read `exit_code`, `output` and `messages` to their end while holding the run lock, the lock under which a run is removed, so that another `terminal-result` of the same run cannot remove one of them between two of these reads; when the lock cannot be taken, or `exit_code` is gone once it is held (another result read and removed the run meanwhile), it SHALL say so on stderr, print nothing and exit 1. The looks that decide whether the run has finished are under the same lock: `exit_code`, `claim`, `pid` and the run folder's entry in the runs folder SHALL be looked at together while holding the run lock; when the folder is gone (another `terminal-result` or a `terminal-cancel` removed the run while this one waited for the lock) it SHALL say on stderr that the run was removed by another result or a cancel while this one was reading it, print nothing and exit 1, so a run that is being removed is never reported as unfinished or interrupted. An empty `pid` or `exit_code` counts as none: they are written under the run lock or renamed into place when written, so an empty one was left by a runner that was killed. A run whose `claim` points to `runner` and that has neither `pid` nor `exit_code` is not a run in progress (a runner writes its claim and its process id in one step under the run lock, and only a removal takes the process id away; what is left is a removal that stopped at the marker, or a runner that could write neither its process id nor a refusal and could not take its claim back either): it SHALL say on stderr that nothing is running the run and that `terminal-cancel` removes what is left, print nothing, not wait, and exit 1. Every time it takes the run lock (for these looks, for reading the result and for the removal) it SHALL try every 50 ms without blocking for at most 10 seconds, measured on a monotonic clock, looking for SIGINT, SIGTERM and SIGHUP between tries and once more right after a try that took the lock (a signal found then gives the lock back, nothing is done under it, and it counts as an interruption also when the 10 seconds have passed). While it prints, a result or a state with its note on stderr, or says that it could not, SIGINT, SIGTERM and SIGHUP SHALL have their default action: one that is already waiting ends it before the first byte, and one that arrives later ends it at once, wherever it is in the printing, a write into a pipe that nobody reads included. The run is not touched before everything has been printed, so after such an end, when what was printed may be incomplete, it can be read again; the tool removes its private copy before it prints, because a process ended that way removes nothing. A try that takes the lock only after it has had to wait and after the 10 seconds have passed (the process was not run for a while) gives the lock back as well and counts as a lock that is still held. A signal found between the tries or after one ends it with 128 plus the signal number, nothing printed and the run untouched, with one exception: while it waits for the lock of the removal the result is already printed, so a signal there leaves the run to be read again and the exit code is 0. When the lock is still held after that time it SHALL say on stderr that the run is locked by another `terminal-result` or `terminal-cancel`, in a message whose last words are `; ask again`, change nothing and exit 1 (when this happens for the removal, the result is already printed: the exit code is 0 and the run is left to be read again). SECONDS bounds the waiting for a result only: time spent waiting for the run lock is not counted in it, so one call takes at most about SECONDS seconds plus up to 10 seconds for each time it takes the lock (at most four times in a call without SECONDS: for the look, for the look after the runner was gone, for the reading of the result, and for the removal; with SECONDS, once more for every look, one a second); how long the printing takes depends on the reader and has no limit; when the lock cannot be taken at all it SHALL say so, print nothing and exit 1. It SHALL then write the pieces one after another without joining them into one copy (so a large result is held in memory once; the stop reason is found by walking the output once without a list of its lines, and its value is compared as bytes with the four known reasons, never decoded, whatever its length), printing `started=yes`, `finished=yes`, `exit_code=<n>`, `stopped=<reason>` when a line of `output` starts with `stopped=` (the first such line; the reason as written when it is `timeouts`, `fast_failures`, `fileproviderd_restarted` or `read_not_stopped`, otherwise `unknown`, an empty value included), the line `--- download output ---`, the content of `output` unchanged, a newline when the output is not empty and does not end with one, the line `--- download messages ---`, the content of `messages` unchanged, then, only when every one of these writes succeeded, remove the run as `terminal-cancel` does (under the run lock, looking at everything before removing anything), and exit 0; when the run lock cannot be taken for the removal, or the removal removes nothing or leaves something, the result has been printed all the same, stderr says what was left and the exit code is 0. The run can then be read again by its id when nothing was removed, and when the removal failed before the three result files, which are removed after everything else of the run; when it fails at one of the three result files (`messages`, then `output`, then `exit_code`), stderr names the file and reading the same result again is not promised; when a write fails it SHALL say so on stderr, keep the run and exit 1. It SHALL write no file outside the run folder while doing so.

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

##### Example: a probe that is denied says nothing

- **GIVEN** a run with the claim of a runner, no status, and a `pid` that holds 1, a process this account may not signal
- **WHEN** `terminal-result <id>` runs
- **THEN** it prints `started=yes` and `finished=no`, not `interrupted=yes`, and exits 0

##### Example: an empty status is none

- **GIVEN** a run with the claim of a runner, the `pid` of a process that has ended, and an empty `exit_code`
- **WHEN** `terminal-result <id>` runs
- **THEN** it prints `started=yes`, `interrupted=yes` and `finished=no` and exits 0

##### Example: a state is not held by a full stderr

- **GIVEN** the run of the example before, and a full pipe that nobody reads as standard error; and the same with a standard output whose reader has gone
- **WHEN** `dropbox-run result <id>` runs and receives SIGTERM, in the first case once its state has come through
- **THEN** both were still running, held by the write to standard error, and are ended by SIGTERM within three seconds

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

---
### Requirement: terminal-cancel cancels a run that has not started

`dropbox-fix.sh terminal-cancel RUN_ID` SHALL exit 10 when there is no tool to use and 1 when the pinned tool is installed but its checked copy could not be prepared; otherwise `dropbox-run cancel` SHALL locate the run as `terminal-result` does. It SHALL set an ignored SIGINT, SIGTERM or SIGHUP back to its default and keep the three blocked for the whole of it, so that a cancel is never left half done. It SHALL look for a signal before it waits for the run lock, while it waits (the lock is tried every 50 ms without blocking for at most 10 seconds, looking for SIGINT, SIGTERM and SIGHUP between tries) and once more when it holds the lock, before it changes anything: a signal found at any of these points ends it with 128 plus the signal number and `interrupted; nothing was changed` on stderr, and nothing is changed, then or after the lock becomes free. When the lock is still held after that time it SHALL say that the run is locked by another `terminal-result` or `terminal-cancel`, that nothing was changed, and to ask again, and exit 1. When, holding the lock, it finds `claim` pointing to `runner` with neither `pid` nor `exit_code` (not a run in progress, see `terminal-result`), it SHALL remove the run as described below instead of reporting it as started, print no `cancelled=` line, say on stderr either that what was left of the run was removed or that it could not be removed, and exit 1. Holding the run lock (`flock` on the run folder, see the runner requirement) for the whole claim and removal, it SHALL create `claim` pointing to `cancel` with `symlinkat` only when no `claim` exists in any form, and SHALL then read the claim back exactly (a target with anything more than `cancel` or `runner` counts as other). When the run lock cannot be taken, for any reason other than an interrupted call, it SHALL change nothing, say so on stderr and exit 1. When `claim` is a link to `cancel` it SHALL remove the run, and it SHALL look at everything before it removes anything. The run's own entries are `path`, `pause`, `dropbox-fix.sh`, `iopolicy.js`, `dropbox-run`, `pid`, `pid.tmp`, `osa.err`, `output`, `messages`, `exit_code`, `exit_code.tmp`, the folders `scan` and `work`, `claim` and the marker. It SHALL remove nothing, say why on stderr and leave the run as it was (found by its id, with its claim) in each of these cases, a closed list: the run folder cannot be listed; it holds a name that is not one of the run's own; one of the run's files is not a regular file (a symbolic link in its place is not removed); `scan` or `work` is not a folder, cannot be opened or listed, or holds anything that is not a regular file; `claim` is not a symbolic link to `runner` or `cancel`; the marker is not a regular file; a name cannot be looked up for a reason other than not existing; or the runs folder, the run folder or any of these entries carries a file flag that forbids removing it (user or system immutable, user or system append-only). Otherwise it SHALL remove, all relative to the run folder's descriptor and in this order: the run's files other than the three result files, and the two folders; then `messages`, `output` and `exit_code`; then the marker; then `claim`; then the folder. When one of the first group cannot be removed all the same, it SHALL keep the result files, `claim` and the marker; when a result file cannot be removed it SHALL keep `claim` and the marker; when the marker cannot be removed it SHALL keep `claim`; and when `claim` cannot be removed the folder is left with it and without a marker, which no runner starts from. In this order a run is never left with its marker and without its claim, the one state a runner arriving late could claim, and nothing has to be put back. It SHALL then print `cancelled=yes` and exit 0, whether or not the removal was complete; a runner started later finds `claim` or no folder and reads nothing. When `claim` is a link to `runner` it SHALL print `cancelled=no` and `started=yes`, keep the folder and exit 0. When `claim` is anything else (a folder, or a link to anything else) it SHALL change nothing and exit 1.

#### Scenario: cancelling before Finder takes over

- **WHEN** `terminal-cancel` runs on a run that has not started and on one that has
- **THEN** the first is cancelled and removed, the second is reported as started and kept

##### Example: cancel before the runner starts

- **GIVEN** a run folder with the marker file and no `claim`
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs
- **THEN** stdout contains `cancelled=yes`, the folder no longer exists, and the exit code is 0

##### Example: cancel after the runner started

- **GIVEN** a run folder with the marker file, `claim` pointing to `runner` and `pid` naming a live process
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs
- **THEN** stdout contains `cancelled=no` and `started=yes`, the folder still exists, and the exit code is 0

##### Example: a cancel whose cleanup fails stays cancelled

- **GIVEN** a run folder with the marker and a `path` file that cannot be removed (immutable flag)
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs
- **THEN** the exit code is 0, stdout contains `cancelled=yes`, `claim` still points to `cancel`, and the marker is still there (the flag is seen before anything is removed)

##### Example: a claim that is a folder

- **GIVEN** a run folder with the marker and a folder named `claim`
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs
- **THEN** the exit code is 1, stdout has no `cancelled=` line, and the `claim` folder is still empty

##### Example: a cancel before the runner leaves no folder behind

- **GIVEN** a run created by `download-via-terminal`
- **WHEN** `terminal-cancel <id>` runs and then `<tool> run <run folder>` runs
- **THEN** the cancel prints `cancelled=yes`, the runner exits without error output, and the run folder does not exist

##### Example: an entry that is not the run's keeps the whole run

- **GIVEN** a run folder with the marker, a `path` file and a file that is not the run's
- **WHEN** `dropbox-fix.sh terminal-cancel <id>`, then `dropbox-fix.sh terminal-result <id>`, then `<tool> run <run folder>` run
- **THEN** the cancel exits 0, prints `cancelled=yes` and says on stderr that nothing of the run was removed; `claim` points to `cancel` and the marker, `path` and the other file are still there; `terminal-result` exits 0 and prints `cancelled=yes`; and the runner exits 0 and writes no `pid`

##### Example: a marker that cannot be removed keeps the claim

- **GIVEN** a run folder with a `path` file and a marker that carries the immutable flag
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs and then `<tool> run <run folder>`
- **THEN** the cancel exits 0 and prints `cancelled=yes`, `claim` still points to `cancel` after both, `path` is still there (the flag is seen before anything is removed), and the runner writes no `pid`

##### Example: a marker that cannot be unlinked keeps the claim

- **GIVEN** a run folder with a `path` file and a marker with an ACL entry that denies deleting it (it carries no flag, so the look at everything passes)
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs and then `<tool> run <run folder>`
- **THEN** the cancel exits 0, prints `cancelled=yes` and says the claim is kept; `claim` points to `cancel` and the marker is still there; and the runner writes no `pid`

##### Example: an interrupted cancel changes nothing

- **GIVEN** a run folder with the marker and no `claim`, and another process that holds `flock` on the run folder
- **WHEN** `dropbox-fix.sh terminal-cancel <id>` runs in the background and receives SIGTERM a second later; then runs once more, left alone; and the other process then lets go
- **THEN** the first was still running after that second and ends within a few seconds with exit code 143, nothing printed and stderr saying `interrupted; nothing was changed`; the second ends after 9 to 14 seconds with exit code 1, no `cancelled=` line and stderr saying nothing was changed and to ask again; and half a second after the lock is free the run still has its marker and no `claim`

---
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

---
### Requirement: the Terminal route uses a verified dropbox-run tool or none

`dropbox-fix.sh` SHALL find the `dropbox-run` tool for `download-via-terminal`, `terminal-result` and `terminal-cancel` in this order and nowhere else: `DROPBOX_FIX_TOOL` when it is set (an absolute path to an executable regular file; set but empty, or not absolute, is no tool; it is the development and test seam and, like `$HOME`, comes from the same user, who is trusted); otherwise the pin file `plugin/data/dropbox-run.pin`, which holds exactly the two lines `version=<1 to 3 dot-separated numbers>` and `sha256=<64 lowercase hex digits>`, together with `~/.local/share/mac-dropbox/bin/dropbox-run-<version>`, a regular file that is not a symbolic link. The installed file SHALL NOT be run where it lies: `dropbox-fix.sh` SHALL read it once into a new folder made with `mktemp -d` as `~/.local/share/mac-dropbox/tool.XXXXXX` (mode 700, owned by the current user), next to the installed file and not under `$TMPDIR` (the folders on the way to it are the ones the installed file already depends on, so a `$TMPDIR` that another account can write to has no say in which file is started after the check), reading at most one byte more than 64 MiB and stopping the read after 20 seconds, take the SHA-256 of that copy with `/usr/bin/shasum` (by its full path, not through `PATH`), and run the copy only when it equals the pinned one. Before the copy is made, every ACL entry of the new folder SHALL be removed (an entry inherited from the install folder could let another account add or take away a file in it after the check), and the folder SHALL be the current user's, not a symbolic link, and empty; the copy SHALL be created as a new file (noclobber). The process that reads the installed file SHALL be known to the exit cleanup, which kills it, so that a wrapper that ends while the read is blocked takes the read with it; a signal that arrives while that process is being started SHALL be kept until its process id has been recorded and handled then, so that there is no moment in which the wrapper ends with a helper it cannot stop; after the time limit the read is killed and not waited for; a copy larger than 64 MiB, a read that does not end in time, or a path that is not a regular file SHALL be refused with exit 10 and the copy removed (the type check and the read are two lookups of the path, not one descriptor: a file swapped in between is caught by the SHA-256, and the time limit keeps a FIFO from hanging the read); the copy and its folder SHALL be removed when the subcommand ends, whatever its outcome: by the wrapper as long as the tool has not been started, and by the tool itself once it runs (the wrapper names the folder in `DROPBOX_FIX_TOOL_COPY_DIR`; the tool removes it only when its last component starts with `tool.`, the folder it resolves to has a name that starts with `tool.` as well and the path does not end with a slash and names a folder itself and not a link (with a slash at its end a link would be looked through), it is the folder of the tool's own executable and it belongs to the current user, and leaves anything else alone; when the tool comes from `DROPBOX_FIX_TOOL` the wrapper SHALL unset `DROPBOX_FIX_TOOL_COPY_DIR` before the `exec`, whatever the caller's environment holds, so a development binary is never taken for a copy). The tool SHALL block SIGINT, SIGTERM and SIGHUP, and set an ignored one back to its default, as the first statement it runs, before it reads its arguments. A tool ended by SIGKILL, or by a signal that arrives after the `exec` and before that first statement (while the executable is being loaded), leaves the folder behind; once the copy has matched the pin and been made runnable, and not before, `dropbox-fix.sh` SHALL remove every folder named `tool.*` directly under `~/.local/share/mac-dropbox` (also when that path is a link to a folder) that belongs to the current user and was last modified more than a day ago (no subcommand runs that long from its copy; the runner runs from the copy in its run folder), other than its own copy folder, and nothing else. An invocation that ends with exit 10, or with exit 1 because the copy could not be prepared, removes nothing but its own copy folder; with `DROPBOX_FIX_TOOL` no copy folder is made and none is removed. A wrapper that bash itself started with SIGINT ignored (a command run in the background by a shell without job control) cannot catch SIGINT before the `exec` or anywhere in `install-tool`: bash does not let a trap replace a disposition it inherited as ignored, and only the tool sets it back. When the pinned tool is installed but its checked copy cannot be prepared, the subcommand SHALL exit 1, not 10, and SHALL say on stderr that the tool is installed, that nothing was run, and that this is not a case for `install-tool` or for the Finder route; these are exactly six cases: the private folder cannot be created; the folder that was created cannot be made the current user's alone (its ACL cannot be removed, it is not the current user's, it is a symbolic link, or it is not empty); the installed file cannot be read into the copy; the size of the copy cannot be read; the SHA-256 of the copy cannot be taken; the copy cannot be made mode 500. A size or a digest that could not be taken is not a size that is too large or a digest that differs: only what was measured is exit 10. Every exit 10 SHALL name the next step on stderr. For `download-via-terminal`: `install-tool` or the Finder route when the pinned tool is not installed, is not a regular file, is larger than the limit or does not match the pin, and the Finder route alone when there is no pin or `DROPBOX_FIX_TOOL` is not usable. For `terminal-result` and `terminal-cancel`, which have a run id, the Finder route SHALL NOT be named: the message SHALL say that this run cannot be read or cancelled without the tool, that it may still start or be reading, and not to download the same files in Finder, and SHALL end with `Run install-tool, then ask again` in the first group of cases and with `Report this message` in the second. The trust of the installed file is the trust of the plugin's own scripts, as the maintainer decided on 2026-12-06: both live in folders of the current user, and neither has the folders on the way to it checked level by level. An install folder that another account can write to (mode 0777, for example) is therefore outside what is guarded, as a plugin folder with that mode is: the checked copy is made in it, and nothing here claims to protect that setting. The checked copy makes sure that only bytes matching the pin ever run; what it does not check (the install folder itself and the single read of the installed file before the copy exists) has the same trust as the plugin. The wrappers SHALL replace themselves with the tool (`exec`), so that the tool has the wrapper's process id, a SIGINT, SIGTERM or SIGHUP sent to the wrapper is received by the tool itself, and the tool's exit status is the subcommand's; nothing is passed on and nothing is waited for (a shell that stays to pass signals on cannot tell when its child has become the tool: bash 3.2 does not hold signals back across a fork, and a signal sent right after it was measured to be lost more often than not). Until the `exec` the wrapper SHALL keep its own traps and the exit cleanup of the private copy: a signal that arrives before the tool is started ends the wrapper with 128 plus the signal number, the tool is not started and the copy is removed. `launch`, `result` and `cancel` set an ignored SIGINT, SIGTERM or SIGHUP back to its default, so a signal the wrapper was started ignoring (as SIGINT is for a command that a shell runs in the background) reaches the tool as well. When no tool is found these subcommands SHALL say why on stderr and exit 10 without creating, changing or removing anything outside that private folder; the pin file is written by the release step and is absent until a release. `dropbox-fix.sh install-tool` SHALL exit 10 without a pin file; otherwise it SHALL download the Release asset `dropbox-run` of tag `v<version>` of MacHelpdesk/mac-dropbox with `curl` (given `--max-time 300`, run in the background and waited for, so that a signal to the wrapper is handled at once and the exit cleanup stops `curl`; a signal that arrives while `curl` is being started is kept until its process id has been recorded, as for the read of the installed file) into a temporary file in that bin folder (created with mode 700); it SHALL exit 1 before creating anything when the path of the destination holds a line break (`installed=<path>` is one line), and exit 1 saying so when the SHA-256 of the download cannot be taken; and only when its SHA-256 equals the pinned one and nothing other than a regular file is at the destination SHALL it make it mode 755 and rename it to `dropbox-run-<version>` with `rename(2)` (called through `/usr/bin/osascript`, not `mv`: something that becomes a folder at the destination after that check makes the rename fail instead of taking the file in), print `installed=<path>` and exit 0; otherwise it SHALL exit 1. The temporary file SHALL be removed on every way out other than a completed rename, a signal during the download included.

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

- **GIVEN** a pin naming the SHA-256 of the built tool, that tool installed, and a run folder with `claim` pointing to `runner` and `pid` naming a live process
- **WHEN** `terminal-result <id> 30` runs and receives SIGTERM while it waits; then `terminal-result <id>` runs to its end; then again with `DROPBOX_FIX_TOOL_COPY_DIR` naming another `tool.` folder that holds a file `dropbox-run`
- **THEN** while the first waits, the command line of its pid is `<...>/.local/share/mac-dropbox/tool.XXXXXX/dropbox-run result <id> 30` and exactly one such folder exists; it exits 143 and the folder is gone; the second exits 0 and leaves no such folder; the installed file is unchanged; and the other folder and its file are left alone

##### Example: a signal before the tool is started starts nothing

- **GIVEN** an installed "tool" that is a script recording that it ran, pinned by its own SHA-256, and a `BASH_ENV` file whose DEBUG trap sends SIGTERM to the wrapper right before one command of `run_tool`: its first, or the `exec`
- **WHEN** `dropbox-fix.sh terminal-cancel abcd1234` runs with each of the two, and once more without the trap
- **THEN** with the trap it ends within 5 seconds with exit code 143, the script did not run and no `tool.XXXXXX` folder is left; without it the script ran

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

##### Example: a signal while a helper is being started

- **GIVEN** a `BASH_ENV` file whose DEBUG trap sends SIGTERM to the wrapper right before the line that records a helper's process id, once the helper is running: first for the read of the installed file, which is blocked on a FIFO swapped in after the type check; then for a `curl` stub in `install-tool` that records its pid, writes its output file a second later and sleeps (the trap sends nothing unless the helper is running)
- **WHEN** `download-via-terminal <folder>` runs with the first, and `install-tool` with the second
- **THEN** both exit 143; after the first no `head` reading the installed path and no `tool.XXXXXX` folder is left; after the second the `curl` stub is no longer running, it did not write its output file after the cleanup, the bin folder is empty and nothing was printed

##### Example: a copy folder left behind is removed a day later

- **GIVEN** a pin naming the SHA-256 of the built tool, that tool installed, and under `~/.local/share/mac-dropbox` a folder `tool.old001` and a folder `other.old1` and a file `tool.oldfile` last modified in 2020, and a folder `tool.new001` made now
- **WHEN** `dropbox-fix.sh terminal-cancel abcd1234` runs
- **THEN** `tool.old001` is gone; `tool.new001`, `other.old1` and `tool.oldfile` are still there; and no other `tool.` entry is left

##### Example: a link named tool. to a build folder is not a private copy

- **GIVEN** a build folder named `tool.build` holding the tool, a link `tool.dev` to that folder, and a real folder `tool.real1` holding the tool
- **WHEN** `dropbox-fix.sh terminal-cancel abcd1234` runs with `DROPBOX_FIX_TOOL` naming the tool in the build folder and `DROPBOX_FIX_TOOL_COPY_DIR` naming `tool.dev`; the tool in the build folder is run directly with `DROPBOX_FIX_TOOL_COPY_DIR` naming `tool.dev`, and again naming `tool.dev/`; and the tool in `tool.real1` is run directly with `DROPBOX_FIX_TOOL_COPY_DIR` naming `tool.real1/`, and again naming `tool.real1`
- **THEN** the tool in the build folder is still there after each of the first three, the tool in `tool.real1` is still there after the path with the slash, and `tool.real1` is gone after the last

##### Example: old copy folders are removed only after the tool matched the pin

- **GIVEN** a pin naming the SHA-256 of the built tool, and under `~/.local/share/mac-dropbox` a folder `tool.old001` last modified in 2020; first with the installed file holding one byte more, then with no installed file, then with the tool installed and the install folder moved elsewhere and replaced by a link to it (with `tool.old001` made again)
- **WHEN** `dropbox-fix.sh terminal-cancel abcd1234` runs for each
- **THEN** the first two exit 10 and `tool.old001` is still there; the third runs the tool (exit 1, no such run), `tool.old001` is gone from the folder the link names, and no `tool.` folder is left

---
### Requirement: the dropbox-run package builds and its core is tested with Swift Testing

The repository root SHALL hold a Swift package with the library target `DropboxRunCore`, the executable target `dropbox-run` and the test target `DropboxRunCoreTests` written with Swift Testing. It SHALL use no package other than the Swift toolchain's own and SHALL build with `swift build` on macOS 13 or later. The bash test suites SHALL run the Terminal route against a built `dropbox-run`, given through `DROPBOX_FIX_TOOL`, and CI SHALL run `swift build` and `swift test` before the bash suites.

#### Scenario: the package is checked in CI

- **WHEN** CI runs
- **THEN** `swift build` and `swift test` run before the bash suites, which use the built tool

##### Example: the CI steps

- **GIVEN** `.github/workflows/ci.yml`
- **WHEN** a test reads it
- **THEN** a step runs `swift build`, a later step runs `swift test`, and the bash test step sets `DROPBOX_FIX_TOOL`
