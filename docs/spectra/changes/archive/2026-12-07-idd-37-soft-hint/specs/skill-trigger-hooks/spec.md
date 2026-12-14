## ADDED Requirements

### Requirement: a Dropbox working directory gets one reminder on a prompt that does not name Dropbox

When the decoded `prompt` does not contain `dropbox` in any letter case, is not a slash command of the plugin, and the decoded `cwd` points into a Dropbox folder (as written, or through a symbolic link as in the symbolic-link requirement), `skill-hint.sh prompt` SHALL print a `UserPromptSubmit` JSON object whose `additionalContext` contains `mac-dropbox:dropbox-use`, after creating the session's `prime` marker. The marker is shared with the reminder for a prompt that names Dropbox, so a session gets one of the two. The text SHALL say that online-only files can be downloaded after asking the user, and that a process whose `materialize_policy` is `off` or `default` cannot download them. It SHALL NOT describe a way to download that the released skill does not have.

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

### Requirement: a Bash command or Read in a Dropbox folder that is not refused gets one soft reminder

`skill-hint.sh bash` SHALL print the soft reminder when the decoded command has no verb of the closed list at a command position, does not run `dropbox-fix.sh`, and the command or the `cwd` field points into a Dropbox folder by the rules of the refusal requirement. `skill-hint.sh read` SHALL print it when the decoded `tool_input.file_path` points into a Dropbox folder, as written or through a symbolic link. The soft reminder is a `PreToolUse` JSON object whose `hookSpecificOutput` holds `hookEventName` and an `additionalContext` containing `mac-dropbox:dropbox-use`, and no `permissionDecision`. The script SHALL create the session's `soft` marker before printing it. The marker SHALL also be created whenever the session is using `dropbox-use` (the commands and slash commands that record `use` for that reason), and SHALL NOT be created by a refusal. A Bash command through a symbolic link written in the command, when neither the raw input contains `dropbox` nor the `cwd` field has a link, is not recognised.

#### Scenario: a script reads a file in a Dropbox folder

- **WHEN** the command is `python3 read.py` with the working directory in a Dropbox folder
- **THEN** stdout is one JSON object with `additionalContext` and without a permission decision

##### Example: commands that are reminded and not refused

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

##### Example: one soft reminder per session

- **GIVEN** an empty marker directory
- **WHEN** session `s1` reads two files in a Dropbox folder and then runs `python3 read.py` there, and session `s2` reads one
- **THEN** the outputs are reminder, nothing, nothing, reminder

##### Example: the soft reminder and the refusal are independent

- **GIVEN** an empty marker directory and session id `s1`
- **WHEN** `cp -R ~/Dropbox/a /tmp/a` is given twice and then `python3 read.py` inside the Dropbox folder
- **THEN** the outputs are deny, nothing, reminder

##### Example: a session using dropbox-use gets no soft reminder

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

## MODIFIED Requirements

### Requirement: the first batch file command in a Dropbox folder is refused once

`skill-hint.sh bash` SHALL print a `PreToolUse` JSON object with `permissionDecision` equal to `deny` and a `permissionDecisionReason` containing `mac-dropbox:dropbox-use` when the decoded `tool_input.command` contains a verb from the closed list (`cp`, `mv`, `rsync`, `ditto`, `tar`, `zip`, `cat`, `head`, `tail`, `less`, `more`, `pdftotext`, `pdfinfo`, `textutil`, `unzip`, `shasum`, `md5`) at a command position and either the command or the `cwd` field points into a Dropbox folder. A command position is the start of the command, or directly after whitespace, `;`, `&`, `|`, `(`, a backquote or a quote; a verb directly preceded there by an absolute path, by a backslash, or by both also counts; the verb SHALL be followed by whitespace or the end of the command. A program written as a quoted absolute path, such as `"/bin/cp"`, also counts; a quoted bare verb such as `"cat"` does not, since it is usually an argument. Dropbox folder forms are a closed list: a path containing `Library/CloudStorage/Dropbox`, and `Dropbox` directly under the home directory written as `~/Dropbox`, `$HOME/Dropbox`, `${HOME}/Dropbox` or the expanded home path, each followed by `/`, whitespace, a quote, one of `;`, `)`, `|`, `&`, `<`, `>`, a backquote, a wildcard (`*`, `?`, `[`), or the end of the command. The word `Dropbox` and `Library/CloudStorage/Dropbox` SHALL match in any letter case. The `cwd` field points into a Dropbox folder when it contains `Library/CloudStorage/Dropbox` anywhere, or is `Dropbox` directly under the home directory or a path below it. A path that reaches a Dropbox folder through a symbolic link also counts (see the symbolic-link requirement). It SHALL NOT refuse any other command; it exits 0 and prints nothing, or the soft reminder of the soft-reminder requirement.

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
| ls ~/Library/CloudStorage/Dropbox | home | reminder |
| ls ~/Dropbox/tar | home | reminder |
| cp a.txt b.txt | home | nothing |
| scp ~/Dropbox/x host: | home | reminder |

##### Example: reading commands

| Command | cwd | Output |
| --- | --- | --- |
| cat ~/Dropbox/a.txt | home | deny |
| pdftotext ~/Library/CloudStorage/Dropbox/r.pdf - | home | deny |
| head -5 notes.txt | inside the Dropbox folder | deny |
| shasum -a 256 ~/Dropbox/a.zip | home | deny |
| cat a.txt | home | nothing |
| open ~/Dropbox/a.pdf | home | reminder |
| grep x ~/Dropbox/a.txt | home | reminder |

##### Example: quoted, escaped, wildcard and letter-case forms

| Command | cwd | Output |
| --- | --- | --- |
| `"/bin/cp" ~/Dropbox/a /tmp/a` | home | deny |
| `\cp ~/Dropbox/a /tmp/a` | home | deny |
| `cat ~/Dropbox*` | home | deny |
| `cat ~/dropbox/a.txt` | home | deny |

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
| bash | command `cp -R ~/Dropbox/a /tmp/a` with `cp` and `Dropbox` written as `\u` escapes | cwd home | deny |

### Requirement: input without a word the mode looks for starts no second process

The script SHALL exit 0 without running `osascript` or any other program when all of the following hold: the raw input contains neither `dropbox` in any letter case nor `\u00` followed by two hexadecimal digits; in bash mode, the raw input contains no listed verb as a whole word (a verb not preceded or followed by a letter, digit or underscore; the JSON escapes `\n`, `\t`, `\r` and `\f` directly before or after it count as boundaries) and does not contain `dropbox-fix.sh`; and the path of the mode (`cwd` in prompt and bash mode, `file_path` in read mode) has no symbolic link among its components. The checks SHALL use bash built-ins only. The link check SHALL look only at components of a path under the home directory that is written without `..` and without JSON escapes, SHALL NOT follow a link, and SHALL NOT look at anything under `Library/CloudStorage/`. The verbs are looked for in the whole raw input, not only in the command. The script SHALL also exit 0 without running `osascript` when the session already has the markers that would silence every output of that mode (in bash mode the `soft` marker together with either the `use` marker or the absence of a listed verb; in read mode the `soft` marker; in prompt mode both the `fix` and the `prime` markers), except when the raw input contains `"/mac-dropbox:`, `"/mac-dropbox-fix:`, `"/dropbox-fix` or `"/dropbox-use` (a slash command at the start of a JSON string value, after any spaces or `\n`, `\r`, `\t`, `\f` escapes) or `dropbox-fix.sh`: such an input has to reach `hint.js` so that it records its marker. Running `dropbox-fix.sh` from Bash does not record `prime`. The raw input includes the `cwd` and `transcript_path` fields, so a session whose working directory is inside a Dropbox folder reaches `osascript` on every prompt, command and Read until the markers of that mode exist.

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
| bash | command `cat ~/Dropbox/a`, cwd home | `s1.use`, `s1.soft` | 0 |
| bash | command `concat x`, cwd home | none | 0 |

##### Example: verbs after a line break and markers recorded after a quick-exit state

| Mode | Input | Markers before | Output | Markers after |
| --- | --- | --- | --- | --- |
| bash | command `echo hi` + line break + `cp ~/Dropbox/a /tmp/b`, cwd home | none | deny | use |
| bash | command `x=1;` + tab + `cat ~/Dropbox/a.txt`, cwd home | none | deny | use |
| prompt | prompt `/mac-dropbox:dropbox-use ~/Dropbox/a` | fix, prime | nothing | fix, prime, soft, use |
| bash | command `bash dropbox-fix.sh probe`, cwd home | use | nothing | use, fix |
| bash | command `bash dropbox-fix.sh probe`, cwd home | none | nothing | fix |

##### Example: quick-exit exemption and the form-feed boundary

| Mode | Input | Markers before | Output | Markers after | `osascript` runs |
| --- | --- | --- | --- | --- | --- |
| prompt | prompt `/dropbox-use ~/Dropbox/a` | fix, prime | nothing | fix, prime, soft, use | 1 |
| prompt | prompt `/dropbox-fix` | prime, use | nothing | fix, prime, use | 1 |
| bash | command `cat notes.txt`, cwd `H/skills/dropbox-use` | use, soft | nothing | soft, use | 0 |
| bash | command `x=1;` + form feed + `cat ~/Dropbox/a.txt`, cwd home | none | deny | use | 1 |
| prompt | prompt ` /dropbox-use ~/Dropbox/a` (a leading space) | fix, prime | nothing | fix, prime, soft, use | 1 |

##### Example: osascript runs for Read and for unlisted commands

| Mode | Input | Markers before | Output | `osascript` runs |
| --- | --- | --- | --- | --- |
| read | file `/tmp/a.txt`, cwd home | none | nothing | 0 |
| read | file inside the Dropbox folder | none | reminder | 1 |
| read | file inside the Dropbox folder | soft | nothing | 0 |
| bash | command `python3 read.py`, cwd inside the Dropbox folder | soft | nothing | 0 |
| bash | command `python3 read.py`, cwd home | none | nothing | 0 |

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

### Requirement: the plugin states that it runs hooks

`README.md` SHALL contain a section that names both hook events, says the script runs on every prompt, every Bash command and every Read, and says a Bash command is refused at most once per session. The `description` in `plugin/.claude-plugin/plugin.json` SHALL mention the hooks and say that a script starts on every prompt, every Bash command and every Read. `CLAUDE.md` and both skill files SHALL say that a script starts on every prompt, every Bash command and every Read. The verification tables in `README.md` and in both skill files SHALL each contain a row for the hooks that states whether a real Claude Code run was done.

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
