## MODIFIED Requirements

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
### Requirement: download reads nothing when the materialization policy is off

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
