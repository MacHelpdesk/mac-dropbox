## RENAMED Requirements

- FROM: `### Requirement: download reads nothing when the materialization policy is off`
- TO: `### Requirement: download reads nothing when the materialization policy is off or default`

## MODIFIED Requirements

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

##### Example: policy on downloads

- **GIVEN** a Dropbox folder with `a.pdf` online-only, where reading a file clears its `dataless` flag, and a materialization policy of `on`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `a.pdf` is read once, stdout contains `downloaded=1` and `still_online_only=0`, and the exit code is 0
