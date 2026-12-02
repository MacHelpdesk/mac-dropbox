# knowledge-base Specification

## Purpose

Rules for the knowledge base shipped in `plugin/data/problems.json`, beyond its JSON schema, so that what a skill runs from it behaves the same in every shell.

## Requirements

### Requirement: shipped confirm commands do not start with a shell builtin

Each `confirm` command of a shipped entry SHALL start with a program that is not a builtin of zsh or bash; a program whose name is a builtin in either shell (such as `log`) SHALL be written with its full path.

#### Scenario: the log command

- **WHEN** the shipped knowledge base is read
- **THEN** no `confirm` command starts with `log`, and the one that reads the unified log starts with `/usr/bin/log`

##### Example: confirm commands checked against builtins

- **GIVEN** `plugin/data/problems.json`
- **WHEN** a test takes the first word of every shipped `confirm` command and checks it with `zsh -c 'whence -w <word>'`
- **THEN** none is reported as a builtin
