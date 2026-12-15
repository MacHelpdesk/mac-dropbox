## MODIFIED Requirements

### Requirement: the Terminal route uses a verified dropbox-run tool or none

`dropbox-fix.sh` SHALL find the `dropbox-run` tool for `download-via-terminal`, `terminal-result` and `terminal-cancel` in this order and nowhere else: `DROPBOX_FIX_TOOL` when it is set (an absolute path to an executable regular file; set but empty, or not absolute, is no tool; it is the development and test seam and, like `$HOME`, comes from the same user, who is trusted); otherwise the pin file `plugin/data/dropbox-run.pin`, which holds exactly the two lines `version=<1 to 3 dot-separated numbers>` and `sha256=<64 lowercase hex digits>`, together with `~/.local/share/mac-dropbox/bin/dropbox-run-<version>`, a regular file that is not a symbolic link. The installed file SHALL NOT be run where it lies: `dropbox-fix.sh` SHALL read it once into a new folder made with `mktemp -d` (mode 700, owned by the current user), take the SHA-256 of that copy, and run the copy only when it equals the pinned one; the copy and its folder SHALL be removed when the subcommand ends, whatever its outcome. Because only bytes that match the pin ever run, the folders on the way to the installed file need no check of their own: another account that can change one of them can only make the check fail. The wrappers SHALL run the tool as a child, pass INT, TERM and HUP on to it, and exit with its status. When no tool is found these subcommands SHALL say why on stderr and exit 10 without creating, changing or removing anything outside that private folder; the pin file is written by the release step and is absent until a release. `dropbox-fix.sh install-tool` SHALL exit 10 without a pin file; otherwise it SHALL download the Release asset `dropbox-run` of tag `v<version>` of MacHelpdesk/mac-dropbox with `curl` into a temporary file in that bin folder (created with mode 700), and only when its SHA-256 equals the pinned one and nothing other than a regular file is at the destination SHALL it make it mode 755 and rename it to `dropbox-run-<version>`, print `installed=<path>` and exit 0; otherwise it SHALL remove the temporary file and exit 1.

#### Scenario: no tool means no Terminal

- **WHEN** neither `DROPBOX_FIX_TOOL` nor a pinned, matching binary exists
- **THEN** the Terminal subcommands exit 10 and change nothing

##### Example: no pin, exit 10

- **GIVEN** a copy of the plugin without `data/dropbox-run.pin`, `DROPBOX_FIX_TOOL` unset, and a Dropbox folder with one online-only file
- **WHEN** `download-via-terminal <folder>`, `terminal-result abcd1234` and `install-tool` run
- **THEN** each exits 10, the stubbed `osascript` records no call, and `~/.local` does not exist

##### Example: a binary that does not match the pin is not used

- **GIVEN** a pin file naming version `1.0.0` and the SHA-256 of `good`, and `~/.local/share/mac-dropbox/bin/dropbox-run-1.0.0` holding other bytes
- **WHEN** `download-via-terminal <folder>` runs
- **THEN** the exit code is 10 and stderr says the installed tool does not match

##### Example: the installed tool runs only as a checked copy

- **GIVEN** a pin naming the SHA-256 of the built tool, the tool installed with mode 600 in a `mac-dropbox` folder of mode 777, and a Dropbox folder whose files are all local
- **WHEN** `download-via-terminal <folder>` runs, and again after one byte is appended to the installed file
- **THEN** the first exits 0 with `online_only=0` (the copy ran, although the installed file is not executable), the second exits 10 and says the tool does not match, and no private copy is left in `$TMPDIR` after either

##### Example: install-tool checks the download

- **GIVEN** a pin file naming the SHA-256 of `good`, and a `curl` stub that writes `bad`
- **WHEN** `dropbox-fix.sh install-tool` runs, and again with a `curl` stub that writes `good`
- **THEN** the first exits 1 and leaves no file in the bin folder, and the second exits 0, prints `installed=`, and leaves a mode-755 `dropbox-run-1.0.0` holding `good`
