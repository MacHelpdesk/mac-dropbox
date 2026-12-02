## MODIFIED Requirements

### Requirement: the first batch file command in a Dropbox folder is refused once

`skill-hint.sh bash` SHALL print a `PreToolUse` JSON object with `permissionDecision` equal to `deny` and a `permissionDecisionReason` containing `mac-dropbox:dropbox-use` when the decoded `tool_input.command` contains a verb from the closed list (`cp`, `mv`, `rsync`, `ditto`, `tar`, `zip`, `cat`, `head`, `tail`, `less`, `more`, `pdftotext`, `pdfinfo`, `textutil`, `unzip`, `shasum`, `md5`) at a command position and either the command or the `cwd` field points into a Dropbox folder. A command position is the start of the command, or directly after whitespace, `;`, `&`, `|`, `(`, a backquote or a quote; a verb directly preceded there by an absolute path, by a backslash, or by both also counts; the verb SHALL be followed by whitespace or the end of the command. A program written as a quoted absolute path, such as `"/bin/cp"`, also counts; a quoted bare verb such as `"cat"` does not, since it is usually an argument. Dropbox folder forms are a closed list: a path containing `Library/CloudStorage/Dropbox`, and `Dropbox` directly under the home directory written as `~/Dropbox`, `$HOME/Dropbox`, `${HOME}/Dropbox` or the expanded home path, each followed by `/`, whitespace, a quote, one of `;`, `)`, `|`, `&`, `<`, `>`, a backquote, a wildcard (`*`, `?`, `[`), or the end of the command. The word `Dropbox` and `Library/CloudStorage/Dropbox` SHALL match in any letter case. The `cwd` field points into a Dropbox folder when it contains `Library/CloudStorage/Dropbox` anywhere, or is `Dropbox` directly under the home directory or a path below it. A path that reaches a Dropbox folder through a symbolic link also counts (see the symbolic-link requirement). For every other command it SHALL print nothing and exit 0.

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

##### Example: quoted, escaped, wildcard and letter-case forms

| Command | cwd | Output |
| --- | --- | --- |
| `"/bin/cp" ~/Dropbox/a /tmp/a` | home | deny |
| `\cp ~/Dropbox/a /tmp/a` | home | deny |
| `cat ~/Dropbox*` | home | deny |
| `cat ~/dropbox/a.txt` | home | deny |

---
### Requirement: a session already using a skill is left alone

A Bash command that runs `dropbox-fix.sh` SHALL never be refused. Running means the script path is the program at the start of the command or directly after `;`, `&`, `|`, `(`, a backquote or a line break, optionally after environment assignments and one of `sh`, `bash`, `zsh`, `/bin/sh`, `/bin/bash`, `/bin/zsh`; it also counts when one of those shells is given `-c` and the quoted script starts with the script path. The script path is written unquoted, or inside double or single quotes, where it MUST be allowed to contain spaces. Such a command SHALL record the marker of the skill it belongs to: `local-status` and `download` belong to `dropbox-use`, every other subcommand to `dropbox-fix`. A command that assigns a path ending in `dropbox-fix.sh` to a variable at the same positions SHALL NOT be refused. When the same command runs that variable (`$NAME`, `${NAME}`, or either inside double quotes) at one of those positions, the subcommand after it SHALL decide the marker as above; with no such run the command SHALL record the `dropbox-fix` marker. A command in which `dropbox-fix.sh` appears only as an argument of another program SHALL be treated like any other command. A prompt that starts with `/mac-dropbox:dropbox-fix`, `/mac-dropbox-fix:dropbox-fix` (the plugin's former name), `/dropbox-fix`, `/mac-dropbox:dropbox-use`, `/mac-dropbox-fix:dropbox-use` or `/dropbox-use` SHALL record the matching marker and produce no output.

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

##### Example: the script run through a shell's -c

| Command | Output | Marker |
| --- | --- | --- |
| `bash -c "dropbox-fix.sh local-status ~/Dropbox/a"` | nothing | use |
| `sh -c 'dropbox-fix.sh probe'` | nothing | fix |

## ADDED Requirements

### Requirement: the hook runs its programs by absolute path

`skill-hint.sh` SHALL run `osascript` as `/usr/bin/osascript` and `mkdir` as `/bin/mkdir`, not through `PATH`. The environment variable `DROPBOX_FIX_OSASCRIPT` SHALL replace the `osascript` path; it exists for tests.

#### Scenario: a PATH entry named osascript

- **WHEN** a directory early in `PATH` holds a program named `osascript`
- **THEN** the hook does not run it

##### Example: PATH does not choose the program

- **GIVEN** a directory holding an `osascript` that records each run, placed first in `PATH`
- **WHEN** `skill-hint.sh bash` runs on `cat ~/Dropbox/a` with an empty marker directory
- **THEN** the recorded runs are 0 and the output is a refusal
