## ADDED Requirements

### Requirement: The check fails when it cannot search

When `scripts/check-privacy.sh` does not run inside a git work tree, or `git` cannot search the tracked files, it SHALL print the reason on stderr, SHALL NOT print `privacy check passed`, and SHALL exit 2.

#### Scenario: outside a work tree

- **WHEN** the script runs from a copy that is not a git work tree
- **THEN** it exits 2 and does not print `privacy check passed`

##### Example: not a git work tree

- **GIVEN** a directory that is not a git work tree, holding `scripts/check-privacy.sh` and a file with a private IPv4 address
- **WHEN** the script runs
- **THEN** stdout does not contain `privacy check passed` and the exit code is 2

---

### Requirement: File names are checked with the same rules

The script SHALL apply its four rules to the paths of tracked files as well as to their contents, with the same exceptions, and SHALL list each flagged path under a heading that names the rule and says it is a file name.

#### Scenario: an address in a file name

- **WHEN** a tracked file's name contains an email address outside the example domains
- **THEN** the check fails and names that path

##### Example: file names

| Tracked path | Exit code |
| --- | --- |
| a file under `notes/` named with a local part, `@`, and `gmail.com.txt` | 1 |
| a file under `logs/` named with a private IPv4 address in 10/8 and `.log` | 1 |
| `n@example.com/readme.txt` | 0 |
| `00000000-0000-0000-0000-000000000000.json` | 0 |
