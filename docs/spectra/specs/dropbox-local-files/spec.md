# dropbox-local-files Specification

## Purpose

The `local-status` and `download` subcommands of `dropbox-fix.sh` tell whether files in a Dropbox folder on macOS are present on this Mac and download the ones that are online-only. They exist because online-only files report their full size and this macOS has no command-line download.

## Requirements

### Requirement: local-status reports online-only files by the dataless flag

`dropbox-fix.sh local-status PATH` SHALL count regular files under PATH, SHALL treat a file as online-only exactly when `stat -f %Sf` lists `dataless`, and SHALL print `files=`, `online_only=`, `online_only_bytes=` (sum of the online-only files' `st_size`), `free_bytes=` (free space on PATH's volume as `df -Pk` reports it, converted to bytes, so a multiple of 1024) and `materialize_policy=` (the value `iopolicy.js` prints for this process: `default`, `off`, `on` or `unknown`), one per line in that order. When a file's flags cannot be read or `find` reports an error, it SHALL also print `scan_errors=<n>` (the number of such errors) after `online_only_bytes=`; with no errors that line SHALL be left out. When the free space cannot be read, the `free_bytes=` line SHALL be left out and the other four lines SHALL keep their order. It SHALL NOT read any file's content and SHALL exit 0.

#### Scenario: count online-only files without reading them

- **WHEN** `local-status` runs on a Dropbox folder that holds both local and online-only files
- **THEN** it prints the five lines, exits 0, and no file content is read

##### Example: two of three files online-only

- **GIVEN** a Dropbox folder holding `a.pdf` (1000 bytes, flags `compressed,dataless`), `sub/b.docx` (500 bytes, flags `dataless`) and `c.txt` (20 bytes, no flags), 5000 KB available as reported by `df -Pk`, and a materialization policy of `default`
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout is `files=3`, `online_only=2`, `online_only_bytes=1500`, `free_bytes=5120000`, `materialize_policy=default`, the exit code is 0, and the stubbed read records no calls

##### Example: policy off is reported

- **GIVEN** a Dropbox folder with one online-only file and a materialization policy of `off`
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** the last line of stdout is `materialize_policy=off` and the exit code is 0

##### Example: unreadable subfolder reported

- **GIVEN** a Dropbox folder holding `a.pdf` and a subfolder that cannot be listed
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout contains `scan_errors=1` and the exit code is 0

---
### Requirement: both subcommands accept only paths inside a Dropbox folder under CloudStorage

`local-status` and `download` SHALL resolve PATH to a physical path and SHALL accept it only when it lies under `$HOME/Library/CloudStorage/` inside a top-level folder whose name starts with `Dropbox`. Otherwise they SHALL print one reason line on stderr, read nothing, and exit 1.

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

---
### Requirement: download reads online-only files until none remain

Unless the materialization policy stops it (see "download reads nothing when the materialization policy is off"), `dropbox-fix.sh download PATH` SHALL read the content of every online-only file under PATH, one file at a time, and SHALL re-check the `dataless` flag after each pass. When no online-only file remains it SHALL print `downloaded=<count>` and `still_online_only=0` and exit 0. When PATH holds no online-only file it SHALL print `online_only=0`, read nothing, and exit 0. Before each read it SHALL print `pass <p>, file <i>/<n>: <path>` on stderr, where `<n>` is the number of files that pass reads, and after the read one of `  done in <s>s`, `  failed after <s>s` or `  stopped after <s>s`; the path is printed as in `online_only_file=` lines. Stdout is unchanged by these lines.

#### Scenario: all online-only files become local

- **WHEN** `download` runs and every read makes its file local
- **THEN** it reports the number downloaded, reports zero still online-only, and exits 0

##### Example: two files downloaded in the first pass

- **GIVEN** a Dropbox folder with `a.pdf` and `sub/b.docx` online-only and `c.txt` local, where reading a file clears its `dataless` flag
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** exactly `a.pdf` and `sub/b.docx` are read once each, stdout contains `downloaded=2` and `still_online_only=0`, and the exit code is 0

##### Example: progress lines name each read and its result

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `a.pdf` that becomes local when read, and `hang.pdf` whose read never returns
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr contains `pass 1, file 1/2: a.pdf`, a `  done in` line, `pass 1, file 2/2: hang.pdf`, and `  stopped after 2s`, and no stdout line starts with `pass `

##### Example: nothing to download

- **GIVEN** a Dropbox folder whose files are all local
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stdout contains `online_only=0`, no file is read, and the exit code is 0

---
### Requirement: download reports files still online-only when its retries end

`download` SHALL start another pass over the files still online-only only while fewer than three passes have run and the previous pass made at least one file local. When its retries end with files still online-only, it SHALL print `downloaded=<count>`, `still_online_only=<count>` and one `online_only_file=<path relative to PATH>` line per remaining file, and SHALL exit 2. In each printed path, every control character (bytes 0x01 to 0x1F and 0x7F) SHALL be replaced by `?`, so a file name cannot add lines to the output; other characters, including non-ASCII names, SHALL be printed unchanged.

#### Scenario: a file never becomes local

- **WHEN** reading a file does not clear its `dataless` flag
- **THEN** that file is read again only after a pass that made another file local, then listed, and the exit code is 2

##### Example: one stubborn file among two

- **GIVEN** `a.pdf` becomes local when read and `sub/big.pptx` stays `dataless` whatever happens
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `sub/big.pptx` is read twice (the first pass made `a.pdf` local, the second made nothing local), stdout contains `downloaded=1`, `still_online_only=1` and `online_only_file=sub/big.pptx`, and the exit code is 2

##### Example: a file name with a newline stays on one line

- **GIVEN** an online-only file that never becomes local, named `evil`, a newline, then `stopped=timeouts.pdf`, and an online-only file `報告.pdf` that never becomes local
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stdout contains `online_only_file=evil?stopped=timeouts.pdf` and `online_only_file=報告.pdf`, no line of stdout is `stopped=timeouts`, and the exit code is 2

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

`download` SHALL stop a read that has not finished after `DROPBOX_FIX_READ_WAIT` seconds (TERM, then KILL after a bounded wait), SHALL count that file as still online-only for this pass, and SHALL continue with the next file unless the stop rule for consecutive timeouts applies.

#### Scenario: a read hangs

- **WHEN** a read does not finish within `DROPBOX_FIX_READ_WAIT` seconds
- **THEN** that read is stopped and the remaining files are still processed

##### Example: hanging read stopped after two seconds

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `hang.pdf` whose read never returns, and `a.pdf` that becomes local when read
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** each read of `hang.pdf` is stopped after about two seconds, `a.pdf` is downloaded, stdout contains `online_only_file=hang.pdf`, no read process is left running, and the exit code is 2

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
### Requirement: download-via-terminal runs download in a new Terminal.app window

`dropbox-fix.sh download-via-terminal PATH` SHALL accept PATH under the same rules as `download` (exit 1 otherwise) and SHALL print the usage text and exit 64 without PATH. When PATH holds no online-only file it SHALL print `online_only=0` and exit 0 without calling `osascript`. When free space is smaller than the online-only total it SHALL print both numbers on stderr and exit 4 without calling `osascript`. Before anything else it SHALL check `DROPBOX_FIX_OSA_WAIT`: a value that is not a whole number of 1 to 5 digits SHALL print the usage text and exit 64. When PATH holds a file whose flags cannot be read, or `find` reports an error, it SHALL print the count on stderr and exit 7 without calling `osascript`. Otherwise it SHALL resolve `${TMPDIR:-/tmp}` to a physical absolute path and SHALL exit 1 without calling `osascript` when that folder is not owned by the current user or by root, when it is writable by its group or others without the sticky bit, or when the run folder path holds a character outside `A-Z a-z 0-9 / . _ -`. It SHALL create a run folder named `mac-dropbox-dl.XXXXXX` under that folder holding a marker file `mac-dropbox-run`, a file `path` with the physical PATH, a file `script` with the absolute path of `dropbox-fix.sh`, and `runner.sh`, whose content SHALL NOT depend on PATH; when writing any of them fails it SHALL remove the run folder and exit 1 without calling `osascript`. PATH SHALL reach the `path` file byte for byte, a trailing newline included. It SHALL run `osascript -` with a fixed AppleScript on standard input and the path of `runner.sh` as its only argument; the AppleScript SHALL build the Terminal `do script` command with `quoted form of` from that argument, so that neither PATH nor the run folder appears in the AppleScript source. On success it SHALL print `run_dir=<folder>` and exit 0. When `osascript` exits non-zero it SHALL print a reason on stderr, remove the run folder and exit 6. When `osascript` has not ended within `DROPBOX_FIX_OSA_WAIT` seconds (default 60) it SHALL stop it within a bounded time, print a reason on stderr, print `run_dir=<folder>` (the window can still start) and exit 6.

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

##### Example: untrusted temporary folder refused

- **GIVEN** a Dropbox folder with one online-only file and `TMPDIR` set to a folder with mode 777 and no sticky bit
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1, stderr is not empty, the stubbed `osascript` records no Terminal call, and no `mac-dropbox-dl.` folder is created

##### Example: unsafe characters in the run folder path refused

- **GIVEN** a Dropbox folder with one online-only file and `TMPDIR` set to a private folder whose name contains a space
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 1 and the stubbed `osascript` records no Terminal call

##### Example: relative temporary folder resolved

- **GIVEN** a Dropbox folder with one online-only file and `TMPDIR` set to a relative path of a private folder
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 0 and the argument the stubbed `osascript` received starts with `/`

##### Example: invalid wait value

- **GIVEN** a Dropbox folder with one online-only file and `DROPBOX_FIX_OSA_WAIT=x`
- **WHEN** `dropbox-fix.sh download-via-terminal <folder>` runs
- **THEN** the exit code is 64 and the stubbed `osascript` records no Terminal call

##### Example: a trailing newline is kept

- **GIVEN** a Dropbox folder holding an online-only file named `b.pdf` followed by a newline and another online-only file named `b.pdf`
- **WHEN** `dropbox-fix.sh download-via-terminal` runs on the path of the first one
- **THEN** the exit code is 0 and the run folder's `path` file holds that path with its trailing newline

---
### Requirement: the Terminal runner records the download

`runner.sh` SHALL locate its files from its own path, SHALL create `started` first, SHALL run `/bin/bash <script> download <path>` with standard output and standard error written to `output`, SHALL write that command's exit status to a temporary file and rename it to `exit_code` only when the write succeeded, and SHALL then exit. It SHALL NOT print file names in the Terminal window.

#### Scenario: a finished run

- **WHEN** `runner.sh` runs to the end
- **THEN** `started`, `output` and `exit_code` exist in its folder

##### Example: runner records the download

- **GIVEN** a run folder created by `download-via-terminal` for a Dropbox folder with `a.pdf` online-only, a materialization policy of `on`, and reading a file clearing its `dataless` flag
- **WHEN** `runner.sh` is run with `/bin/bash`
- **THEN** `started` exists, `exit_code` holds `0`, and `output` contains `downloaded=1`

---
### Requirement: terminal-result reports a Terminal run

`dropbox-fix.sh terminal-result RUN_DIR [SECONDS]` SHALL remove every trailing slash from RUN_DIR and SHALL refuse, with exit 1 and without removing anything, a RUN_DIR that is a symbolic link, whose last component is not `mac-dropbox-dl.` followed by six letters or digits, that is not a folder owned by the current user, or whose marker file `mac-dropbox-run` is missing or not a regular file. SECONDS SHALL default to 0 only when it is omitted; a given SECONDS that is not 1 to 5 digits SHALL print the usage text and exit 64. It SHALL wait at most SECONDS seconds for `exit_code` to appear. It SHALL look for `exit_code` before `started` and print `started=yes` whenever `exit_code` exists. It SHALL print `started=yes` or `started=no` and `finished=yes` or `finished=no`. When `exit_code` exists it SHALL check that `exit_code` holds only digits and that `output` is a regular file; when either check fails it SHALL print a reason on stderr, keep RUN_DIR and exit 1. Otherwise it SHALL print `exit_code=<n>`, then the content of `output` unchanged, remove the files the run wrote (and no other file), remove RUN_DIR with `rmdir`, and exit 0. It SHALL exit 0 whenever it read a run folder that has not finished.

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

- **GIVEN** a folder named `plain`, a folder named `mac-dropbox-dl.abcdef` without the marker file, a folder `mac-dropbox-dl.abcdef/sub` holding a marker file, and a symbolic link named `mac-dropbox-dl.zzzzzz` to a run folder
- **WHEN** `dropbox-fix.sh terminal-result` runs on each of them, the symbolic link given with two trailing slashes
- **THEN** each exit code is 1 and every folder still exists

##### Example: unreadable result kept

- **GIVEN** a run folder with the marker file, `started` and `exit_code` holding `0`, and no `output`
- **WHEN** `dropbox-fix.sh terminal-result <folder>` runs
- **THEN** the exit code is 1, stderr is not empty, and the folder still exists

##### Example: finished implies started

- **GIVEN** a run folder with the marker file, `exit_code` holding `0`, an empty `output`, and no `started`
- **WHEN** `dropbox-fix.sh terminal-result <folder>` runs
- **THEN** stdout contains `started=yes` and `finished=yes`

---
### Requirement: a scan that cannot read every file stops download

When a file's flags under PATH cannot be read or `find` reports an error, `download` and `download-via-terminal` SHALL read no file, SHALL NOT call `osascript`, SHALL print the number of errors on stderr, and SHALL exit 7. The check SHALL run before the `online_only=0` check, so a partial scan is never reported as nothing to download.

#### Scenario: a folder that cannot be listed

- **WHEN** `download` runs on a folder with a subfolder that cannot be listed
- **THEN** it reads nothing and exits 7

##### Example: unreadable subfolder stops download

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and a subfolder that cannot be listed
- **WHEN** `dropbox-fix.sh download <folder>` and `dropbox-fix.sh download-via-terminal <folder>` run
- **THEN** both exit with 7, no file is read, and the stubbed `osascript` records no Terminal call
