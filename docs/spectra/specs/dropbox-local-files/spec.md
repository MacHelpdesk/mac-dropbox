# dropbox-local-files Specification

## Purpose

The `local-status` and `download` subcommands of `dropbox-fix.sh` tell whether files in a Dropbox folder on macOS are present on this Mac and download the ones that are online-only. They exist because online-only files report their full size and this macOS has no command-line download.

## Requirements

### Requirement: local-status reports online-only files by the dataless flag

`dropbox-fix.sh local-status PATH` SHALL count regular files under PATH, SHALL treat a file as online-only exactly when `stat -f %Sf` lists `dataless`, and SHALL print `files=`, `online_only=`, `online_only_bytes=` (sum of the online-only files' `st_size`), `free_bytes=` (free space on PATH's volume as `df -Pk` reports it, converted to bytes, so a multiple of 1024) and `materialize_policy=` (the value `iopolicy.js` prints for this process: `default`, `off`, `on` or `unknown`), one per line in that order. When the scan is incomplete it SHALL also print `scan_errors=<n>` after `online_only_bytes=`, where n counts one for the listing when `find` exits non-zero or prints anything (however many lines), one when sorting fails or a list file cannot be written or read, and one for each file whose flags cannot be read; with no errors that line SHALL be left out. When the free space cannot be read, the `free_bytes=` line SHALL be left out and the other four lines SHALL keep their order. It SHALL NOT read any file's content and SHALL exit 0.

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

##### Example: the listing counts as one error

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and two subfolders that cannot be listed
- **WHEN** `dropbox-fix.sh local-status <folder>` runs
- **THEN** stdout contains `scan_errors=1`

##### Example: find fails without a message

- **GIVEN** a Dropbox folder holding `a.pdf` online-only and a `find` that lists the files and then exits 1 without printing anything
- **WHEN** `dropbox-fix.sh local-status <folder>` and `dropbox-fix.sh download <folder>` run
- **THEN** local-status prints `scan_errors=1`, download exits 7, and no file is read

---
### Requirement: both subcommands accept only paths inside a Dropbox folder under CloudStorage

`local-status` and `download` SHALL resolve PATH to a physical path (a relative PATH is resolved from the current folder, so a lone `-` names the folder `-`, never the previous folder) and SHALL accept it only when it lies under `$HOME/Library/CloudStorage/` inside a top-level folder whose name starts with `Dropbox`. Otherwise they SHALL print one reason line on stderr, read nothing, and exit 1.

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

`download` SHALL stop a read that has not finished after `DROPBOX_FIX_READ_WAIT` seconds (TERM, then KILL after a bounded wait), SHALL count that file as still online-only for this pass, and SHALL continue with the next file unless the stop rule for consecutive timeouts applies or the read could not be stopped (then no further file is read, see the pacing requirement). The read's standard output and error SHALL go to `/dev/null`, so a read left behind holds no pipe of the caller.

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

`dropbox-fix.sh download-via-terminal PATH` SHALL accept PATH under the same rules as `download` (exit 1 otherwise) and SHALL print the usage text and exit 64 without PATH. `DROPBOX_FIX_OSA_WAIT` (default 60) and `DROPBOX_FIX_PAUSE` (default 180) SHALL each be 1 to 5 digits when set, an empty value included; otherwise it SHALL print the usage text and exit 64. Without a verified tool it SHALL exit 10 (see the tool requirement); otherwise it SHALL run `dropbox-run launch` and exit with its status. When PATH holds no online-only file it SHALL print `online_only=0` and exit 0 without calling `osascript`; when free space is smaller than the online-only total it SHALL exit 4, and when the scan cannot read every file it SHALL exit 7, in both cases without calling `osascript`. Its contract: what it hands over and everything the run writes (work lists, output, messages, the stop reason, the `osascript` error text) stay in the run folder it creates inside `$HOME/.local/state/mac-dropbox/runs`; the lock and `last-read` stay in the runs folder. `launch` SHALL resolve `$HOME` to its physical path once, split it on the byte `/` (never on characters, so that a name starting with a combining mark stays a level of its own), and open every level of that path from `/`, and below it to the runs folder, by descriptor (`openat` with `O_DIRECTORY` and `O_NOFOLLOW`), each relative to the descriptor of the level above and checked through its own descriptor before the next is opened or created, so that nothing is created under a level that fails and no level is looked up again by name: every level of `$HOME` and below it up to `mac-dropbox` SHALL be owned, by user id, by the current user or root, not writable by its group or others unless the sticky bit is set, and its ACL, read with `acl_get_fd_np`, SHALL hold only entries whose tag is deny (deny-only entries are accepted, as the maintainer decided on 2026-12-06, because a deny entry only takes rights away and macOS commonly gives home folders `group:everyone deny delete`); an allow entry, an entry of any other tag, or an ACL that cannot be read SHALL fail the level. No level may be a symbolic link. A missing level below `$HOME` SHALL be created with mode 700 (`mkdirat`, then set to exactly 0700 whatever the umask); one created at the same moment by another launcher is accepted when it then passes the check. The runs folder and the run folder SHALL be owned by the current user, have the whole mode (sticky and set-id bits included) exactly 0700 and have no ACL entry at all; the mode of an existing folder is never changed. When a check fails it SHALL say on stderr which level and why and exit 1 without calling `osascript`. Only other accounts are guarded against, and processes of the current user are trusted. The lock is the regular file `runs/lock` of the current user, mode 600 when created; it is held with `flock` by the runner and by the processes it starts, and the kernel releases it when the last of them ends, so a lock is never left behind and is never removed by any subcommand. `launch` SHALL try the lock without waiting before it creates a run and again just before it calls `osascript` (removing the run it made), releasing it at once; when it is held it SHALL say on stderr that another Terminal download, or a read it started, is still running, name the run recorded in the lock file when it is 8 letters or digits, say that the lock is released when they end, and exit 9 without calling `osascript`. A `lock` that is not a regular file of the current user SHALL exit 1. The run folder is named by an 8-character run id of letters and digits; `launch` SHALL create it with `mkdirat` mode 0700, then write the marker file `mac-dropbox-run` and copies, taken at that moment, of `dropbox-fix.sh`, `iopolicy.js` and of the `dropbox-run` binary itself, then run `/bin/bash -n` on the copy of `dropbox-fix.sh`, then run that copy's `preflight PATH` inside the run folder, which scans into `scan` there and removes it; when `preflight` reports `online_only=0`, exits 4, 7 or 1, `launch` SHALL remove the run and print or exit the same. It SHALL then write `path` (the physical PATH, NUL-terminated, byte for byte) and `pause` (one line); the marker, `path`, `pause` and the two script copies SHALL be mode 400 and the binary copy mode 500, so that editing or updating the plugin while a download runs does not change what the run executes. When any of this fails, or the copy of `dropbox-fix.sh` does not pass `bash -n`, it SHALL remove the run folder, print a reason on stderr and exit 1 without calling `osascript`. It SHALL run `osascript -` with a fixed AppleScript on standard input and exactly two arguments, the run's copy of `dropbox-run` and the run folder, built into the Terminal `do script` command with `quoted form of` and the word `run` between them, so that neither PATH nor the run folder appears in the AppleScript source. On success it SHALL print `run_id=<id>` and exit 0; when that line cannot be written it SHALL print the id on stderr and exit 1. When `osascript` exits non-zero it SHALL claim the run for cancelling as `terminal-cancel` does; when the claim is cancel it SHALL remove the run as far as `terminal-cancel` can, print a reason on stderr and exit 6 without printing `run_id=`; when the runner has the claim it SHALL print `run_id=<id>` and exit 0; otherwise it SHALL print `run_id=<id>` and exit 6. When `osascript` has not ended within `DROPBOX_FIX_OSA_WAIT` seconds it SHALL stop it within a bounded time (TERM, then KILL), say on stderr whether it stopped, print `run_id=<id>` and exit 6. `launch` SHALL set an ignored SIGINT, SIGTERM or SIGHUP back to its default, block the three from its start and look for them at fixed points (between steps, at least every 200 ms while it waits for a child, and again after a child has ended or been stopped, before its result is acted on), ignore SIGPIPE and check every write; the processes it starts SHALL get an empty signal mask. A closed standard descriptor SHALL be filled with `/dev/null` opened read-only before anything else is opened, so that no file lands on it and a write to a closed standard output still fails. A script that could not be written to `osascript` SHALL count as an `osascript` failure even when `osascript` exits 0. A signal that arrives before `osascript` is started SHALL remove the run; one that arrives while `osascript` runs or after SHALL cancel the run when it can and otherwise print `run_id=<id>`; it SHALL then exit 128 plus the signal number.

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

---
### Requirement: the Terminal runner claims the run and checks what it runs

`dropbox-run run RUNFOLDER` is what Terminal runs. It SHALL open RUNFOLDER and its parent by descriptor (`O_DIRECTORY`, `O_NOFOLLOW`) and check the contract on both: owned by the current user, whole mode exactly 0700, no ACL entry; otherwise it SHALL exit 8 without writing anything. Holding `flock` on the run folder itself (the run lock, which `terminal-cancel`, `terminal-result` and `download-via-terminal` also hold while they claim or remove a run), it SHALL check that the marker file is still there, then create the symbolic link `claim` pointing to `runner` with `symlinkat`, read it back exactly, and record its process id in `pid` (written to `pid.tmp` and renamed) before it writes anything else; when the marker is gone, `claim` already exists in any form, or the link read back is not exactly `runner`, it SHALL exit 0 without writing or reading anything. It SHALL then take the lock: open `../lock` (`O_NOFOLLOW`, created mode 600 when missing, a regular file of the current user) and `flock` it without waiting, trying five times 200 ms apart; when it stays held it SHALL refuse with `9`; when `lock` cannot be opened or is not such a file it SHALL refuse with `8`. With the lock it SHALL write `<run id> <pid>` into the lock file and cut the file to that length; when that fails it SHALL refuse with `8`. It SHALL then check that `path` holds exactly one non-empty path whose only NUL is its last byte and that `pause` is exactly one line of 1 to 5 digits; otherwise it SHALL refuse with `8`. To refuse, it SHALL create `output` holding the line `the runner did not start the download: <reason>` and an empty `messages`, and only when both were written SHALL it publish the code as `exit_code`; when they cannot be written it SHALL publish nothing and exit with the code. The same holds when the download cannot be started: `8` is published only when its reason was written to `output`. Before opening anything it SHALL fill a closed standard descriptor with `/dev/null` opened read-only. Otherwise it SHALL create `output` and `messages`, then start `/bin/bash ./dropbox-fix.sh download <path>` in the run folder with `posix_spawn`: in a new process group, with an empty signal mask and default dispositions, standard input from `/dev/null`, standard output to `output`, standard error to `messages` (so no file name reaches the Terminal window), the descriptor of the lock inherited as descriptor 9 (a number the download script does not use) and no other descriptor beyond the three standard ones, every spawn setting checked (a setting that fails stops the start), and the environment with `DROPBOX_FIX_RUN_DIR` set to the run folder, `DROPBOX_FIX_PAUSE` to the pause and `DROPBOX_FIX_TOOL` to the run's copy of `dropbox-run`. While the download runs it SHALL block SIGINT, SIGTERM and SIGHUP and forward each one it receives to the download's process group. When the download ends it SHALL publish its status (128 plus the signal number when it was killed by a signal) as `exit_code`, by writing `exit_code.tmp` and renaming it only when the write succeeded, and exit with that status. It SHALL NOT release the lock on behalf of the processes it started: the lock is released when the runner and every process holding the inherited descriptor have ended.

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
- **WHEN** `<tool> run <run folder>` is started, it and the download's shell are killed with SIGKILL once `dd` has started (so only the read holds the lock), a second run is launched, the marker is created, and a third run is launched after `dd` ended
- **THEN** the second launch exits 9 and the third exits 0

##### Example: an interrupt reaches the download

- **GIVEN** a run for a Dropbox folder with `a.pdf` online-only, a policy of `on`, and a `dd` stub that sleeps for 30 seconds
- **WHEN** `<tool> run <run folder>` is started and receives SIGINT once `dd` has started
- **THEN** it ends within 10 seconds, `exit_code` holds a number other than 0, and no `dd` stub is still running

---
### Requirement: terminal-result reports a run by its id

`dropbox-fix.sh terminal-result RUN_ID [SECONDS]` SHALL print the usage text and exit 64 when RUN_ID is not 8 ASCII letters or digits, or when a given SECONDS is not 1 to 5 digits (SECONDS defaults to 0 only when omitted). Without a verified tool it SHALL exit 10; otherwise `dropbox-run result` SHALL locate the run through the runs folder checked by descriptor exactly as for `download-via-terminal` (the levels on the way included) without creating any folder or changing any mode (no runs folder means exit 1), and SHALL exit 1 without removing anything when the run folder does not meet the contract (a symbolic link, not owned by the current user, not mode 700, or any ACL entry), or lacks a regular, non-link marker file. It SHALL wait at most SECONDS seconds for `exit_code`, stopping early when the run is cancelled; when the run folder disappears while it waits it SHALL say so on stderr and exit 1. Without `exit_code` it SHALL print `started=yes` when `claim` points to `runner` (followed by `interrupted=yes` when `pid` names a process that no longer exists, with a note on stderr that the lock is released when the reads it started end), otherwise `started=no` (and `cancelled=yes` when `claim` points to `cancel`), then `finished=no`, and exit 0. With `exit_code` it SHALL exit 1 and keep the folder when `exit_code` is a symbolic link, not a regular file, unreadable or not only digits, or when `output` or `messages` exists but is not a regular file or cannot be read, `messages` cannot be looked up for a reason other than not existing, or `output` is missing (neither file has a size limit); it SHALL read both before printing anything, then print `started=yes`, `finished=yes`, `exit_code=<n>`, `stopped=<reason>` when a line of `output` starts with `stopped=` (the first such line; the reason as written when it is `timeouts`, `fast_failures`, `fileproviderd_restarted` or `read_not_stopped`, otherwise `unknown`, an empty value included), the line `--- download output ---`, the content of `output` unchanged, a newline when the output is not empty and does not end with one, the line `--- download messages ---`, the content of `messages` unchanged, then, only when every one of these writes succeeded, remove the run as `terminal-cancel` does (under the run lock), and exit 0; when a write fails it SHALL say so on stderr, keep the run and exit 1. It SHALL write no file outside the run folder while doing so.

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

---
### Requirement: terminal-cancel cancels a run that has not started

`dropbox-fix.sh terminal-cancel RUN_ID` SHALL exit 10 without a verified tool; otherwise `dropbox-run cancel` SHALL locate the run as `terminal-result` does. Holding the run lock (`flock` on the run folder, see the runner requirement) for the whole claim and removal, it SHALL create `claim` pointing to `cancel` with `symlinkat` only when no `claim` exists in any form, and SHALL then read the claim back exactly (a target with anything more than `cancel` or `runner` counts as other). When `claim` is a link to `cancel` it SHALL remove the run's own entries (`path`, `pause`, `dropbox-fix.sh`, `iopolicy.js`, `dropbox-run`, `pid`, `pid.tmp`, `osa.err`, `output`, `messages`, `exit_code`, `exit_code.tmp`, and the `scan` and `work` folders with the regular files in them), then `claim`, then the marker, then the folder, all relative to the run folder's descriptor; when an entry cannot be removed, cannot be looked up for a reason other than not existing, or one of the run's names is taken by something of another kind, it SHALL keep `claim` and the marker, so the run stays cancelled and can still be found by its id, and when `claim` cannot be removed it SHALL keep the marker. It SHALL then print `cancelled=yes` and exit 0; a runner started later finds `claim` or no folder and reads nothing. When `claim` is a link to `runner` it SHALL print `cancelled=no` and `started=yes`, keep the folder and exit 0. When `claim` is anything else (a folder, or a link to anything else) it SHALL change nothing and exit 1.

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

##### Example: a cancel before the runner leaves no folder behind

- **GIVEN** a run created by `download-via-terminal`
- **WHEN** `terminal-cancel <id>` runs and then `<tool> run <run folder>` runs
- **THEN** the cancel prints `cancelled=yes`, the runner exits without error output, and the run folder does not exist

---
### Requirement: download paces its reads and stops when fileproviderd restarts

`download` SHALL read one file at a time and, before every read after the first, wait `DROPBOX_FIX_PAUSE` seconds (default 0; a value that is not 1 to 5 digits SHALL print the usage text and exit 64; leading zeros are read as decimal), printing `  pausing <n>s` on stderr. When run by the Terminal runner (`DROPBOX_FIX_RUN_DIR` and `DROPBOX_FIX_TOOL` set), it SHALL keep the pacing record `last-read` in the runs folder through `dropbox-run pace`, and run outside the runner it SHALL neither call the tool nor read the clock for it. Before its first read it SHALL ask `pace wait PAUSE` how many seconds are left and wait them, saying `pausing <n>s since the last read of an earlier run` on stderr; an answer that is not a number counts as the full pause. Before every read it SHALL run `pace mark pending`, and after every read that ended (finished, failed or stopped within its limit) `pace mark done`; a read that could not be stopped leaves `pending`. `dropbox-run pace` SHALL locate the runs folder as the parent of `DROPBOX_FIX_RUN_DIR`, opened by descriptor and checked against the contract. The record is exactly one line `mac-dropbox-pace 1 <boot session uuid> <nanoseconds> <pending|done>`, where the uuid is `kern.bootsessionuuid` and the nanoseconds are `CLOCK_MONOTONIC`; it SHALL be written to `last-read.tmp` and renamed with `renameat`, so that a folder in its place makes the write fail instead of receiving the file. `pace wait` SHALL answer the pause minus the seconds since a `done` record of the same boot session, rounded up and kept between 0 and the pause, and the full pause for anything else (no record, `pending`, another boot, a time ahead of the clock, more or fewer fields, extra bytes, a record that is not a regular file). A record that cannot be written SHALL be removed with a note on stderr; when it cannot be removed either, or whether it is still there cannot be looked up (an error other than not existing), `pace mark` SHALL exit 1 and the run SHALL stop with exit 1. A pause that is cut short SHALL stop the run with exit 1. When it waited, it SHALL compare `fileproviderd`'s pid before the first read as well. It SHALL note the pid of the current user's `fileproviderd` before the first read and compare it after every read and every pause; when it differs it SHALL read no further file, print `stopped=fileproviderd_restarted` before `downloaded=`, say on stderr that `fileproviderd` changed, and exit 2. When no `fileproviderd` pid can be read at the start, this check SHALL be skipped. When a read cannot be stopped after its time limit it SHALL read no further file, print `stopped=read_not_stopped` and exit 2. These two reasons SHALL take precedence over `timeouts` and `fast_failures`: a lower-ranked reason never replaces a higher one.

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

---
### Requirement: the Terminal route uses a verified dropbox-run tool or none

`dropbox-fix.sh` SHALL find the `dropbox-run` tool for `download-via-terminal`, `terminal-result` and `terminal-cancel` in this order and nowhere else: `DROPBOX_FIX_TOOL` when it is set (an absolute path to an executable regular file; set but empty, or not absolute, is no tool; it is the development and test seam and, like `$HOME`, comes from the same user, who is trusted); otherwise the pin file `plugin/data/dropbox-run.pin`, which holds exactly the two lines `version=<1 to 3 dot-separated numbers>` and `sha256=<64 lowercase hex digits>`, together with `~/.local/share/mac-dropbox/bin/dropbox-run-<version>`, a regular file that is not a symbolic link. The installed file SHALL NOT be run where it lies: `dropbox-fix.sh` SHALL read it once into a new folder made with `mktemp -d` (mode 700, owned by the current user), reading at most one byte more than 64 MiB and stopping the read after 20 seconds, take the SHA-256 of that copy, and run the copy only when it equals the pinned one; a copy larger than 64 MiB, a read that does not end in time, or a path that is not a regular file SHALL be refused with exit 10 and the copy removed (the type check and the read are two lookups of the path, not one descriptor: a file swapped in between is caught by the SHA-256, and the time limit keeps a FIFO from hanging the read); the copy and its folder SHALL be removed when the subcommand ends, whatever its outcome. The trust of the installed file is the trust of the plugin's own scripts, as the maintainer decided on 2026-12-06: both live in folders of the current user, and neither has the folders on the way to it checked level by level. The checked copy makes sure that only bytes matching the pin ever run; what it does not check (the install folder itself and the single read of the installed file before the copy exists) has the same trust as the plugin. The wrappers SHALL run the tool as a child, pass INT, TERM and HUP on to it, and exit with its status. When no tool is found these subcommands SHALL say why on stderr and exit 10 without creating, changing or removing anything outside that private folder; the pin file is written by the release step and is absent until a release. `dropbox-fix.sh install-tool` SHALL exit 10 without a pin file; otherwise it SHALL download the Release asset `dropbox-run` of tag `v<version>` of MacHelpdesk/mac-dropbox with `curl` into a temporary file in that bin folder (created with mode 700), and only when its SHA-256 equals the pinned one and nothing other than a regular file is at the destination SHALL it make it mode 755 and rename it to `dropbox-run-<version>`, print `installed=<path>` and exit 0; otherwise it SHALL remove the temporary file and exit 1.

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

- **GIVEN** a pin naming the SHA-256 of the built tool, the tool installed with mode 600 in a `mac-dropbox` folder of mode 777, and a Dropbox folder whose files are all local
- **WHEN** `download-via-terminal <folder>` runs, and again after one byte is appended to the installed file
- **THEN** the first exits 0 with `online_only=0` (the copy ran, although the installed file is not executable), the second exits 10 and says the tool does not match, and no private copy is left in `$TMPDIR` after either

##### Example: install-tool checks the download

- **GIVEN** a pin file naming the SHA-256 of `good`, and a `curl` stub that writes `bad`
- **WHEN** `dropbox-fix.sh install-tool` runs, and again with a `curl` stub that writes `good`
- **THEN** the first exits 1 and leaves no file in the bin folder, and the second exits 0, prints `installed=`, and leaves a mode-755 `dropbox-run-1.0.0` holding `good`

##### Example: a FIFO or an oversized file at the install path

- **GIVEN** a pin naming the SHA-256 of the built tool, and at the install path first a FIFO, then a file of 64 MiB plus 10 bytes
- **WHEN** `download-via-terminal <folder>` runs for each
- **THEN** both exit 10 within a few seconds, the second says the file is larger than the limit, no private copy is left in `$TMPDIR`, and the stubbed `osascript` records no call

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
