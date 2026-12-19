# fileprovider-probe Specification

## Purpose

How `plugin/scripts/dropbox-fix.sh` looks up the processes of Dropbox and the File Provider daemon for `probe` and `restart-fileproviderd`, so that a lookup that failed is never reported as a process that is not running.

## Requirements

### Requirement: probe tells a failed process lookup from no such process

Every process lookup of `dropbox-fix.sh` SHALL run `pgrep` limited to the current user and with `LC_ALL=C`, and SHALL leave `pgrep`'s own error on stderr. `dropbox-fix.sh probe` SHALL print `running` for `dropbox_app`, `dropbox_extension` and `fileproviderd` when `pgrep` exits 0, `not_running` when it exits 1, and `unknown` for any other exit status; it SHALL print the number of matching processes for `stray_sqlite3` when `pgrep` exits 0 or 1 and `unknown` for any other exit status. For every lookup that failed it SHALL add one line on stderr that names the signal, the arguments and the exit status. A failed lookup SHALL NOT change the exit status of `probe` or keep it from reading the dump. `plugin/data/problems.json` SHALL list `unknown` among the values of `dropbox_app`, `dropbox_extension` and `fileproviderd`. `plugin/skills/dropbox-fix/SKILL.md` SHALL say in one paragraph that `unknown` for these four signals means that the lookup failed, that it is not treated as `not_running` or 0, that it is measured again after a minute and, when it stays `unknown`, the user is given the reason from stderr while the other signals are compared as usual, and that a `confirm` command whose `pgrep` prints `illegal byte sequence` is run again with that `pgrep` written as `LC_ALL=C pgrep` (in front of the whole command it would not reach a `pgrep` inside `$(...)`), a command of a `local` entry only after the user agreed to the rewritten form. Its Step 1 SHALL keep the output of `probe` in a file and its Step 2 SHALL run `match` on that file, so that the signals shown and the signals compared are the same, and SHALL say that an entry, shipped or personal, whose conditions use a signal that is `unknown` because its lookup failed could not be judged when its other conditions hold by that output, and does not fit when one of them does not hold. `match` without a file runs a `probe` of its own and SHALL pass its stderr on.

#### Scenario: pgrep fails

- **WHEN** `pgrep` exits with a status other than 0 or 1 while `probe` runs
- **THEN** the signals of that lookup are `unknown`, and no knowledge base entry matches because of them, except one whose condition asks for `unknown` by name

##### Example: a failed lookup is reported as unknown

- **GIVEN** Dropbox, its extension and `fileproviderd` running, a dump of a healthy domain, and a `pgrep` stub that prints no pid and exits 3, and then one that exits 2
- **WHEN** `dropbox-fix.sh probe` and `dropbox-fix.sh match` run
- **THEN** each time `probe` exits 0, `dropbox_app`, `dropbox_extension`, `fileproviderd` and `stray_sqlite3` are `unknown`, `domain_state` is `alive`, stderr holds `pgrep`'s error and, for each of the four signals, one line with the signal, its lookup and the exit status, and `match` exits 0 or 3, without a file passes those four lines on, prints the same entries when it is given the saved signals, and prints neither `dropbox-app-not-running` nor `stray-sqlite3-on-nucleus`

##### Example: a process whose arguments are not valid UTF-8

- **GIVEN** the system's `pgrep`, `LANG=en_US.UTF-8`, a running process of this user whose arguments hold the bytes FF FE, and another whose arguments name `DropboxFileProvider.appex/Contents/MacOS/DropboxFileProvider`
- **WHEN** `dropbox-fix.sh probe` runs
- **THEN** both processes run before and after it, the system's `pgrep` was called four times, `dropbox_extension` is `running`, `dropbox_app` and `fileproviderd` are `running` or `not_running`, and `stray_sqlite3` is a number

##### Example: the skill says what unknown means

- **GIVEN** `plugin/skills/dropbox-fix/SKILL.md`
- **WHEN** a test reads the line that names both `stray_sqlite3` and `unknown`
- **THEN** there is one such line, and it contains 不當成 `not_running` 或 0, `illegal byte sequence`, `LC_ALL=C pgrep` and `failed with exit status`

##### Example: the knowledge base lists unknown

- **GIVEN** `plugin/data/problems.json`
- **WHEN** a test reads the values of `dropbox_app`, `dropbox_extension` and `fileproviderd`
- **THEN** each list holds `unknown`

##### Example: the skill matches the signals it showed

- **GIVEN** `plugin/skills/dropbox-fix/SKILL.md`
- **WHEN** a test reads Step 1 and Step 2
- **THEN** Step 1 writes the output of `probe` to a file and prints its path, the only `match` command of Step 2 takes that path, and Step 2 says 沒辦法判斷, 不符合 and 個人條目 and names `problems.json`

---
### Requirement: restart-fileproviderd tells a failed lookup from a daemon that is not running

When the lookup of `fileproviderd` fails before anything is signalled, `dropbox-fix.sh restart-fileproviderd` SHALL signal nothing, say on stderr that `fileproviderd` could not be looked up, not say that it is not running, and exit 1. When it has signalled the old process and the last lookup within the wait failed, it SHALL say on stderr that `fileproviderd` could not be looked up and that it is not known whether a new one runs, not say that none appeared, and exit 2. Both messages SHALL name `pgrep`'s exit status. An earlier lookup within the wait that failed SHALL NOT decide: what the last one finds does. `plugin/skills/dropbox-fix/SKILL.md` SHALL explain exit codes 1 and 2 with the failed lookup as a cause of its own, told apart by stderr, and SHALL end with telling the user when the lookup before the signal fails a second time. When several processes match, the first one is signalled, as before.

#### Scenario: pgrep fails during a restart

- **WHEN** the lookup before the signal, or the last one within the wait after it, fails
- **THEN** the message says that the lookup failed, not that no daemon runs

##### Example: restart with a lookup that fails signals nothing

- **GIVEN** `fileproviderd` running and a `pgrep` stub that exits 3, and then one that exits 2
- **WHEN** `dropbox-fix.sh restart-fileproviderd` runs
- **THEN** the exit code is 1, `kill` was not called, and stderr holds `pgrep`'s own error, says `could not be looked up` with that exit status and does not say `is not running`

##### Example: restart whose result cannot be looked up

- **GIVEN** `fileproviderd` running as pid 300 and a `pgrep` stub that answers until `kill` was called and exits 3 afterwards, and in a second run one that still answers 300 after `kill` and exits 3 only at the last lookup
- **WHEN** `dropbox-fix.sh restart-fileproviderd` runs
- **THEN** the exit code is 2, `kill -TERM 300` was called, and stderr holds `pgrep`'s own error, says `could not be looked up` with exit status 3 and `is not known`, and not `no new one appeared`

##### Example: a lookup that fails once does not decide the restart

- **GIVEN** `fileproviderd` running as pid 300 and a `pgrep` stub whose first lookup after `kill` exits 3, and which then answers 301, in a second run finds none, and in a third still answers 300
- **WHEN** `dropbox-fix.sh restart-fileproviderd` runs
- **THEN** the first run exits 0 and says `pid 300 -> 301`, and the other two exit 2, say `no new one appeared` and do not say `could not be looked up`

##### Example: a daemon that is not running or does not come back

- **GIVEN** a `pgrep` stub that exits 1 from the start, one that exits 1 after `kill`, and one that keeps answering the old pid
- **WHEN** `dropbox-fix.sh restart-fileproviderd` runs
- **THEN** the first run exits 1 and says `is not running`, the other two exit 2 and say `no new one appeared`, and none says `could not be looked up`

##### Example: the skill tells the exit codes of a restart apart

- **GIVEN** `plugin/skills/dropbox-fix/SKILL.md`
- **WHEN** a test reads the line that starts with the exit codes of `restart-fileproviderd`
- **THEN** it names stderr, `could not be looked up`, `no new one appeared`, `dropbox-fix.sh probe` and 再失敗就停下

##### Example: only the first of two daemons is signalled

- **GIVEN** a `pgrep` stub that answers 300 and 310, and 301 after `kill`
- **WHEN** `dropbox-fix.sh restart-fileproviderd` runs
- **THEN** `kill` was called once, with 300, and the exit code is 0
