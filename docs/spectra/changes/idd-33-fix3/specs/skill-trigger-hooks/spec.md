## MODIFIED Requirements

### Requirement: a session already using a skill is left alone

A Bash command that runs `dropbox-fix.sh` SHALL never be refused. Running means the script path is the program at the start of the command or directly after `;`, `&`, `|`, `(`, a backquote or a line break, optionally after environment assignments and one of `sh`, `bash`, `zsh`, `/bin/sh`, `/bin/bash`, `/bin/zsh`; it also counts when one of those shells is given `-c` and the quoted script starts with the script path. The script path is written unquoted, or inside double or single quotes, where it MUST be allowed to contain spaces. Such a command SHALL record the marker of the skill it belongs to: `local-status`, `download`, `download-via-terminal`, `terminal-result` and `terminal-cancel` belong to `dropbox-use`, every other subcommand to `dropbox-fix`. A command that assigns a path ending in `dropbox-fix.sh` to a variable at the same positions SHALL NOT be refused. When the same command runs that variable (`$NAME`, `${NAME}`, or either inside double quotes) at one of those positions, the subcommand after it SHALL decide the marker as above; with no such run the command SHALL record the `dropbox-fix` marker. A command in which `dropbox-fix.sh` appears only as an argument of another program SHALL be treated like any other command. A prompt that starts with `/mac-dropbox:dropbox-fix`, `/mac-dropbox-fix:dropbox-fix` (the plugin's former name), `/dropbox-fix`, `/mac-dropbox:dropbox-use`, `/mac-dropbox-fix:dropbox-use` or `/dropbox-use` SHALL record the matching marker and produce no output.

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

##### Example: terminal subcommands belong to dropbox-use

| First Bash input (session `s1`) | Its output | Then `cp -R ~/Dropbox/a /tmp/a` |
| --- | --- | --- |
| bash /p/scripts/dropbox-fix.sh download-via-terminal ~/Dropbox/a | nothing | nothing |
| bash /p/scripts/dropbox-fix.sh terminal-result abcd1234 | nothing | nothing |
| bash /p/scripts/dropbox-fix.sh terminal-cancel abcd1234 | nothing | nothing |

