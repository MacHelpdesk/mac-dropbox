## ADDED Requirements

### Requirement: download stops after three consecutive fast failures

`download` SHALL count a read as a fast failure when the read ends with an error that is not a timeout, within two seconds, and the file is still online-only afterwards. After three fast failures in a row it SHALL stop reading, leave the remaining files unread, print `stopped=fast_failures` before `downloaded=`, print one line on stderr saying that the reads are being refused rather than timing out, and exit 2. A read that makes its file local or times out SHALL reset the count.

#### Scenario: Dropbox refuses every read

- **WHEN** `download` runs and each read fails at once while the file stays online-only
- **THEN** it stops after the third such read

##### Example: four files refused

- **GIVEN** a Dropbox folder with `a.pdf`, `b.pdf`, `c.pdf` and `d.pdf` online-only, a materialization policy of `on`, and reads of all four failing at once
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stdout contains `stopped=fast_failures` and `still_online_only=4`, exactly three reads are recorded, stderr is not empty, and the exit code is 2
