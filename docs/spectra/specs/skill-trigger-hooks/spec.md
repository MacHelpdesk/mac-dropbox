# skill-trigger-hooks Specification

## Purpose

The plugin's hooks tell the model about the `dropbox-fix` and `dropbox-use` skills at the moment they apply, because the skill listing can omit their descriptions. This capability fixes when a hook speaks, how often, and that a failing hook never blocks a prompt or a command.

## Requirements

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
### Requirement: each skill is announced at most once per session

The script SHALL create a marker file for the session and skill before printing a hint or a reminder, and SHALL print only when that creation succeeded in this run. A second matching input with the same `session_id` SHALL produce no output, however much time has passed. A different `session_id` SHALL be treated independently. The script SHALL NOT delete marker files. A marker path that already exists in any form, including a symbolic link, SHALL count as an existing marker.

#### Scenario: the reminded command is sent again

- **WHEN** the same matching Bash input arrives twice with one session id
- **THEN** the first run prints a reminder and the second run prints nothing

##### Example: same session twice, then another session

- **GIVEN** an empty marker directory
- **WHEN** a matching Bash input with session id `s1` is given twice, then once with session id `s2`
- **THEN** the outputs are reminder, nothing, reminder

##### Example: prompt hint repeats in no session

- **GIVEN** an empty marker directory
- **WHEN** the prompt `Dropbox 卡住了` is given twice with session id `s1`
- **THEN** the outputs are hint, nothing

##### Example: an old marker survives another session

- **GIVEN** a marker directory where session `s1` was reminded once and its marker file is dated 2025-01-01
- **WHEN** a matching Bash input with session id `s2` is given, then one with session id `s1`
- **THEN** the outputs are reminder, nothing, and the marker file of `s1` still exists

##### Example: marker path is a symbolic link

- **GIVEN** a marker directory in which `s1.use` is a symbolic link to `/dev/null`
- **WHEN** a matching Bash input with session id `s1` is given
- **THEN** the output is nothing

---
### Requirement: any failure lets the prompt or command through

The script SHALL exit 0 with empty stdout when the input is not JSON, when a needed field is absent, when `osascript` fails or is absent, when the mode argument is unknown, when the session id is absent or contains a character outside `[A-Za-z0-9_-]`, and when the marker file cannot be created.

#### Scenario: the marker directory is not writable

- **WHEN** a matching Bash input arrives and the marker directory cannot be written
- **THEN** stdout is empty and the exit status is 0

##### Example: failure inputs

| Condition | Output | Exit |
| --- | --- | --- |
| stdin is `not json but dropbox cp` | nothing | 0 |
| matching Bash input, `osascript` replaced by a command that exits 1 | nothing | 0 |
| matching Bash input, marker directory is a regular file | nothing | 0 |
| matching Bash input without `session_id` | nothing | 0 |
| matching Bash input with `session_id` equal to `../x` | nothing | 0 |
| matching Bash input, mode argument `other` | nothing | 0 |

---
### Requirement: a session already using a skill is left alone

A Bash command that runs `dropbox-fix.sh` SHALL get no reminder. Running means the script path is the program at the start of the command or directly after `;`, `&`, `|`, `(`, a backquote or a line break, optionally after environment assignments and one of `sh`, `bash`, `zsh`, `/bin/sh`, `/bin/bash`, `/bin/zsh`; it also counts when one of those shells is given `-c` and the quoted script starts with the script path. The script path is written unquoted, or inside double or single quotes, where it MUST be allowed to contain spaces. Such a command SHALL record the marker of the skill it belongs to: `local-status`, `download`, `download-via-terminal`, `terminal-result` and `terminal-cancel` belong to `dropbox-use`, every other subcommand to `dropbox-fix`. A command that assigns a path ending in `dropbox-fix.sh` to a variable at the same positions SHALL get no reminder. When the same command runs that variable (`$NAME`, `${NAME}`, or either inside double quotes) at one of those positions, the subcommand after it SHALL decide the marker as above; with no such run the command SHALL record the `dropbox-fix` marker. A command in which `dropbox-fix.sh` appears only as an argument of another program SHALL be treated like any other command. A prompt that starts with `/mac-dropbox:dropbox-fix`, `/mac-dropbox-fix:dropbox-fix` (the plugin's former name), `/dropbox-fix`, `/mac-dropbox:dropbox-use`, `/mac-dropbox-fix:dropbox-use` or `/dropbox-use` SHALL record the matching marker and produce no output.

#### Scenario: the skill's own download then a copy

- **WHEN** a session runs `dropbox-fix.sh download` on a Dropbox path and then a `cp` from the same path
- **THEN** neither command gets a reminder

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
| tar -czf /tmp/b.tgz ~/Dropbox/dropbox-fix.sh ~/Dropbox/data | reminder | hint |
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
| S=/p/scripts/dropbox-fix.sh; "$S" probe | nothing | reminder |

##### Example: the script run through a shell's -c

| Command | Output | Marker |
| --- | --- | --- |
| `bash -c "dropbox-fix.sh local-status ~/Dropbox/a"` | nothing | use |
| `sh -c 'dropbox-fix.sh probe'` | nothing | fix |

##### Example: terminal subcommands belong to dropbox-use

| First Bash input (session `s1`) | Its output | Then `cp -R ~/Dropbox/a /tmp/a` |
| --- | --- | --- |
| bash /p/scripts/dropbox-fix.sh download-via-terminal ~/Dropbox/a | nothing | nothing |
| bash /p/scripts/dropbox-fix.sh terminal-result abcd1234 | nothing | nothing |
| bash /p/scripts/dropbox-fix.sh terminal-cancel abcd1234 | nothing | nothing |

---
### Requirement: only decoded prompt, command and cwd fields are matched

Matching SHALL use the decoded `prompt` and `cwd` fields in prompt mode, the decoded `tool_input.command` and `cwd` fields in bash mode, and the decoded `tool_input.file_path` field in read mode. Text in `transcript_path`, `tool_input.description` or any other field SHALL NOT cause output. In prompt mode the `cwd` field SHALL cause only the working-directory reminder. In read mode the `cwd` field SHALL NOT cause output.

#### Scenario: Dropbox appears only in the description

- **WHEN** a Bash input has command `cp a.txt b.txt`, a home-directory cwd and a description that mentions copying from Dropbox
- **THEN** stdout is empty

##### Example: fields that do not count

| Mode | Field carrying the Dropbox text | Other fields | Output |
| --- | --- | --- | --- |
| bash | `tool_input.description` is `cp files from ~/Dropbox` | command `cp a.txt b.txt`, cwd home | nothing |
| bash | `transcript_path` contains `Library-CloudStorage-Dropbox` | command `cp a.txt b.txt`, cwd home | nothing |
| prompt | `cwd` is inside the Dropbox folder | prompt `build 卡住了` | working-directory reminder, not the stuck hint |
| prompt | prompt written with `\u` escapes for `Dropbox 沒同步` | cwd home | hint |
| prompt | prompt `Dropbox 卡住了` with every letter of `Dropbox` written as a `\u` escape | cwd home | hint |
| bash | command `cp -R ~/Dropbox/a /tmp/a` with `cp` and `Dropbox` written as `\u` escapes | cwd home | reminder |

---
### Requirement: input without a word the mode looks for starts no second process

The script SHALL exit 0 without running `osascript` or any other program when all of the following hold: the raw input contains neither `dropbox` in any letter case nor `\u00` followed by two hexadecimal digits; in bash mode, the raw input contains no listed verb as a whole word (a verb not preceded or followed by a letter, digit or underscore; the JSON escapes `\n`, `\t`, `\r` and `\f` directly before or after it count as boundaries) and does not contain `dropbox-fix.sh`; and the path of the mode (`cwd` in prompt and bash mode, `file_path` in read mode) has no symbolic link among its components. The checks SHALL use bash built-ins only. The link check SHALL look only at components of a path under the home directory that is written without `..` and without JSON escapes, SHALL NOT follow a link, and SHALL NOT look at anything under `Library/CloudStorage/`, also when the path is written with `.` components, repeated slashes or other letter cases of those two names. The verbs are looked for in the whole raw input, not only in the command. The script SHALL also exit 0 without running `osascript` when the session already has the markers that would silence every output of that mode (the `use` marker in bash and read mode; both the `fix` and the `prime` markers in prompt mode), except when the raw input contains `"/mac-dropbox:`, `"/mac-dropbox-fix:`, `"/dropbox-fix` or `"/dropbox-use` (a slash command at the start of a JSON string value, after any spaces or `\n`, `\r`, `\t`, `\f` escapes) or `dropbox-fix.sh`: such an input has to reach `hint.js` so that it records its marker. Running `dropbox-fix.sh` from Bash does not record `prime`. The raw input includes the `cwd` and `transcript_path` fields, so a session whose working directory is inside a Dropbox folder reaches `osascript` on every prompt, command and Read until the markers of that mode exist.

#### Scenario: an ordinary command

- **WHEN** the Bash input is `git status` in a home-directory cwd
- **THEN** `osascript` is not run and stdout is empty

##### Example: osascript invocations counted by a stub

| Mode | Input | Markers before | osascript runs |
| --- | --- | --- | --- |
| bash | command `git status`, cwd home | none | 0 |
| bash | command `ls`, cwd inside the Dropbox folder, description `list` | none | 1 |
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
| bash | command `echo hi` + line break + `cp ~/Dropbox/a /tmp/b`, cwd home | none | reminder | use |
| bash | command `x=1;` + tab + `cat ~/Dropbox/a.txt`, cwd home | none | reminder | use |
| prompt | prompt `/mac-dropbox:dropbox-use ~/Dropbox/a` | fix, prime | nothing | fix, prime, use |
| bash | command `bash dropbox-fix.sh probe`, cwd home | use | nothing | use, fix |
| bash | command `bash dropbox-fix.sh probe`, cwd home | none | nothing | fix |

##### Example: quick-exit exemption and the form-feed boundary

| Mode | Input | Markers before | Output | Markers after | `osascript` runs |
| --- | --- | --- | --- | --- | --- |
| prompt | prompt `/dropbox-use ~/Dropbox/a` | fix, prime | nothing | fix, prime, use | 1 |
| prompt | prompt `/dropbox-fix` | prime, use | nothing | fix, prime, use | 1 |
| bash | command `cat notes.txt`, cwd `H/skills/dropbox-use` | use | nothing | use | 0 |
| bash | command `x=1;` + form feed + `cat ~/Dropbox/a.txt`, cwd home | none | reminder | use | 1 |
| prompt | prompt ` /dropbox-use ~/Dropbox/a` (a leading space) | fix, prime | nothing | fix, prime, use | 1 |

##### Example: osascript runs for Read and for unlisted commands

| Mode | Input | Markers before | Output | `osascript` runs |
| --- | --- | --- | --- | --- |
| read | file `/tmp/a.txt`, cwd home | none | nothing | 0 |
| read | file inside the Dropbox folder | none | reminder | 1 |
| read | file inside the Dropbox folder | use | nothing | 0 |
| bash | command `python3 read.py`, cwd inside the Dropbox folder | use | nothing | 0 |
| bash | command `python3 read.py`, cwd home | none | nothing | 0 |

##### Example: a path below Library/CloudStorage is not looked at, however it is written

- **GIVEN** a home directory `H` with a link `H/entry` and a link `entry` in the folder `OtherDrive` below `Library/CloudStorage`, a second home directory in which the two folder names are `LIBRARY` and `CLOUDSTORAGE`, and no markers
- **WHEN** each path below is given as the cwd of the prompt `hello`, as the cwd of the command `git status`, and as the file of a Read
- **THEN** `osascript` runs as often as the table says in each of the three modes

| Path | `osascript` runs |
| --- | --- |
| `H/Library/CloudStorage/OtherDrive/entry/a.txt` | 0 |
| `H/./Library/CloudStorage/OtherDrive/entry/a.txt` | 0 |
| `H/Library/./CloudStorage/OtherDrive/entry/a.txt` | 0 |
| `H//Library/CloudStorage/OtherDrive/entry/a.txt` | 0 |
| `H/Library//CloudStorage/OtherDrive/entry/a.txt` | 0 |
| `H/LIBRARY/CLOUDSTORAGE/OtherDrive/entry/a.txt` | 0 |
| `H/.//LIBRARY/./CLOUDSTORAGE/OtherDrive/entry/a.txt` | 0 |
| `H/entry/a.txt` | 1 |
| `H/.//entry/a.txt` | 1 |

---
### Requirement: the hook configuration is bounded and points at the plugin's script

`plugin/hooks/hooks.json` SHALL be valid JSON declaring exactly the events `UserPromptSubmit` and `PreToolUse`. `PreToolUse` SHALL have two entries, with the matchers `Bash` and `Read`. Every hook entry SHALL be of type `command`, SHALL reference `${CLAUDE_PLUGIN_ROOT}/scripts/skill-hint.sh`, and SHALL set `timeout` to 10.

#### Scenario: the configuration file is read

- **WHEN** `plugin/hooks/hooks.json` is parsed
- **THEN** it holds two events and three hooks, each with a timeout of 10 seconds

##### Example: hooks.json contents

| Event | Matcher | Command ends with | timeout |
| --- | --- | --- | --- |
| UserPromptSubmit | (none) | `skill-hint.sh" prompt` | 10 |
| PreToolUse | Bash | `skill-hint.sh" bash` | 10 |
| PreToolUse | Read | `skill-hint.sh" read` | 10 |

---
### Requirement: the plugin states that it runs hooks

`README.md` SHALL contain a section that names both hook events, says the script runs on every prompt, every Bash command and every Read, and says the hooks refuse and approve nothing and give each reminder at most once per session. The `description` in `plugin/.claude-plugin/plugin.json` SHALL mention the hooks and say that a script starts on every prompt, every Bash command and every Read. `CLAUDE.md` and both skill files SHALL say that a script starts on every prompt, every Bash command and every Read. The verification tables in `README.md` and in both skill files SHALL each contain a row for the hooks that states whether a real Claude Code run was done.

#### Scenario: a reader looks for what the plugin does on its own

- **WHEN** `README.md` is searched for `UserPromptSubmit` and `PreToolUse`
- **THEN** both are found in one section that also states the once-per-session limit

##### Example: disclosure strings

| File | Required text |
| --- | --- |
| README.md | `UserPromptSubmit`, `PreToolUse`, and the wording for once per session |
| plugin/.claude-plugin/plugin.json description | `hook` and `每則訊息、每個 Bash 指令與每次 Read` |
| plugin/skills/dropbox-fix/SKILL.md verification table | a row containing `hook` |
| CLAUDE.md, plugin/skills/dropbox-fix/SKILL.md, plugin/skills/dropbox-use/SKILL.md | `每則訊息、每個 Bash 指令與每次 Read` |
| plugin/skills/dropbox-use/SKILL.md verification table | a row containing `hook` |

---
### Requirement: the marker directory comes from two sources

The script SHALL keep marker files in the directory named by `DROPBOX_FIX_HINT_DIR` when that variable is set, otherwise in `hints` under the directory named by `CLAUDE_PLUGIN_DATA`. When neither variable is set it SHALL print nothing and exit 0.

#### Scenario: neither variable is set

- **WHEN** a matching Bash input arrives and neither `DROPBOX_FIX_HINT_DIR` nor `CLAUDE_PLUGIN_DATA` is set
- **THEN** stdout is empty and the exit status is 0

##### Example: marker directory sources

| DROPBOX_FIX_HINT_DIR | CLAUDE_PLUGIN_DATA | Output for a matching Bash input, session `s1` | Marker file |
| --- | --- | --- | --- |
| unset | `D` | reminder | `D/hints/s1.use` |
| unset | unset | nothing | none |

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

---
### Requirement: a path that reaches a Dropbox folder through a symbolic link counts

For the Bash decision, `hint.js` SHALL treat a word of the command that contains `/` (after expanding a leading `~/`, `$HOME/` or `${HOME}/`, and joining a relative word to the `cwd` field), and the `cwd` field itself, as pointing into a Dropbox folder when resolving symbolic links takes it to a path containing `Library/CloudStorage/Dropbox`. It SHALL resolve links one path component at a time by reading each link, and SHALL NOT look up the target of a link; a component that does not exist ends the resolution and the rest of the path is kept as written. A link target is walked component by component like the rest of the path: a relative target continues from the directory holding the link, an absolute target SHALL be the home directory or lie under it, and a `..` component SHALL drop the last component of the path resolved so far. When the resolved path would leave the home directory, resolution SHALL stop and the path SHALL NOT count. A component under `Library/CloudStorage/` of the home directory, compared without regard to letter case, SHALL NOT be read as a link: once the walk is inside a Dropbox folder, the remaining components SHALL be handled without reading links (`..` drops the last component, other components are appended), and the path SHALL count only when the result is still under the home directory and inside a Dropbox folder; a component under `Library/CloudStorage/` that is not a Dropbox folder SHALL end the walk without counting. At most 16 links SHALL be followed for one path; a path that needs more SHALL NOT count. It SHALL look at no more than the first 32 such words, and SHALL look at no word of a command longer than 8192 characters (the `cwd` field is still looked at). The command has not been approved yet, so it SHALL look up only paths under the home directory and SHALL NOT look up a path whose text as written in the command has a `..` component (a `..` in a link target is walked as described above); every other path is left as written and does not count.

#### Scenario: reading through a link

- **WHEN** a reading command names a file under a symbolic link to a Dropbox folder in the home directory
- **THEN** the command gets the reminder once

##### Example: links into a Dropbox folder

- **GIVEN** a home directory `D` containing `Library/CloudStorage/Dropbox/proj/a.txt` and a symbolic link `D/link` to `D/Library/CloudStorage/Dropbox/proj`
- **WHEN** the Bash commands below are given, each with an empty marker directory
- **THEN** the outputs are as listed

| Command | cwd | Home | Output |
| --- | --- | --- | --- |
| cat D/link/a.txt | D | D | reminder |
| pdftotext D/link/missing.pdf - | D | D | reminder |
| cat a.txt | D/link | D | reminder |
| cat link/a.txt | D | D | reminder |
| cat ~/link/a.txt | D | D | reminder |
| ls D/link | D | D | nothing |
| cat D/../links/link/a.txt | D | D | nothing |
| cat D/link/a.txt | another directory | another directory | nothing |

##### Example: a link that leaves the home directory

- **GIVEN** a home directory `H` with a symbolic link `H/out` to a directory `O/Library/CloudStorage/Dropbox/p` that lies outside `H`
- **WHEN** the Bash command `cat H/out/a.txt` is given with cwd `H` and home `H`
- **THEN** the output is nothing

##### Example: link targets with `..`, links to the home directory, loops and long commands

- **GIVEN** a home directory `H` containing `Library/CloudStorage/Dropbox/proj/a.txt`, a link `H/Documents/rel` to `../Library/CloudStorage/Dropbox/proj`, a link `H/homelink` to `H`, a link `H/Documents/esc` to `../../outside/Library/CloudStorage/Dropbox/p`, and links `H/la` to `lb` and `H/lb` to `la`
- **WHEN** the Bash commands below are given with cwd `H`, home `H` and an empty marker directory each
- **THEN** the outputs are as listed

| Command | Output |
| --- | --- |
| cat H/Documents/rel/a.txt | reminder |
| cat H/homelink/Documents/rel/a.txt | reminder |
| cat H/Documents/esc/a.txt | nothing |
| cat H/la/a.txt | nothing |
| cat followed by 9000 letters and then H/Documents/rel/a.txt | nothing |
| cat H/Documents/../Documents/rel/a.txt | nothing |

##### Example: the cwd of a long command is still looked at

- **GIVEN** the home directory `H` of the previous Example
- **WHEN** the Bash command `cat` followed by 9000 letters and then `a.txt` is given with cwd `H/Documents/rel` and home `H`
- **THEN** the command gets the reminder once

##### Example: walking inside Library/CloudStorage and other link-walk cases

- **GIVEN** the home directory `H` of the previous Example, plus a link `H/Documents/abs2` to the absolute path `H/Library/CloudStorage/Dropbox/proj`, a link `H/Documents/out2` to `../Library/CloudStorage/Dropbox/proj/../../../../..`, a link `H/Documents/gd` to `../Library/CloudStorage/OtherDrive/x`, and a link `H/Documents/gd2` to `../Library/CloudStorage/OtherDrive/../Dropbox/proj`
- **WHEN** the Bash commands below are given with cwd `H`, home `H` and an empty marker directory each
- **THEN** the outputs are as listed

| Command | Output |
| --- | --- |
| cat H/Documents/abs2/a.txt | reminder |
| cat H/./Documents/rel/a.txt | reminder |
| cat H//Documents/rel/a.txt | reminder |
| cat H/Documents/out2/a.txt | nothing |
| cat H/Documents/gd/a.txt | nothing |
| cat H/Documents/gd2/a.txt | nothing |
| cat H/Documents/back/a.txt (a link to `../Library/CloudStorage/Dropbox/proj/../../../../Documents`) | nothing |
| cat H/Documents/pers/a.txt (a link to `../Library/CloudStorage/Dropbox-Personal/p`) | reminder |
| cat H/library/cloudstorage/OtherDrive/L/a.txt (another letter case; `L` is a link to `../Dropbox/proj`) | nothing |

---
### Requirement: the hook runs its programs by absolute path

`skill-hint.sh` SHALL run `osascript` as `/usr/bin/osascript` and `mkdir` as `/bin/mkdir`, not through `PATH`. The environment variable `DROPBOX_FIX_OSASCRIPT` SHALL replace the `osascript` path; it exists for tests.

#### Scenario: a PATH entry named osascript

- **WHEN** a directory early in `PATH` holds a program named `osascript`
- **THEN** the hook does not run it

##### Example: PATH does not choose the program

- **GIVEN** a directory holding an `osascript` that records each run, placed first in `PATH`
- **WHEN** `skill-hint.sh bash` runs on `cat ~/Dropbox/a` with an empty marker directory
- **THEN** the recorded runs are 0 and the output is a reminder

---
### Requirement: a Dropbox working directory gets one reminder on a prompt that does not name Dropbox

When the decoded `prompt` does not contain `dropbox` in any letter case, is not a slash command of the plugin, and the decoded `cwd` points into a Dropbox folder (as written, or through a symbolic link as in the symbolic-link requirement), `skill-hint.sh prompt` SHALL print a `UserPromptSubmit` JSON object whose `additionalContext` contains `mac-dropbox:dropbox-use`, after creating the session's `prime` marker and then its `use` marker; it SHALL print nothing when either already exists. The `prime` marker is shared with the reminder for a prompt that names Dropbox, so a session gets one of the two; the `use` marker keeps the tool reminder from repeating this one. The text SHALL say that online-only files can be downloaded after asking the user, that a process whose `materialize_policy` is `off` or `default` cannot download them itself, that the skill then downloads through Terminal.app (`download-via-terminal`), and that the user is asked to download in Finder only when that does not work. It SHALL NOT describe a way to download that the released skill does not have.

#### Scenario: a prompt sent from a Dropbox folder

- **WHEN** the prompt does not name Dropbox and the working directory is in a Dropbox folder
- **THEN** stdout is one JSON object naming `mac-dropbox:dropbox-use`

##### Example: working directory reminders

| Prompt | cwd | Output |
| --- | --- | --- |
| 幫我抓這些檔放到另一個資料夾 | inside the Dropbox folder | working-directory reminder |
| hello | `~/Dropbox/a` | working-directory reminder |
| hello | a link in the home directory into a Dropbox folder | working-directory reminder |
| hello | an ordinary folder | nothing |
| 把報告放到 Dropbox | inside the Dropbox folder | prime |

##### Example: the two prompt reminders share one marker

- **GIVEN** an empty marker directory and session id `s1`, cwd inside the Dropbox folder
- **WHEN** the prompts `hello`, `hello`, `Dropbox 裡的報告`, `Dropbox 卡住了` are given
- **THEN** the outputs are working-directory reminder, nothing, nothing, stuck hint

##### Example: the working-directory reminder silences the tool reminder

- **GIVEN** an empty marker directory and session id `s1`
- **WHEN** the prompt `hello` is sent from the Dropbox folder, then `cat a.txt` and a Read are given there
- **THEN** the outputs are working-directory reminder, nothing, nothing

---
### Requirement: a Bash command or Read in a Dropbox folder gets one reminder and is never refused

`skill-hint.sh bash` SHALL print the tool reminder when the decoded `tool_input.command` does not run `dropbox-fix.sh` and the command or the `cwd` field points into a Dropbox folder. `skill-hint.sh read` SHALL print it when the decoded `tool_input.file_path` points into a Dropbox folder, as written or through a symbolic link. Dropbox folder forms are a closed list: a path containing `Library/CloudStorage/Dropbox`, and `Dropbox` directly under the home directory written as `~/Dropbox`, `$HOME/Dropbox`, `${HOME}/Dropbox` or the expanded home path, each followed by `/`, whitespace, a quote, one of `;`, `)`, `|`, `&`, `<`, `>`, a backquote, a wildcard (`*`, `?`, `[`), or the end of the command. The word `Dropbox` and `Library/CloudStorage/Dropbox` SHALL match in any letter case. The `cwd` field points into a Dropbox folder when it contains `Library/CloudStorage/Dropbox` anywhere, or is `Dropbox` directly under the home directory or a path below it. A path that reaches a Dropbox folder through a symbolic link also counts (see the symbolic-link requirement). A path that reaches a Dropbox folder through a symbolic link also counts (see the symbolic-link requirement). The tool reminder is a `PreToolUse` JSON object whose `hookSpecificOutput` holds `hookEventName` and an `additionalContext` containing `mac-dropbox:dropbox-use`, and no permission decision: the script SHALL NOT refuse or approve any command or read. The script SHALL create the session's `use` marker before printing it, so a session gets it once for Bash and Read together. A link written in a command is looked at only when the input reaches `hint.js`; a command with no verb of the prefilter list, in an input without `dropbox` and with a `cwd` without links, is not recognised. The reminder SHALL say why to measure first, that the call was not blocked, that online-only files can be downloaded after asking the user, that a process whose `materialize_policy` is `off` or `default` cannot download them itself, that the skill then downloads through Terminal.app (`download-via-terminal`), and that the user is asked to download in Finder only when that does not work. For every other command or read it SHALL print nothing and exit 0.

#### Scenario: copy out of a Dropbox folder

- **WHEN** the command is a `cp` whose source lies under `Library/CloudStorage/Dropbox`
- **THEN** stdout is one JSON object with `additionalContext` naming `mac-dropbox:dropbox-use` and without a permission decision

##### Example: commands and decisions

| Command | cwd | Output |
| --- | --- | --- |
| cp -R ~/Library/CloudStorage/Dropbox/a /tmp/b | home | reminder |
| mv ~/Dropbox/x ~/Dropbox/y | home | reminder |
| tar czf /tmp/a.tgz notes | inside the Dropbox folder | reminder |
| tar czf /tmp/a.tgz notes | `/Volumes/x/Library/CloudStorage/Dropbox/w` | reminder |
| rsync -a "$HOME/Dropbox/a/" /tmp/a/ | home | reminder |
| cd ~/Dropbox; tar czf /tmp/a.tgz notes | home | reminder |
| (cd ~/Dropbox; zip -r /tmp/a.zip x) | home | reminder |
| SRC=$HOME/Dropbox; cp -R $SRC /tmp/a | home | reminder |
| bash -c "cp -R ~/Dropbox/a /tmp/a" | home | reminder |
| /bin/cp -R ~/Dropbox/a /tmp/a | home | reminder |
| ls ~/Library/CloudStorage/Dropbox | home | reminder |
| ls ~/Dropbox/tar | home | reminder |
| cp a.txt b.txt | home | nothing |
| scp ~/Dropbox/x host: | home | reminder |

##### Example: reading commands

| Command | cwd | Output |
| --- | --- | --- |
| cat ~/Dropbox/a.txt | home | reminder |
| pdftotext ~/Library/CloudStorage/Dropbox/r.pdf - | home | reminder |
| head -5 notes.txt | inside the Dropbox folder | reminder |
| shasum -a 256 ~/Dropbox/a.zip | home | reminder |
| cat a.txt | home | nothing |
| open ~/Dropbox/a.pdf | home | reminder |
| grep x ~/Dropbox/a.txt | home | reminder |

##### Example: quoted, escaped, wildcard and letter-case forms

| Command | cwd | Output |
| --- | --- | --- |
| `"/bin/cp" ~/Dropbox/a /tmp/a` | home | reminder |
| `\cp ~/Dropbox/a /tmp/a` | home | reminder |
| `cat ~/Dropbox*` | home | reminder |
| `cat ~/dropbox/a.txt` | home | reminder |

##### Example: commands without a file verb

| Command | cwd | Output |
| --- | --- | --- |
| Rscript -e 'readxl::read_excel("a.xlsx")' | inside the Dropbox folder | reminder |
| python3 read.py | inside the Dropbox folder | reminder |
| python3 ~/Library/CloudStorage/Dropbox/read.py | home | reminder |
| python3 read.py | home | nothing |

##### Example: Read calls

| File | cwd | Output |
| --- | --- | --- |
| inside the Dropbox folder | home | reminder |
| `~/Dropbox/a.pdf` | home | reminder |
| under a link in the home directory into a Dropbox folder | home | reminder |
| `/tmp/a.txt` | home | nothing |
| a file in the home directory | inside the Dropbox folder | nothing |

##### Example: one reminder per session

- **GIVEN** an empty marker directory
- **WHEN** session `s1` reads two files in a Dropbox folder and then runs `python3 read.py` there, and session `s2` reads one
- **THEN** the outputs are reminder, nothing, nothing, reminder

##### Example: one tool reminder for commands and Read

- **GIVEN** an empty marker directory and session id `s1`
- **WHEN** `cp -R ~/Dropbox/a /tmp/a`, then `python3 read.py` in the Dropbox folder, then a Read there are given
- **THEN** the outputs are reminder, nothing, nothing, and the only marker is `use`

##### Example: a prompt that names Dropbox leaves the tool reminder available

- **GIVEN** an empty marker directory and session id `s1`
- **WHEN** the prompt `把報告放到 Dropbox` and then `cat ~/Dropbox/a.txt` are given
- **THEN** the outputs are prime, reminder

##### Example: a session using dropbox-use gets no tool reminder

| First input (session `s1`) | Then | Output of the second |
| --- | --- | --- |
| bash /p/scripts/dropbox-fix.sh local-status ~/Dropbox/a | Read in the Dropbox folder | nothing |
| prompt `/dropbox-use ~/Dropbox/a` | `python3 read.py` there | nothing |
| bash /p/scripts/dropbox-fix.sh probe | Read in the Dropbox folder | reminder |

##### Example: failing Read inputs

| Condition | Output | Exit |
| --- | --- | --- |
| stdin is `not json but dropbox` | nothing | 0 |
| `osascript` replaced by a command that exits 1 | nothing | 0 |
| no `session_id` | nothing | 0 |
| marker directory is a regular file | nothing | 0 |
