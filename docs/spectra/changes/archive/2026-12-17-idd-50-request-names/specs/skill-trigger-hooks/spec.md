## MODIFIED Requirements

### Requirement: a session already using a skill is left alone

A Bash command that runs `dropbox-fix.sh` SHALL get no reminder. Running means the script path is the program at the start of the command or directly after `;`, `&`, `|`, `(`, a backquote or a line break, optionally after environment assignments and one of `sh`, `bash`, `zsh`, `/bin/sh`, `/bin/bash`, `/bin/zsh`; it also counts when one of those shells is given `-c` and the quoted script starts with the script path. The script path is written unquoted, or inside double or single quotes, where it MUST be allowed to contain spaces. Such a command SHALL record the marker of the skill it belongs to: `local-status`, `download`, `request-download`, `request-result` and `request-cancel` belong to `dropbox-use`, every other subcommand to `dropbox-fix`. A command that assigns a path ending in `dropbox-fix.sh` to a variable at the same positions SHALL get no reminder. When the same command runs that variable (`$NAME`, `${NAME}`, or either inside double quotes) at one of those positions, the subcommand after it SHALL decide the marker as above; with no such run the command SHALL record the `dropbox-fix` marker. A command in which `dropbox-fix.sh` appears only as an argument of another program SHALL be treated like any other command. A prompt that starts with `/mac-dropbox:dropbox-fix`, `/mac-dropbox-fix:dropbox-fix` (the plugin's former name), `/dropbox-fix`, `/mac-dropbox:dropbox-use`, `/mac-dropbox-fix:dropbox-use` or `/dropbox-use` SHALL record the matching marker and produce no output.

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
| bash /p/scripts/dropbox-fix.sh request-download ~/Dropbox/a | nothing | nothing |
| bash /p/scripts/dropbox-fix.sh request-result abcd1234 | nothing | nothing |
| bash /p/scripts/dropbox-fix.sh request-cancel abcd1234 | nothing | nothing |

### Requirement: a Dropbox working directory gets one reminder on a prompt that does not name Dropbox

When the decoded `prompt` does not contain `dropbox` in any letter case, is not a slash command of the plugin, and the decoded `cwd` points into a Dropbox folder (as written, or through a symbolic link as in the symbolic-link requirement), `skill-hint.sh prompt` SHALL print a `UserPromptSubmit` JSON object whose `additionalContext` contains `mac-dropbox:dropbox-use`, after creating the session's `prime` marker and then its `use` marker; it SHALL print nothing when either already exists. The `prime` marker is shared with the reminder for a prompt that names Dropbox, so a session gets one of the two; the `use` marker keeps the tool reminder from repeating this one. The text SHALL say that online-only files can be downloaded after asking the user, that a process whose `materialize_policy` is `off` or `default` cannot download them itself, that the skill then downloads through Terminal.app (`request-download`), and that the user is asked to download in Finder only when that does not work. It SHALL NOT describe a way to download that the released skill does not have.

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

### Requirement: a Bash command or Read in a Dropbox folder gets one reminder and is never refused

`skill-hint.sh bash` SHALL print the tool reminder when the decoded `tool_input.command` does not run `dropbox-fix.sh` and the command or the `cwd` field points into a Dropbox folder. `skill-hint.sh read` SHALL print it when the decoded `tool_input.file_path` points into a Dropbox folder, as written or through a symbolic link. Dropbox folder forms are a closed list: a path containing `Library/CloudStorage/Dropbox`, and `Dropbox` directly under the home directory written as `~/Dropbox`, `$HOME/Dropbox`, `${HOME}/Dropbox` or the expanded home path, each followed by `/`, whitespace, a quote, one of `;`, `)`, `|`, `&`, `<`, `>`, a backquote, a wildcard (`*`, `?`, `[`), or the end of the command. The word `Dropbox` and `Library/CloudStorage/Dropbox` SHALL match in any letter case. The `cwd` field points into a Dropbox folder when it contains `Library/CloudStorage/Dropbox` anywhere, or is `Dropbox` directly under the home directory or a path below it. A path that reaches a Dropbox folder through a symbolic link also counts (see the symbolic-link requirement). A path that reaches a Dropbox folder through a symbolic link also counts (see the symbolic-link requirement). The tool reminder is a `PreToolUse` JSON object whose `hookSpecificOutput` holds `hookEventName` and an `additionalContext` containing `mac-dropbox:dropbox-use`, and no permission decision: the script SHALL NOT refuse or approve any command or read. The script SHALL create the session's `use` marker before printing it, so a session gets it once for Bash and Read together. A link written in a command is looked at only when the input reaches `hint.js`; a command with no verb of the prefilter list, in an input without `dropbox` and with a `cwd` without links, is not recognised. The reminder SHALL say why to measure first, that the call was not blocked, that online-only files can be downloaded after asking the user, that a process whose `materialize_policy` is `off` or `default` cannot download them itself, that the skill then downloads through Terminal.app (`request-download`), and that the user is asked to download in Finder only when that does not work. For every other command or read it SHALL print nothing and exit 0.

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
