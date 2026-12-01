## MODIFIED Requirements

### Requirement: a path that reaches a Dropbox folder through a symbolic link counts

For the Bash decision, `hint.js` SHALL treat a word of the command that contains `/` (after expanding a leading `~/`, `$HOME/` or `${HOME}/`, and joining a relative word to the `cwd` field), and the `cwd` field itself, as pointing into a Dropbox folder when resolving symbolic links takes it to a path containing `Library/CloudStorage/Dropbox`. It SHALL resolve links one path component at a time by reading each link, and SHALL NOT look up the target of a link; a component that does not exist ends the resolution and the rest of the path is kept as written. A link target is walked component by component like the rest of the path: a relative target continues from the directory holding the link, an absolute target SHALL be the home directory or lie under it, and a `..` component SHALL drop the last component of the path resolved so far. When the resolved path would leave the home directory, resolution SHALL stop and the path SHALL NOT count. At most 16 links SHALL be followed for one path; a path that needs more SHALL NOT count. It SHALL look at no more than the first 32 such words, and SHALL look at no word of a command longer than 8192 characters (the `cwd` field is still looked at). The command has not been approved yet, so it SHALL look up only paths under the home directory and SHALL NOT look up a path with a `..` component; every other path is left as written and does not count.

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
