# fileprovider-probe Specification

## Purpose

How `plugin/scripts/dropbox-fix.sh` looks up the processes of Dropbox and the File Provider daemon for `probe` and `restart-fileproviderd`, so that a lookup that failed is never reported as a process that is not running.

## ADDED Requirements

### Requirement: probe tells a failed process lookup from no such process

Every process lookup of `dropbox-fix.sh` SHALL run `pgrep` limited to the current user and with `LC_ALL=C`. `dropbox-fix.sh probe` SHALL print `running` for `dropbox_app`, `dropbox_extension` and `fileproviderd` when `pgrep` exits 0, `not_running` when it exits 1, and `unknown` for any other exit status; it SHALL print the number of matching processes for `stray_sqlite3` when `pgrep` exits 0 or 1 and `unknown` for any other exit status. A failed lookup SHALL NOT change the exit status of `probe` or keep it from reading the dump. `plugin/data/problems.json` SHALL list `unknown` among the values of `dropbox_app`, `dropbox_extension` and `fileproviderd`. `plugin/skills/dropbox-fix/SKILL.md` SHALL say in one paragraph that `unknown` for these four signals means that the lookup failed, that it is not treated as `not_running` or 0, and that a `confirm` command whose `pgrep` prints `illegal byte sequence` is run again with that `pgrep` written as `LC_ALL=C pgrep` (in front of the whole command it would not reach a `pgrep` inside `$(...)`).

#### Scenario: pgrep fails

- **WHEN** `pgrep` exits with a status other than 0 or 1 while `probe` runs
- **THEN** the signals of that lookup are `unknown`, and no knowledge base entry matches because of them

##### Example: a failed lookup is reported as unknown

- **GIVEN** Dropbox, its extension and `fileproviderd` running, a dump of a healthy domain, and a `pgrep` stub that prints no pid and exits 3, and then one that exits 2
- **WHEN** `dropbox-fix.sh probe` and `dropbox-fix.sh match` run
- **THEN** each time `probe` exits 0, `dropbox_app`, `dropbox_extension`, `fileproviderd` and `stray_sqlite3` are `unknown`, `domain_state` is `alive`, and `match` prints neither `dropbox-app-not-running` nor `stray-sqlite3-on-nucleus`

##### Example: a process whose arguments are not valid UTF-8

- **GIVEN** the system's `pgrep`, `LANG=en_US.UTF-8`, a running process of this user whose arguments hold the bytes FF FE, and another whose arguments name `DropboxFileProvider.appex/Contents/MacOS/DropboxFileProvider`
- **WHEN** `dropbox-fix.sh probe` runs
- **THEN** `dropbox_extension` is `running` and `stray_sqlite3` is a number

##### Example: the skill says what unknown means

- **GIVEN** `plugin/skills/dropbox-fix/SKILL.md`
- **WHEN** a test reads the line that names both `stray_sqlite3` and `unknown`
- **THEN** there is one such line, and it contains 不當成 `not_running` 或 0, `illegal byte sequence` and `LC_ALL=C pgrep`

### Requirement: restart-fileproviderd tells a failed lookup from a daemon that is not running

When the lookup of `fileproviderd` fails before anything is signalled, `dropbox-fix.sh restart-fileproviderd` SHALL signal nothing, say on stderr that `fileproviderd` could not be looked up, not say that it is not running, and exit 1. When it has signalled the old process and the last lookup within the wait failed, it SHALL say on stderr that `fileproviderd` could not be looked up and that it is not known whether a new one runs, not say that none appeared, and exit 2.

#### Scenario: pgrep fails during a restart

- **WHEN** `pgrep` fails before or after the signal
- **THEN** the message says that the lookup failed, not that no daemon runs

##### Example: restart with a lookup that fails signals nothing

- **GIVEN** `fileproviderd` running and a `pgrep` stub that exits 3
- **WHEN** `dropbox-fix.sh restart-fileproviderd` runs
- **THEN** the exit code is 1, `kill` was not called, and the output says `could not be looked up` and not `is not running`

##### Example: restart whose result cannot be looked up

- **GIVEN** `fileproviderd` running as pid 300 and a `pgrep` stub that answers until `kill` was called and exits 3 afterwards
- **WHEN** `dropbox-fix.sh restart-fileproviderd` runs
- **THEN** the exit code is 2, `kill -TERM 300` was called, and the output says `could not be looked up` and not `no new one appeared`
