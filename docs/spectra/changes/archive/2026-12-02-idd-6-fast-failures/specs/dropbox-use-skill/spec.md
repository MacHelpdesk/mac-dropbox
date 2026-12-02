## ADDED Requirements

### Requirement: the skill explains a download stopped by refused reads

Step 3 of `plugin/skills/dropbox-use/SKILL.md` SHALL tell Claude, when `download` prints `stopped=fast_failures`, that the reads were refused rather than timed out, to run `local-status` and handle `materialize_policy` first, and otherwise to ask the user to check Dropbox itself (menu bar icon, paused, signed out, restarting Dropbox) before running `download` again.

#### Scenario: stopped by fast failures

- **WHEN** the skill file is read
- **THEN** Step 3 names `stopped=fast_failures` and routes it to checking the policy and Dropbox itself

##### Example: fast-failure guidance

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 3
- **THEN** it finds `stopped=fast_failures`, `materialize_policy` and `選單列` in that section
