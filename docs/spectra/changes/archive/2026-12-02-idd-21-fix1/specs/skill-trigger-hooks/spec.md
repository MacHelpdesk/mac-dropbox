## MODIFIED Requirements

### Requirement: input without a word the mode looks for starts no second process

In prompt mode, when the raw input contains neither `dropbox` in any letter case nor `\u00` followed by two hexadecimal digits, the script SHALL exit 0 without running `osascript` or any other program. In bash mode it SHALL exit 0 without running `osascript` when the raw input contains no listed verb as a whole word (a verb not preceded or followed by a letter, digit or underscore; the JSON escapes `\n`, `\t`, `\r` and `\f` directly before or after it count as boundaries), does not contain `dropbox-fix.sh`, and does not contain `\u00` followed by two hexadecimal digits; the word check SHALL use the bash built-in `[[ =~ ]]`. The verbs are looked for in the whole raw input, not only in the command. The script SHALL also exit 0 without running `osascript` when the session already has the markers that would silence every hint of that mode (the `use` marker in bash mode, and both the `fix` and the `prime` markers in prompt mode), except when the raw input contains `"/mac-dropbox-fix:`, `"/dropbox-fix` or `"/dropbox-use` (a slash command at the start of a JSON string value, after any spaces or `\n`, `\r`, `\t`, `\f` escapes) or `dropbox-fix.sh`: such an input has to reach `hint.js` so that it records its marker. Running `dropbox-fix.sh` from Bash records only that skill's marker, not `prime`. The raw input includes the `cwd` and `transcript_path` fields, so a session whose working directory is inside a Dropbox folder reaches `osascript` on every prompt until those markers exist.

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
| prompt | prompt `/mac-dropbox-fix:dropbox-use ~/Dropbox/a` | fix, prime | nothing | fix, prime, use |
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
### Requirement: a path that reaches a Dropbox folder through a symbolic link counts

For the Bash decision, `hint.js` SHALL treat a word of the command that contains `/` (after expanding a leading `~/`, `$HOME/` or `${HOME}/`, and joining a relative word to the `cwd` field), and the `cwd` field itself, as pointing into a Dropbox folder when resolving symbolic links takes it to a path containing `Library/CloudStorage/Dropbox`. It SHALL resolve links one path component at a time by reading each link, and SHALL NOT look up the target of a link; a component that does not exist ends the resolution and the rest of the path is kept as written. A link target is walked component by component like the rest of the path: a relative target continues from the directory holding the link, an absolute target SHALL be the home directory or lie under it, and a `..` component SHALL drop the last component of the path resolved so far. When the resolved path would leave the home directory, resolution SHALL stop and the path SHALL NOT count. A component under `Library/CloudStorage/` of the home directory, compared without regard to letter case, SHALL NOT be read as a link: once the walk is inside a Dropbox folder, the remaining components SHALL be handled without reading links (`..` drops the last component, other components are appended), and the path SHALL count only when the result is still under the home directory and inside a Dropbox folder; a component under `Library/CloudStorage/` that is not a Dropbox folder SHALL end the walk without counting. At most 16 links SHALL be followed for one path; a path that needs more SHALL NOT count. It SHALL look at no more than the first 32 such words, and SHALL look at no word of a command longer than 8192 characters (the `cwd` field is still looked at). The command has not been approved yet, so it SHALL look up only paths under the home directory and SHALL NOT look up a path whose text as written in the command has a `..` component (a `..` in a link target is walked as described above); every other path is left as written and does not count.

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
| cat H/Documents/rel/a.txt | deny |
| cat H/homelink/Documents/rel/a.txt | deny |
| cat H/Documents/esc/a.txt | nothing |
| cat H/la/a.txt | nothing |
| cat followed by 9000 letters and then H/Documents/rel/a.txt | nothing |
| cat H/Documents/../Documents/rel/a.txt | nothing |

##### Example: the cwd of a long command is still looked at

- **GIVEN** the home directory `H` of the previous Example
- **WHEN** the Bash command `cat` followed by 9000 letters and then `a.txt` is given with cwd `H/Documents/rel` and home `H`
- **THEN** the command is refused once

##### Example: walking inside Library/CloudStorage and other link-walk cases

- **GIVEN** the home directory `H` of the previous Example, plus a link `H/Documents/abs2` to the absolute path `H/Library/CloudStorage/Dropbox/proj`, a link `H/Documents/out2` to `../Library/CloudStorage/Dropbox/proj/../../../../..`, a link `H/Documents/gd` to `../Library/CloudStorage/OtherDrive/x`, and a link `H/Documents/gd2` to `../Library/CloudStorage/OtherDrive/../Dropbox/proj`
- **WHEN** the Bash commands below are given with cwd `H`, home `H` and an empty marker directory each
- **THEN** the outputs are as listed

| Command | Output |
| --- | --- |
| cat H/Documents/abs2/a.txt | deny |
| cat H/./Documents/rel/a.txt | deny |
| cat H//Documents/rel/a.txt | deny |
| cat H/Documents/out2/a.txt | nothing |
| cat H/Documents/gd/a.txt | nothing |
| cat H/Documents/gd2/a.txt | nothing |
| cat H/Documents/back/a.txt (a link to `../Library/CloudStorage/Dropbox/proj/../../../../Documents`) | nothing |
| cat H/Documents/pers/a.txt (a link to `../Library/CloudStorage/Dropbox-Personal/p`) | deny |
| cat H/library/cloudstorage/OtherDrive/L/a.txt (another letter case; `L` is a link to `../Dropbox/proj`) | nothing |
