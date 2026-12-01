## MODIFIED Requirements

### Requirement: input without the word dropbox starts no second process

In prompt mode, when the raw input contains neither `dropbox` in any letter case nor `\u00` followed by two hexadecimal digits, the script SHALL exit 0 without running `osascript` or any other program. In bash mode it SHALL exit 0 without running `osascript` when the raw input contains no listed verb as a whole word (a verb not preceded or followed by a letter, digit or underscore; the JSON escapes `\n`, `\t` and `\r` directly before or after it count as boundaries), does not contain `dropbox-fix.sh`, and does not contain `\u00` followed by two hexadecimal digits; the word check SHALL use the bash built-in `[[ =~ ]]`. The verbs are looked for in the whole raw input, not only in the command. The script SHALL also exit 0 without running `osascript` when the session already has the markers that would silence every hint of that mode (the `use` marker in bash mode, and both the `fix` and the `prime` markers in prompt mode), except when the raw input contains `/mac-dropbox-fix:`, `/dropbox-fix`, `/dropbox-use` or `dropbox-fix.sh`: such an input has to reach `hint.js` so that it records its marker. Running `dropbox-fix.sh` from Bash records only that skill's marker, not `prime`. The raw input includes the `cwd` and `transcript_path` fields, so a session whose working directory is inside a Dropbox folder reaches `osascript` on every prompt until those markers exist.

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

---
### Requirement: a path that reaches a Dropbox folder through a symbolic link counts

For the Bash decision, `hint.js` SHALL treat a word of the command that contains `/` (after expanding a leading `~/`, `$HOME/` or `${HOME}/`, and joining a relative word to the `cwd` field), and the `cwd` field itself, as pointing into a Dropbox folder when resolving symbolic links takes it to a path containing `Library/CloudStorage/Dropbox`. It SHALL resolve links one path component at a time by reading each link, and SHALL NOT look up the target of a link; a component that does not exist ends the resolution and the rest of the path is kept as written. When a link target, once joined to its directory, is outside the home directory or contains a `..` component, resolution SHALL stop and the path SHALL NOT count. It SHALL look at no more than the first 32 such words. The command has not been approved yet, so it SHALL look up only paths under the home directory and SHALL NOT look up a path with a `..` component; every other path is left as written and does not count.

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
