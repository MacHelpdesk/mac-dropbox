## 1. Tests and docs

- [x] 1.1 For "a path that reaches a Dropbox folder through a symbolic link counts", add the two rows to tests/test_hooks.sh (`spec-example: skill-trigger-hooks / link targets with `..`, links to the home directory, loops and long commands` and `spec-example: skill-trigger-hooks / the cwd of a long command is still looked at`); confirm by mutation that removing the written-`..` check or moving the length cap above the cwd check makes them fail.
- [x] 1.2 README and CHANGELOG say more than 16 links; dropbox-fix SKILL.md verification row and README name the 0.4.0 triggers and that a link name without `/` is not resolved. [after: 1.1]
