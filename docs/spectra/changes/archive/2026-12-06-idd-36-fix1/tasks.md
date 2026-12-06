## 1. Fix

- [x] 1.1 For "the Terminal route uses a verified dropbox-run tool or none": `find_tool` copies the installed file into a `mktemp -d` folder, checks the SHA-256 of the copy and runs the copy; wrappers run it as a child, forward INT/TERM/HUP and remove the copy; `launch` resets an ignored SIGINT; `DROPBOX_FIX_TOOL` must be absolute; `install-tool` refuses a non-file destination. Tests "the installed tool runs only as a checked copy", the tool-seam and install-onto-a-folder cases pass with the rest of `tests/test_local.sh`.
- [x] 1.2 README and CHANGELOG say how the installed tool is run and why the folders on the way need no check.
