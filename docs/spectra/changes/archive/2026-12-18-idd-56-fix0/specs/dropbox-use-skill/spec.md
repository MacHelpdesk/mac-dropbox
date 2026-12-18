## MODIFIED Requirements

### Requirement: the skill explains a run that ends with files still online-only and no stop reason

Step 3 of `plugin/skills/dropbox-use/SKILL.md` SHALL have a paragraph that starts with `輸出沒有 \`stopped=\`` and covers a `download` that exits 2 with files still online-only and no `stopped=` line (for example a single large file whose read was stopped). That paragraph SHALL tell Claude to tell the user `still_online_only_allocated_bytes` (how much of those files already takes space on this Mac, which is not measured to equal the bytes downloaded), SHALL say that running `download` again with a larger `DROPBOX_FIX_READ_WAIT` or `DROPBOX_FIX_READ_MAX` needs the user's consent asked anew (the consent given for the first run does not cover it), and SHALL NOT name the Terminal-route subcommands `download-via-terminal`, `terminal-result` or `terminal-cancel`. The paragraph that starts with `輸出有 \`stopped=timeouts\`` SHALL say the same about raising either limit: ask first. The verification table of the skill (`## 驗證到哪裡`) SHALL have a row that names `st_blocks` and says `未驗證`, for whether a file's allocated blocks grow while it is read and whether they equal the bytes downloaded, and a row that names `online_only_allocated_bytes` and records that it was measured once on a real online-only file (`已實測一次`).

#### Scenario: a large file stopped without a stop reason

- **WHEN** `download` exits 2 with files still online-only and no `stopped=` line
- **THEN** the skill tells Claude to report the allocated bytes and to ask before running again with a larger limit

##### Example: the paragraph for a run without a stop reason

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 3
- **THEN** the paragraph that starts with `輸出沒有 \`stopped=\`` contains `still_online_only_allocated_bytes`, `DROPBOX_FIX_READ_MAX` and `先問`, and contains none of `download-via-terminal`, `terminal-result` and `terminal-cancel`

##### Example: the verification table marks read progress as not verified

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section `## 驗證到哪裡`
- **THEN** a row of its table contains both `st_blocks` and `未驗證`

##### Example: the timeouts paragraph asks before a larger limit

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads Step 3
- **THEN** the paragraph that starts with `輸出有 \`stopped=timeouts\`` contains `DROPBOX_FIX_READ_MAX` and `先問`

##### Example: the verification table records the measured allocated bytes

- **GIVEN** `plugin/skills/dropbox-use/SKILL.md`
- **WHEN** a test reads the section `## 驗證到哪裡`
- **THEN** exactly one row of its table contains `online_only_allocated_bytes`, and that row contains `已實測一次`
