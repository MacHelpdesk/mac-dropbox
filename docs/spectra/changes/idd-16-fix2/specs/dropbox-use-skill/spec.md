## MODIFIED Requirements

### Requirement: the skill and README state only measured results about the cause and the workarounds

The `description` of `plugin/skills/dropbox-use/SKILL.md` SHALL name the error `Resource deadlock avoided` as a reason to use the skill. `plugin/skills/dropbox-use/SKILL.md` and `README.md` SHALL NOT attribute the dataless materialization policy to Claude Code (no `Claude Code` followed within 20 characters of the same sentence by `繼承`, `關掉`, `關閉` or `沿用`), SHALL record the `open` (LaunchServices) workaround as tried with its measured result rather than as untried, and SHALL NOT say without a condition that reading an online-only file downloads it.

#### Scenario: cause and workaround wording

- **WHEN** the skill file and the README are read
- **THEN** neither says the policy was inherited from or turned off by Claude Code, the verification row about `open` says it was tried, and the unconditional sentences about reads downloading are gone

##### Example: measured wording only

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md` and `README.md`
- **WHEN** a test searches them
- **THEN** neither contains `從 Claude Code 繼承` or `關掉了僅線上檔的自動下載`, the verification-table row of the skill that names `open` contains `試過一次` and not `未試`, the skill does not contain `讀它會觸發下載`, and the README does not contain `讀它才會下載`

##### Example: the description names the error and attribution is checked by pattern

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md` and `README.md`
- **WHEN** a test reads them
- **THEN** the skill's `description` line contains `Resource deadlock avoided`, and neither file has a match for `Claude Code[^。]{0,20}(繼承|關掉|關閉|沿用)`
