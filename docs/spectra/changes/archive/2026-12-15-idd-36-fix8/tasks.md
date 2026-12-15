## 1. Fix

- [x] 1.1 For "terminal-result reports a run by its id": the looks under the run lock in `Result.swift`; the test of two results at the same moment accepts only a whole result or exit 1 without output, over twenty rounds.
- [x] 1.2 For "the Terminal route uses a verified dropbox-run tool or none": `no_tool` in `dropbox-fix.sh`; tests of the messages of exit code 10 for the three subcommands.
- [x] 1.3 For "the skill downloads through Terminal.app when the materialization policy is off or default": the exit 10 rows of the skill, `tests/test_skill_use.sh`, README, CHANGELOG and CLAUDE.md.
