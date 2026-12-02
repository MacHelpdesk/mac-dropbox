## MODIFIED Requirements

### Requirement: a stuck-Dropbox prompt gets one hint naming dropbox-fix

`skill-hint.sh prompt` SHALL print a `UserPromptSubmit` JSON object whose `additionalContext` contains `mac-dropbox:dropbox-fix` when the decoded `prompt` field contains `dropbox` in any letter case and at least one term from the closed stuck-term list in `hint.js`. When the prompt contains `dropbox` but no stuck term, it SHALL print the prime hint instead (see the prime requirement). For every other prompt it SHALL print nothing. It SHALL exit 0 in all cases.

#### Scenario: prompt reports Dropbox not syncing

- **WHEN** the prompt names Dropbox and a stuck term
- **THEN** stdout is one JSON object with `hookSpecificOutput.hookEventName` equal to `UserPromptSubmit` and an `additionalContext` naming `mac-dropbox:dropbox-fix`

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

`skill-hint.sh bash` SHALL print a `PreToolUse` JSON object with `permissionDecision` equal to `deny` and a `permissionDecisionReason` containing `mac-dropbox:dropbox-use` when the decoded `tool_input.command` contains a verb from the closed list (`cp`, `mv`, `rsync`, `ditto`, `tar`, `zip`, `cat`, `head`, `tail`, `less`, `more`, `pdftotext`, `pdfinfo`, `textutil`, `unzip`, `shasum`, `md5`) at a command position and either the command or the `cwd` field points into a Dropbox folder. A command position is the start of the command, or directly after whitespace, `;`, `&`, `|`, `(`, a backquote or a quote; a verb directly preceded there by an absolute path also counts; the verb SHALL be followed by whitespace or the end of the command. Dropbox folder forms are a closed list: a path containing `Library/CloudStorage/Dropbox`, and `Dropbox` directly under the home directory written as `~/Dropbox`, `$HOME/Dropbox`, `${HOME}/Dropbox` or the expanded home path, each followed by `/`, whitespace, a quote, one of `;`, `)`, `|`, `&`, `<`, `>`, a backquote, or the end of the command. The `cwd` field points into a Dropbox folder when it contains `Library/CloudStorage/Dropbox` anywhere, or is `Dropbox` directly under the home directory or a path below it. A path that reaches a Dropbox folder through a symbolic link also counts (see the symbolic-link requirement). For every other command it SHALL print nothing and exit 0.

#### Scenario: copy out of a Dropbox folder

- **WHEN** the command is a `cp` whose source lies under `Library/CloudStorage/Dropbox`
- **THEN** stdout is one JSON object refusing the call and naming `mac-dropbox:dropbox-use`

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
### Requirement: a session already using a skill is left alone

A Bash command that runs `dropbox-fix.sh` SHALL never be refused. Running means the script path is the program at the start of the command or directly after `;`, `&`, `|`, `(`, a backquote or a line break, optionally after environment assignments and one of `sh`, `bash`, `zsh`, `/bin/sh`, `/bin/bash`, `/bin/zsh`. The script path is written unquoted, or inside double or single quotes, where it MUST be allowed to contain spaces. Such a command SHALL record the marker of the skill it belongs to: `local-status` and `download` belong to `dropbox-use`, every other subcommand to `dropbox-fix`. A command that assigns a path ending in `dropbox-fix.sh` to a variable at the same positions SHALL NOT be refused. When the same command runs that variable (`$NAME`, `${NAME}`, or either inside double quotes) at one of those positions, the subcommand after it SHALL decide the marker as above; with no such run the command SHALL record the `dropbox-fix` marker. A command in which `dropbox-fix.sh` appears only as an argument of another program SHALL be treated like any other command. A prompt that starts with `/mac-dropbox:dropbox-fix`, `/mac-dropbox-fix:dropbox-fix` (the plugin's former name), `/dropbox-fix`, `/mac-dropbox:dropbox-use`, `/mac-dropbox-fix:dropbox-use` or `/dropbox-use` SHALL record the matching marker and produce no output.

#### Scenario: the skill's own download then a copy

- **WHEN** a session runs `dropbox-fix.sh download` on a Dropbox path and then a `cp` from the same path
- **THEN** neither command is refused

##### Example: local-status before a copy

- **GIVEN** an empty marker directory and session id `s1`
- **WHEN** the Bash input `bash /p/scripts/dropbox-fix.sh local-status ~/Dropbox/a` is given, then `cp -R ~/Dropbox/a /tmp/a`
- **THEN** both outputs are nothing

##### Example: slash command before a stuck prompt

- **GIVEN** an empty marker directory and session id `s1`
- **WHEN** the prompt `/mac-dropbox:dropbox-fix` is given, then `Dropbox 卡住了`
- **THEN** both outputs are nothing

##### Example: script name as an argument

| First Bash input (session `s1`) | Its output | Then prompt `Dropbox 卡住了` |
| --- | --- | --- |
| tar -czf /tmp/b.tgz ~/Dropbox/dropbox-fix.sh ~/Dropbox/data | deny | hint |
| S=/p/scripts/dropbox-fix.sh; bash "$S" probe | nothing | nothing |
| cd /p && DROPBOX_FIX_READ_WAIT=5 /bin/bash scripts/dropbox-fix.sh probe | nothing | nothing |
| S=/p/scripts/dropbox-fix.sh; "$S" local-status ~/Dropbox/a | nothing | hint |

##### Example: variable run before a copy

| First Bash input (session `s1`) | Its output | Then `cp -R ~/Dropbox/a /tmp/a` |
| --- | --- | --- |
| S=/p/scripts/dropbox-fix.sh; "$S" local-status ~/Dropbox/a | nothing | nothing |
| S="${CLAUDE_PLUGIN_ROOT}/scripts/dropbox-fix.sh"; bash "$S" download ~/Dropbox/a | nothing | nothing |
| bash "/p/with space/scripts/dropbox-fix.sh" local-status ~/Dropbox/a | nothing | nothing |
| a comment line, a line break, then bash /p/scripts/dropbox-fix.sh local-status ~/Dropbox/a | nothing | nothing |
| S=/p/scripts/dropbox-fix.sh; "$S" probe | nothing | deny |

---
### Requirement: input without a word the mode looks for starts no second process

In prompt mode, when the raw input contains neither `dropbox` in any letter case nor `\u00` followed by two hexadecimal digits, the script SHALL exit 0 without running `osascript` or any other program. In bash mode it SHALL exit 0 without running `osascript` when the raw input contains no listed verb as a whole word (a verb not preceded or followed by a letter, digit or underscore; the JSON escapes `\n`, `\t`, `\r` and `\f` directly before or after it count as boundaries), does not contain `dropbox-fix.sh`, and does not contain `\u00` followed by two hexadecimal digits; the word check SHALL use the bash built-in `[[ =~ ]]`. The verbs are looked for in the whole raw input, not only in the command. The script SHALL also exit 0 without running `osascript` when the session already has the markers that would silence every hint of that mode (the `use` marker in bash mode, and both the `fix` and the `prime` markers in prompt mode), except when the raw input contains `"/mac-dropbox:`, `"/mac-dropbox-fix:`, `"/dropbox-fix` or `"/dropbox-use` (a slash command at the start of a JSON string value, after any spaces or `\n`, `\r`, `\t`, `\f` escapes) or `dropbox-fix.sh`: such an input has to reach `hint.js` so that it records its marker. Running `dropbox-fix.sh` from Bash records only that skill's marker, not `prime`. The raw input includes the `cwd` and `transcript_path` fields, so a session whose working directory is inside a Dropbox folder reaches `osascript` on every prompt until those markers exist.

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

##### Example: verbs after a line break and markers recorded after a quick-exit state

| Mode | Input | Markers before | Output | Markers after |
| --- | --- | --- | --- | --- |
| bash | command `echo hi` + line break + `cp ~/Dropbox/a /tmp/b`, cwd home | none | deny | use |
| bash | command `x=1;` + tab + `cat ~/Dropbox/a.txt`, cwd home | none | deny | use |
| prompt | prompt `/mac-dropbox:dropbox-use ~/Dropbox/a` | fix, prime | nothing | fix, prime, use |
| bash | command `bash dropbox-fix.sh probe`, cwd home | use | nothing | use, fix |
| bash | command `bash dropbox-fix.sh probe`, cwd home | none | nothing | fix |

##### Example: quick-exit exemption and the form-feed boundary

| Mode | Input | Markers before | Output | Markers after | `osascript` runs |
| --- | --- | --- | --- | --- | --- |
| prompt | prompt `/dropbox-use ~/Dropbox/a` | fix, prime | nothing | fix, prime, use | 1 |
| prompt | prompt `/dropbox-fix` | prime, use | nothing | fix, prime, use | 1 |
| bash | command `cat notes.txt`, cwd `H/skills/dropbox-use` | use | nothing | use | 0 |
| bash | command `x=1;` + form feed + `cat ~/Dropbox/a.txt`, cwd home | none | deny | use | 1 |
| prompt | prompt ` /dropbox-use ~/Dropbox/a` (a leading space) | fix, prime | nothing | fix, prime, use | 1 |

---
### Requirement: a prompt that names Dropbox gets one hint listing both skills

When the decoded `prompt` contains `dropbox` in any letter case and no stuck term, and the prompt does not start with a slash command of the plugin, `skill-hint.sh prompt` SHALL print a `UserPromptSubmit` JSON object whose `additionalContext` contains both `mac-dropbox:dropbox-fix` and `mac-dropbox:dropbox-use`, after creating the session's `prime` marker; it SHALL print nothing when that marker already exists. A slash command of the plugin SHALL create the `prime` marker as well as its own.

#### Scenario: a prompt only mentions Dropbox

- **WHEN** the prompt names Dropbox without a stuck term, twice in one session
- **THEN** the first run prints a hint naming both skills and the second prints nothing

##### Example: prime once per session

- **GIVEN** an empty marker directory
- **WHEN** the prompts `把報告放到 Dropbox`, `Dropbox 裡還有一份`, then `Dropbox 卡住了` are given with session id `s1`
- **THEN** the outputs are prime, nothing, hint

##### Example: slash command before a Dropbox prompt

- **GIVEN** an empty marker directory
- **WHEN** the prompts `/mac-dropbox:dropbox-use ~/Dropbox/a` then `Dropbox 裡的報告` are given with session id `s1`
- **THEN** both outputs are nothing
