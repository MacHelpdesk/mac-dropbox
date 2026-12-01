## MODIFIED Requirements

### Requirement: a stuck-Dropbox prompt gets one hint naming dropbox-fix

`skill-hint.sh prompt` SHALL print a `UserPromptSubmit` JSON object whose `additionalContext` contains `mac-dropbox-fix:dropbox-fix` when the decoded `prompt` field contains `dropbox` in any letter case and at least one term from the closed stuck-term list in `hint.js`. When the prompt contains `dropbox` but no stuck term, it SHALL print the prime hint instead (see the prime requirement). For every other prompt it SHALL print nothing. It SHALL exit 0 in all cases.

#### Scenario: prompt reports Dropbox not syncing

- **WHEN** the prompt names Dropbox and a stuck term
- **THEN** stdout is one JSON object with `hookSpecificOutput.hookEventName` equal to `UserPromptSubmit` and an `additionalContext` naming `mac-dropbox-fix:dropbox-fix`

##### Example: prompts and hints

| Prompt | Output |
| --- | --- |
| 但現在dropbox沒同步欸 | hint |
| Dropbox 卡住了 | hint |
| My Dropbox is not syncing | hint |
| Dropbox 很吃 CPU | hint |
| 把報告放到 Dropbox | prime |
| Dropbox 裡的不動產估價表幫我整理一下 | prime |
| Dropbox 的同步數字一直不動 | hint |
| build 卡住了 | nothing |

---
### Requirement: the first batch file command in a Dropbox folder is refused once

`skill-hint.sh bash` SHALL print a `PreToolUse` JSON object with `permissionDecision` equal to `deny` and a `permissionDecisionReason` containing `mac-dropbox-fix:dropbox-use` when the decoded `tool_input.command` contains a verb from the closed list (`cp`, `mv`, `rsync`, `ditto`, `tar`, `zip`, `cat`, `head`, `tail`, `less`, `more`, `pdftotext`, `pdfinfo`, `textutil`, `unzip`, `shasum`, `md5`) at a command position and either the command or the `cwd` field points into a Dropbox folder. A command position is the start of the command, or directly after whitespace, `;`, `&`, `|`, `(`, a backquote or a quote; a verb directly preceded there by an absolute path also counts; the verb SHALL be followed by whitespace or the end of the command. Dropbox folder forms are a closed list: a path containing `Library/CloudStorage/Dropbox`, and `Dropbox` directly under the home directory written as `~/Dropbox`, `$HOME/Dropbox`, `${HOME}/Dropbox` or the expanded home path, each followed by `/`, whitespace, a quote, one of `;`, `)`, `|`, `&`, `<`, `>`, a backquote, or the end of the command. The `cwd` field points into a Dropbox folder when it contains `Library/CloudStorage/Dropbox` anywhere, or is `Dropbox` directly under the home directory or a path below it. A path that reaches a Dropbox folder through a symbolic link also counts (see the symbolic-link requirement). For every other command it SHALL print nothing and exit 0.

#### Scenario: copy out of a Dropbox folder

- **WHEN** the command is a `cp` whose source lies under `Library/CloudStorage/Dropbox`
- **THEN** stdout is one JSON object refusing the call and naming `mac-dropbox-fix:dropbox-use`

##### Example: commands and decisions

| Command | cwd | Output |
| --- | --- | --- |
| cp -R ~/Library/CloudStorage/Dropbox/a /tmp/b | home | deny |
| mv ~/Dropbox/x ~/Dropbox/y | home | deny |
| tar czf /tmp/a.tgz notes | inside the Dropbox folder | deny |
| tar czf /tmp/a.tgz notes | `/Volumes/x/Library/CloudStorage/Dropbox/w` | deny |
| rsync -a "$HOME/Dropbox/a/" /tmp/a/ | home | deny |
| cd ~/Dropbox; tar czf /tmp/a.tgz notes | home | deny |
| (cd ~/Dropbox; zip -r /tmp/a.zip x) | home | deny |
| SRC=$HOME/Dropbox; cp -R $SRC /tmp/a | home | deny |
| bash -c "cp -R ~/Dropbox/a /tmp/a" | home | deny |
| /bin/cp -R ~/Dropbox/a /tmp/a | home | deny |
| ls ~/Library/CloudStorage/Dropbox | home | nothing |
| ls ~/Dropbox/tar | home | nothing |
| cp a.txt b.txt | home | nothing |
| scp ~/Dropbox/x host: | home | nothing |

##### Example: reading commands

| Command | cwd | Output |
| --- | --- | --- |
| cat ~/Dropbox/a.txt | home | deny |
| pdftotext ~/Library/CloudStorage/Dropbox/r.pdf - | home | deny |
| head -5 notes.txt | inside the Dropbox folder | deny |
| shasum -a 256 ~/Dropbox/a.zip | home | deny |
| cat a.txt | home | nothing |
| open ~/Dropbox/a.pdf | home | nothing |
| grep x ~/Dropbox/a.txt | home | nothing |

---
### Requirement: input without the word dropbox starts no second process

In prompt mode, when the raw input contains neither `dropbox` in any letter case nor `\u00` followed by two hexadecimal digits, the script SHALL exit 0 without running `osascript` or any other program. In bash mode it SHALL exit 0 without running `osascript` when the raw input contains no listed verb as a whole word (a verb not preceded or followed by a letter, digit or underscore), does not contain `dropbox-fix.sh`, and does not contain `\u00` followed by two hexadecimal digits; the word check SHALL use the bash built-in `[[ =~ ]]`. The verbs are looked for in the whole raw input, not only in the command. The script SHALL also exit 0 without running `osascript` when the session already has the markers that would silence every hint of that mode: the `use` marker in bash mode, and both the `fix` and the `prime` markers in prompt mode. The raw input includes the `cwd` and `transcript_path` fields, so a session whose working directory is inside a Dropbox folder reaches `osascript` on every prompt until those markers exist.

#### Scenario: an ordinary command

- **WHEN** the Bash input is `git status` in a home-directory cwd
- **THEN** `osascript` is not run and stdout is empty

##### Example: osascript invocations counted by a stub

| Mode | Input | Markers before | osascript runs |
| --- | --- | --- | --- |
| bash | command `git status`, cwd home | none | 0 |
| bash | command `ls`, cwd inside the Dropbox folder, description `list` | none | 0 |
| prompt | prompt `hello` , cwd home | none | 0 |
| prompt | prompt `fix the \usepackage line`, cwd home | none | 0 |
| prompt | prompt `hello`, cwd inside the Dropbox folder | none | 1 |
| bash | command `cp ~/Dropbox/a /tmp/a`, cwd home | none | 1 |
| bash | command `cat /tmp/x`, cwd home | none | 1 |
| bash | command `cat ~/Dropbox/a`, cwd home | `s1.use` | 0 |
| bash | command `concat x`, cwd home | none | 0 |

## ADDED Requirements

### Requirement: a prompt that names Dropbox gets one hint listing both skills

When the decoded `prompt` contains `dropbox` in any letter case and no stuck term, and the prompt does not start with a slash command of the plugin, `skill-hint.sh prompt` SHALL print a `UserPromptSubmit` JSON object whose `additionalContext` contains both `mac-dropbox-fix:dropbox-fix` and `mac-dropbox-fix:dropbox-use`, after creating the session's `prime` marker; it SHALL print nothing when that marker already exists. A slash command of the plugin SHALL create the `prime` marker as well as its own.

#### Scenario: a prompt only mentions Dropbox

- **WHEN** the prompt names Dropbox without a stuck term, twice in one session
- **THEN** the first run prints a hint naming both skills and the second prints nothing

##### Example: prime once per session

- **GIVEN** an empty marker directory
- **WHEN** the prompts `把報告放到 Dropbox`, `Dropbox 裡還有一份`, then `Dropbox 卡住了` are given with session id `s1`
- **THEN** the outputs are prime, nothing, hint

##### Example: slash command before a Dropbox prompt

- **GIVEN** an empty marker directory
- **WHEN** the prompts `/mac-dropbox-fix:dropbox-use ~/Dropbox/a` then `Dropbox 裡的報告` are given with session id `s1`
- **THEN** both outputs are nothing

---
### Requirement: a path that reaches a Dropbox folder through a symbolic link counts

For the Bash decision, `hint.js` SHALL treat a word of the command that contains `/` (after expanding a leading `~/`, `$HOME/` or `${HOME}/`, and joining a relative word to the `cwd` field), and the `cwd` field itself, as pointing into a Dropbox folder when resolving symbolic links takes it to a path containing `Library/CloudStorage/Dropbox`. When the path does not exist, it SHALL resolve the nearest existing ancestor and keep the rest of the path as written. It SHALL look at no more than the first 32 such words. The command has not been approved yet, so it SHALL look up only paths under the home directory and SHALL NOT look up a path with a `..` component; every other path is left as written and does not count.

#### Scenario: reading through a link

- **WHEN** a reading command names a file under a symbolic link to a Dropbox folder in the home directory
- **THEN** the command is refused once

##### Example: links into a Dropbox folder

- **GIVEN** a home directory `D` containing `Library/CloudStorage/Dropbox/proj/a.txt` and a symbolic link `D/link` to `D/Library/CloudStorage/Dropbox/proj`
- **WHEN** the Bash commands below are given, each with an empty marker directory
- **THEN** the outputs are as listed

| Command | cwd | Home | Output |
| --- | --- | --- | --- |
| cat D/link/a.txt | D | D | deny |
| pdftotext D/link/missing.pdf - | D | D | deny |
| cat a.txt | D/link | D | deny |
| cat link/a.txt | D | D | deny |
| cat ~/link/a.txt | D | D | deny |
| ls D/link | D | D | nothing |
| cat D/../links/link/a.txt | D | D | nothing |
| cat D/link/a.txt | another directory | another directory | nothing |
