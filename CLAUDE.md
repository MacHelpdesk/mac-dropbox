<!-- SPECTRA:START v1.3.0 -->

# Spectra Instructions

This project uses Spectra for Spec-Driven Development(SDD). Specs live in `docs/spectra/specs/`, change proposals in `docs/spectra/changes/`.

## Skills

Each `/spectra-*` skill carries its own trigger description; these are the groups:

- Shape and plan → `/spectra-discuss`, `/spectra-propose`
- Continue tasks for an identified change → `/spectra-apply`
- Update requirements or plans for an identified change → `/spectra-ingest`
- Quality gate → `/spectra-verify`, `/spectra-review`, `/spectra-analyze`, `/spectra-audit`, `/spectra-drift`, `/spectra-debug`
- Finish → `/spectra-archive`, `/spectra-commit`

Explicit skill invocation takes precedence. Apply existing authorization within its unchanged scope.

## Workflow

discuss? → propose → apply ⇄ ingest → verify / review → archive

- `discuss` is optional — skip if requirements are clear
- Requirements change mid-work? Plan mode → `ingest` → resume `apply`

## Parked Changes

Changes can be parked（暫存）— temporarily moved out of `docs/spectra/changes/`. Parked changes won't appear in `spectra list` but can be found with `spectra list --parked`. To restore: `spectra unpark <name>`. The `/spectra-apply` and `/spectra-ingest` skills disclose parking and restore when the named operation is already explicitly requested; respect a known refusal, otherwise ask for missing authorization.

<!-- SPECTRA:END -->

# mac-dropbox — CLAUDE.md

## Purpose

Dropbox 在 Mac 上不同步時的量測與修復，以及在 Dropbox 資料夾裡動檔案之前確認檔案在不在本機。五個部分：兩個 skill（`dropbox-fix`、`dropbox-use`）、一份已知問題的知識庫（JSON）、一支量測、比對、檢查與下載的腳本、在用得上時告訴 Claude 有這些 skill 的 hook（每則訊息、每個 Bash 指令與每次 Read 都會啟動 hook 的腳本）。

與 [`mac-printer-setup`](https://github.com/MacHelpdesk/mac-printer-setup) 同一個系列：先量測，再判讀，最後才動手。

範圍是**封閉的，只有 Mac 上以 File Provider 運作的 Dropbox，而且只有兩件事**：不同步時的量測與處理；整理、複製、搬移 Dropbox 資料夾裡的檔案之前，確認檔案在不在這台 Mac 上並在使用者同意時下載。Dropbox 帳號、空間額度、分享、選擇性同步的設定、Dropbox 的網頁與 API、其他雲端服務都不涵蓋，遇到就說明沒涵蓋，不依性質相似類推。

## Skills

| Skill | 用途 |
|-------|------|
| `/mac-dropbox:dropbox-fix` | 量測 → 對照知識庫 → 向使用者說明 → 依界線處理 → 再量一次並記錄；也負責把新問題記進使用者自己的條目 |
| `/mac-dropbox:dropbox-use` | 動檔案之前：`local-status` 量 → 要下載就先問 → `download`（policy 是 `off`／`default` 時 `download-via-terminal` 加 `terminal-result`）並再量一次 → 說明複製方法的驗證狀態 |

兩個 skill 各有一套〈行為界線〉，不互相類推：`dropbox-fix` 的表不適用於 `dropbox-use`，反之亦然。

## Repo 結構

```
mac-dropbox/
├── plugin/                    # 被安裝進 Claude Code 的部分
│   ├── .claude-plugin/plugin.json
│   ├── skills/dropbox-fix/SKILL.md
│   ├── skills/dropbox-use/SKILL.md
│   ├── data/problems.json     # 知識庫
│   ├── hooks/hooks.json       # UserPromptSubmit、PreToolUse(Bash)、PreToolUse(Read)
│   └── scripts/dropbox-fix.sh、kb.js、iopolicy.js、skill-hint.sh、hint.js
├── tests/test_probe.sh、test_kb.sh、test_local.sh、test_skill_use.sh、test_hooks.sh、test_privacy.sh、fixtures/
├── docs/spectra/              # Spectra 的規格與 change
├── scripts/                   # 開發用的檢查腳本，不會被安裝
└── README.md、CLAUDE.md、AGENTS.md、CHANGELOG.md、LICENSE
```

marketplace 索引在 [`MacHelpdesk/mac-helpdesk`](https://github.com/MacHelpdesk/mac-helpdesk)，用 `git-subdir` 來源指向這個 repo 的 `plugin/`。

## Scripts

| 腳本 | 用途 | 會不會改動東西 |
|---|---|---|
| `plugin/scripts/dropbox-fix.sh` `probe`／`match`／`list`／`show`／`validate` | 量測、比對、讀知識庫 | 不會 |
| `plugin/scripts/dropbox-fix.sh restart-fileproviderd` | 對目前使用者的 `fileproviderd` 送結束訊號，等新的出現 | 會：所有雲端資料夾短暫重連 |
| `plugin/scripts/dropbox-fix.sh local-status PATH` | Dropbox 資料夾裡的檔數、僅線上的檔數與大小、僅線上的檔已在本機佔的空間（`online_only_allocated_bytes`，區塊數 × 512）、剩餘空間、`materialize_policy` | 不會 |
| `plugin/scripts/dropbox-fix.sh download PATH` | 逐檔讀取僅線上的檔，讓 Dropbox 下載；讀取在檔案的區塊數連續 `DROPBOX_FIX_READ_WAIT` 秒沒有增加、或滿 `DROPBOX_FIX_READ_MAX` 秒（預設 3600）時停，結束時仍僅線上的檔印 `still_online_only_allocated_bytes=`；`materialize_policy` 是 `off` 或 `default` 時不讀，結束碼 5；檔與檔之間停 `DROPBOX_FIX_PAUSE` 秒，`fileproviderd` 的 pid 變了（`stopped=fileproviderd_restarted`）或讀取停不下來（`stopped=read_not_stopped`）就停，結束碼 2，這兩個優先於其他停止原因 | 會：檔案下載到本機，用掉網路與磁碟；不修改、搬移或刪除檔案 |
| `plugin/scripts/dropbox-fix.sh download-via-terminal PATH` | 檢查 PATH 之後交給 `dropbox-run launch`（#36；沒有核對過的工具時結束碼 10，工具已安裝但核對複本準備不了時結束碼 1；腳本以 `exec` 變成工具）。契約：只在自己建的 `~/.local/state/mac-dropbox/runs/<run id>` 裡讀寫，`runs` 與執行目錄都要是使用者自己的、700、沒有任何 ACL；從 `/` 到 `runs` 以描述元逐層開啟與檢查（不跟隨捷徑；屬於使用者或 root、group／others 不可寫，sticky 除外；ACL 只接受 deny 項目，以 `acl_get_fd_np` 讀）；否則結束碼 1；只防別的帳號。執行目錄裡有腳本、`iopolicy.js`、`dropbox-run` 的唯讀複本，掃描由複本的 `preflight` 在執行目錄裡做；用 `/usr/bin/osascript` 叫 Terminal.app 開新視窗跑 `dropbox-run run <執行目錄>`，等 Terminal 接下指令（最多 60 秒）就返回並印 `run_id=`；`runs/lock` 的 `flock` 由 runner、`download` 與每個讀取共同持有，另一個在跑時結束碼 9，鎖由系統釋放、不會殘留；讀不到每個檔時 7；`osascript` 失敗且取消成功時結束碼 6、不印 `run_id=`，逾時或狀態不明時結束碼 6、印 `run_id=`。runner 先佔住 `claim` 再寫 `pid`、取鎖，交接檔內容不對記成 8（原因寫得進去才公布），結束碼以 rename 公布；跑的是複本，改 plugin 不影響進行中的下載 | 會：在使用者桌面開一個 Terminal 視窗，該視窗下載檔案 |
| `plugin/scripts/dropbox-fix.sh terminal-result RUN_ID [SECONDS]` | 讀那次執行（只接受 8 個英數字的 run id，目錄不是捷徑、屬於目前使用者、700、沒有任何 ACL、有標記檔；找 run 時不建立也不修改資料夾）：`started=`、`finished=`、`interrupted=`、`exit_code=`、`stopped=`、`--- download output ---` 與輸出、`--- download messages ---` 與進度訊息；`exit_code` 與 `claim` 的查看、`pid` 與執行目錄的查看、結果的三個檔的讀取都在執行目錄的鎖裡（等鎖最多 10 秒、可以被中斷，不算在 SECONDS 裡）；只剩 runner 的 `claim`、沒有 `pid` 也沒有結果的 run 回 1，不報成還在跑；沒有工具時（結束碼 10）stderr 說不要在 Finder 下載，不說改走 Finder；跑完就刪掉它寫的檔再 `rmdir`（先全部看過，有不認得的東西就整個留著；結果檔最後刪，之前失敗時可以再讀）；查不到的檔或 `claim` 不當成不存在，結束碼 1；等待中收到訊號以 128 加訊號編號結束 | 會：刪掉它讀完的執行目錄 |
| `plugin/scripts/dropbox-fix.sh terminal-cancel RUN_ID` | 等執行目錄的鎖最多 10 秒，開始之前或等鎖時被中斷就什麼都不改；只剩 runner 的 `claim`（沒有 `pid`、沒有結果）的 run 清掉殘留並回 1；其餘以指向 `cancel` 的 `claim` 取消還沒開始的執行：讀回確認後刪其他檔、再刪 `claim`、再刪標記檔，最後刪目錄，印 `cancelled=yes`（有檔刪不掉時保留 `claim` 與標記檔）；runner 已佔住時印 `cancelled=no`、`started=yes` | 會：刪掉被取消的執行目錄 |
| `plugin/scripts/dropbox-fix.sh install-tool` | 從 GitHub Release 下載 `plugin/data/dropbox-run.pin` 指定的 `dropbox-run`，SHA-256 對上才以 `rename(2)`（經 `/usr/bin/osascript`，不用 `mv`）放進 `~/.local/share/mac-dropbox/bin`，`curl` 在背景跑、最多 300 秒，任何方式結束都停掉它並刪掉下載的暫存檔；沒有 pin 時結束碼 10 | 會：下載並安裝一個執行檔 |
| `Package.swift`、`Sources/`（`dropbox-run`） | Terminal 路線的描述元檢查、ACL、鎖、執行目錄、結果與計時紀錄（#36）；只用 Darwin，沒有其他套件 | 由上面的子命令呼叫 |
| `plugin/scripts/kb.js` | 由 `dropbox-fix.sh` 呼叫，用 `osascript -l JavaScript` 讀 JSON | 不會 |
| `plugin/scripts/iopolicy.js` | 由 `dropbox-fix.sh` 呼叫，印出這個程序的 dataless materialization policy（`default`／`off`／`on`／`unknown`）；只讀，不呼叫 `setiopolicy_np` | 不會 |
| `plugin/scripts/skill-hint.sh prompt`／`bash`／`read` | hook 的入口：從 stdin 讀 hook 的輸入，印出零個或一個 JSON 物件，結束碼一律是 0 | 會：在 plugin 的資料目錄寫空的記號檔；只附說明，不擋也不核准任何指令 |
| `plugin/scripts/hint.js` | 由 `skill-hint.sh` 呼叫，解讀 hook 的輸入並判斷；詞表、動詞、路徑的封閉列舉在檔案開頭 | 不會 |

測試用替身指令取代 `pgrep`、`fileproviderctl`、`kill`（`test_probe.sh`；其中一段用系統的 `pgrep` 查它自己起的兩個程序，只讀）與 `stat`、`df`、`dd`、`osascript`（`iopolicy.js` 照設定回答；叫 Terminal 的那一次只記錄參數與輸入，不開視窗）、`pgrep`（照設定回答 `fileproviderd` 的 pid）（`test_local.sh`），不碰真的 daemon 與 Dropbox：

```bash
bash tests/test_probe.sh
bash tests/test_kb.sh
swift test                     # dropbox-run 的 ACL、權限、鎖、claim、計時紀錄與解析（tests/DropboxRunCoreTests）
bash tests/test_local.sh       # local-status、download、download-via-terminal、terminal-result、terminal-cancel、install-tool（會先 swift build，或用 DROPBOX_FIX_TOOL）
bash tests/test_skill_use.sh   # dropbox-use 的四張表與複製標籤
bash tests/test_hooks.sh       # hook 腳本、hooks.json、文件裡對 hook 的說明
bash tests/test_privacy.sh     # scripts/check-privacy.sh 的四條規則、允許值、檔名，與不在工作樹時 exit 2
```

## 紀律

- **隱私**：這是公開 repo。`fileproviderctl dump` 會印出 domain 的 UUID 與家目錄底下的路徑，這些都不寫進任何檔案。`tests/fixtures/` 的 dump 是手寫的合成檔，UUID 一律是全零，路徑沒有使用者名稱；不要把真實的 dump 貼進來再改。使用者的條目與紀錄只存在他自己的 `~/.config/mac-dropbox/`。
- **隱私檢查（`scripts/check-privacy.sh`）的範圍與邊界**：四條規則同時套在追蹤檔的內容與檔名；不在 git 工作樹、或 `git` 搜不了時 exit 2，不印 passed。已知不處理（#15）：二進位檔跳過；`.gitattributes` 標成 binary 的文字檔也跳過；沒有 commit 前的 hook（要的話寫一個 `.git/hooks/pre-commit`，內容是執行 `scripts/check-privacy.sh`；不要用 symlink，腳本會從 `.git` 底下找工作樹）；`@2x` 圖檔名、`git@` 的 SSH 網址、兩個 `@`、`.test`／`.invalid` 的位址、名稱是範例地址加上副檔名的檔（副檔名被當成網域的一段）與最上層叫 `home/`、`Users/` 的資料夾會被擋；pre-commit 檢查的是工作樹，不只是 staged 的內容；加引號的 local part、非 ASCII 網域、沒有點的主機名、含換行的檔名與這支腳本本身不檢查。
- **Spectra 會把 git 的信箱寫進 `.openspec.yaml`**（`created_by`、`archived_by` 寫成「名字 <信箱>」，信箱取自 git 的 `user.email`），Spectra 自己的設定沒有選項可以關掉。每次 `spectra new change` 或 `spectra archive` 之後，把信箱拿掉、只留名字；`scripts/check-privacy.sh` 會擋下忘了拿掉的（MacHelpdesk/mac-dropbox#12）。它只看 git 追蹤的檔案，新檔要先 `git add` 再跑。封存的檔案在 `archive/` 底下，先跑 `/archive-first:archived-unlock`，改完重新上鎖。
- **只寫實測過的行為**：知識庫每筆條目與每個解法都有 `evidence`，只有三種值。只有真的做過、再量一次確認解決的才寫 `verified`，並寫上日期與版本。README、skill、CHANGELOG 各有一張「驗證到哪裡」的表，改了行為就三處一起改。
- **動作的界線寫在各 skill 的〈行為界線〉**，每個 skill 各有四張封閉列舉的表。知識庫解法的 `class` 只有 `direct`、`ask`、`user`，`kb.js` 的 `validate` 會擋其他值。
- **新增一個 `class` 是 `direct` 或 `ask` 的解法時**，同時改三處：`problems.json`、skill〈行為界線〉對應的那張表、README。只改 JSON，skill 的表會比 JSON 嚴，那個解法實際上不會被執行。
- **新增訊號時**，同時改四處：`dropbox-fix.sh` 的 `probe`、`problems.json` 的 `signals`、`tests/test_probe.sh`、README 的輸出範例。
- **`probe` 沒有回報的訊號，以及值是 `unknown` 的訊號，條件一律不成立**（`kb.js` 的 `holds`；指名要 `unknown` 的 `equals` 除外）。讀不到 domain 時不可以輸出猜測的值；寧可少一行。
- **查程序一律經 `pgrep_mine`**（#68）：它只查目前的使用者，用 `LC_ALL=C`，並把結束碼留給呼叫端。在 UTF-8 的 locale 下，只要有一個這個使用者的程序帶不合法的 UTF-8，`pgrep` 就可能什麼都不印、以 3 結束：位元組在任何一個參數裡時 `-f` 失敗，在 argv[0] 裡時 `-x` 也失敗（macOS 27.4 量到）。結束碼 1 才是「沒有這個程序」；2 以上是查詢失敗，`pgrep` 自己的錯誤一律留在 stderr（重啟時等待途中失敗、後來又查到的，只有這一行，沒有結束碼），`probe` 印 `unknown`、`download` 照常往下讀並在 stderr 說這次沒查到、`restart-fileproviderd` 說查不到。不要接 `| head` 或 `| grep -c`，那會把結束碼丟掉。測試裡看有沒有殘留的程序用 `pids_of`（查詢失敗時印一個字，不會被當成沒有）；看程序有沒有在跑則看結束碼是不是 0。寫進 hook 檔的查詢跑在被測的腳本裡，用不到測試檔的函式，直接寫 `LC_ALL=C /usr/bin/pgrep`。
- **不要解析 dump 裡會翻譯的文字**。結構性的字（`alive`、`unable to startup`、`needs-auth`、`SqliteErrorDomain 5`）與 `last-drop-reason` 的值不會跟著系統語言變（在繁體中文的系統上看到的是英文）；`NSError` 行裡的說明文字會，所以不解析。
- **結束 `fileproviderctl dump` 要明確 kill**。把它接到提早結束的讀取端，它不會跟著停（實測掛了兩分鐘以上）。`read_dump` 要直接呼叫，不可以放在 `$(...)` 裡：它設定的 `DUMP_PID` 要留在主 shell，中途被打斷時 `cleanup` 才結束得了那個 dump。暫存檔一律放在 `need_tmpd` 建的資料夾裡。
- **`dump_result` 先看有沒有讀到欄位，再看有沒有 Dropbox**。dump 印出 provider 標頭後卡住是 `timeout`，不是「沒有 domain」；這正是延伸卡死時的樣子。
- **`domain_count` 不算隱藏的預設 domain**。`Domains.plist` 最上層除了每個帳號一個鍵，還有一個 `NSFileProviderDomainDefaultIdentifier`；只連結一個帳號的 Mac 上有兩個鍵。合成的 plist 沒帶這個鍵時測試照樣會過，這個錯是實機跑出來的，所以 `tests/fixtures/domains_*.plist` 都帶著它。
- **每一行輸出都帶來源**（`shipped` 或 `local`）。skill 靠它決定確認指令能不能直接執行；新增會印出條目的子命令時要帶上。
- **腳本維持 bash 3.2 相容**（macOS 內建的 `/bin/bash`）：不用關聯陣列、不用 `local -n`。執行期不依賴 `jq`、`python3`、`timeout`，這些 macOS 都沒有內建或不保證存在；`python3` 只出現在 CI 與 `scripts/` 的開發用檢查。
- **`download` 的每一次讀取都有上限**。讀取在背景跑，讀取還在的時候每秒讀一次檔案的區塊數（`stat -f %b`；`sleep 1` 之後先看讀取還在不在，已結束就跳過那次取樣，#64；查看與取樣是兩步，在兩步之間結束的讀取仍會被取樣一次，停止行在讀取結束後、`still_online_only_allocated_bytes` 在每個讀取結束或停不下來之後讀區塊數，是刻意的），區塊數連續 `DROPBOX_FIX_READ_WAIT` 秒沒有增加、或從開始讀滿 `DROPBOX_FIX_READ_MAX` 秒時 TERM，有上限地等，再 KILL（兩個條件在同一次檢查都成立時，算在時鐘上先到期的那一個；檢查在兩次取樣之間做，取樣的 `stat` 卡住時檢查也跟著停，#59）；有進度就延長是 0.10.3 加的，讀取期間區塊數會不會增加沒有量過（#57），延長一律受 `DROPBOX_FIX_READ_MAX` 限制，不可以改成沒有上限；任何地方都不可以無限期 `wait` 一個讀取（真的佔位檔讀取卡在核心裡時，TERM 不一定馬上生效）。`read_one` 要直接呼叫，不可以放在 `$(...)` 裡：它設定的 `READ_PID` 要留在主 shell，`cleanup` 才結束得了它。
- **`download` 能不能下載看 `materialize_policy`，不看讀取的錯誤文字**。`off` 時讀取回 `EDEADLK`，錯誤說明會隨語言變，所以先用 `iopolicy.js` 量 policy，`off` 或 `default`（跟隨系統預設 `off`）就不讀（#18）。不要在腳本裡把 policy 改成 `on` 再讀：2026-12-01 試過一次，讀取卡住約 4 分鐘仍沒下載完，原因沒查出（當天 Dropbox 本身也慢，#16）。`man getiopolicy_np` 寫明 `off` 是系統預設、會從上層程序繼承；Claude Code 的 shell、launchd 起的程序、一個第三方終端機 App 量到的是 `off`，Terminal.app 新開的視窗量到的是 `on`，由誰決定沒查出。文件裡不要寫成「Claude Code 關掉的」，也不要寫成「確定不是 Claude Code」：兩者都沒量過。
- **全域的 INT、TERM、HUP trap 都走 `on_signal`**：`PAUSING=yes` 時（`download` 正在停頓）一律印 `the pause was cut short` 並以 1 結束，其他時候是 128 加訊號編號。關 Terminal 視窗是 HUP，由 runner 轉給下載；新增會 `sleep` 的停頓時，前後要設、清 `PAUSING`。
- **`run_tool` 以 `exec` 讓包裝直接變成工具，不留下來轉送訊號**。留下來的 shell 分不出子程序什麼時候真的變成工具：bash 3.2 在 fork 前後不擋訊號，剛 fork 出來的子程序還帶著同一個 handler，這時送給它的訊號會被收走（實測 60 次掉 37 次）。`exec` 之前不要拿掉 trap、也不要清掉 `TOOL_COPY_DIR`：這段時間收到訊號要走 `on_signal`、由 EXIT 的 `cleanup` 刪掉核對複本；`cleanup keep-copy` 只清其他東西。`exec` 成功之後複本由工具自己刪（`removeOwnCopy`）。已安裝工具的核對複本放在 `~/.local/share/mac-dropbox/tool.XXXXXX`，不放 `$TMPDIR`。
- **`tests/test_local.sh` 裡五組測試用 `BASH_ENV` 加 DEBUG trap**，在腳本某一行執行前插入動作（對包裝送 TERM、在安裝目的地建資料夾、把安裝檔換成 FIFO、在 `COPY_PID=$!`、`CURL_PID=$!` 與 `READ_PID=$!` 之前送 TERM）。它們比對的是 `BASH_COMMAND` 的文字：改 `run_tool` 裡 `cleanup keep-copy` 與 `exec` 那兩行、`install_tool` 裡把下載檔設成 755 的那一行，`find_tool` 裡背景讀取開頭的 `umask 077`，或記下 `COPY_PID`、`CURL_PID`、`READ_PID` 那三行的寫法時，測試會回報「the hook never ran」，要一起改。另有一組用 `BASH_ENV` 定義 `kill` 函式，讓讀取看起來 TERM 與 KILL 都停不掉（`stuck_env`）：它只攔 `kill -0` 與 `kill -9` 加上讀取的 pid，改 `stop_read` 這兩個呼叫的寫法時要一起改。還有一組用 `BASH_ENV` 加 DEBUG trap（`set -T`）把 `SECONDS` 換成假造的時鐘（`fake_clock_env`）：先 `unset SECONDS`，它就變成普通變數、不再照真實時間走，再由 trap 移動：每個 `sleep 1` 加一秒，`read_one` 的每次 `%b`（讀取前的 `last=` 與取樣的 `now=`）加 `FAKE_SAMPLE_COST` 秒（預設 3），`download` 自己的 `t0=$SECONDS`（每次讀取之前）加 1000 秒。每個指令執行之前 trap 都檢查 `SECONDS` 還是它上次設的值，不是就留 `fake_clock_off`。trap 把看到的事照順序寫進 `fake_clock_log`：`jump`、`first`（讀取前的 `%b`）、`read`（`READ_PID=$!`）、`pause`（`read_one` 的 `sleep 1`）、`sample`、`end`（`download` 的 `rc=$?`）；`stat` 替身每次 `%b` 加一行 `blocks`。取樣之前先等那個檔的這一次讀取開始（`read_started` 裡那個檔的次數追上紀錄裡的 `read`；最多 `FAKE_START_TICKS` 輪，預設 100，每輪 0.05 秒加一次 `grep`；等不到留 `fake_clock_late`）。`fake_clock_ran` 做兩個檢查：一是 harness 有沒有作用（六種事都看到、沒有 `fake_clock_late` 與 `fake_clock_off`、看到的讀取和 `dd` 替身的是同一批），二是照順序走一遍紀錄：每次讀取之前剛好跳一次，讀取中每次停頓之後接一次取樣與一次 `%b`，或接讀取結束，中間沒有別的 `%b`。`download` 的讀取測試裡，比對停止行秒數的都用它（21 個：12 個比整行、9 個比開頭），每個都數停止行總共幾行（預期只有一行停止行的 19 個用 `one_stop_line`）。取樣成本是 0 到 3 秒：3 讓時鐘剛好落在 4 秒的上限與 wait、或剛好過了 3 秒的一秒，1 與 2 讓時鐘比輪詢數多一秒與多兩秒，用來釘住 `read_one` 的比較與取哪一個秒數（#66）。仍看真實時鐘的只有牆上時間的上下限（#69）。改上面六行（`sleep 1`、兩行 `%b`、`READ_PID=$!`、`t0=$SECONDS`、`rc=$?`）的寫法時，測試會說 trap 沒有看到哪一種（`the hook never ran`），要一起改。`pause_handshake_env` 也比對 `read_one` 的 `sleep 1`：在那一行執行之前放行 `quick` 的讀取、等它結束，所以讀取在迴圈看到它還在之後、第一次停頓之前結束（對 `read_one` 來說就是讀取在停頓中結束）。替身的成長只在那個檔的第一次讀取開始之後才算（只看 `read_started` 裡有沒有那個檔；`dd` 替身每次讀取都附加一行），讀取前的 `%b`（`scan` 的、讀取前的第一次）不算成長；讀取開始時清掉那個檔的 `read_ended`，走過 `hang` 那一支的讀取結束時寫 `read_ended`（被 TERM 結束時也寫，被 KILL 時不寫），`hang` 的讀取不寫。
- **啟動背景的 helper（`head`、`curl`、`download` 的 `dd`）前後要 `HOLD=yes`、`release_hold`**：`helper &` 與 `PID=$!` 之間收到的訊號，cleanup 手上沒有 pid 可以停。`on_signal` 在 `HOLD=yes` 時只記下來，`release_hold` 才處理。新增背景 helper 時照做。
- **runner 的 `claim` 與 `pid` 是在執行目錄的鎖內一起寫的**，只有移除會拿掉 `pid`。所以「claim 是 runner、沒有 `pid`、沒有 `exit_code`」不是進行中的 run；測試裡代表「已開始、還沒有結果」的假 run 一律用 `runner_claim`（同時寫 pid），不要只寫 `claim`。
- **清舊的核對複本（超過一天的 `tool.*`）只在工具通過核對之後做**，放在 `find_tool` 的最後。結束碼 10 或 1 的呼叫不可以刪自己複本以外的東西，所以不要把那一行往前搬。
- **`dropbox-run` 從 `main.swift` 第一行就擋住 INT、TERM、HUP**，會看訊號的子命令（`launch`、`run`、`result`、`cancel`）在固定的點處理；不看訊號的子命令（`pace`）要先 `unblockHandledSignals()`，否則收到訊號不會結束。新增子命令時二選一。
- **`dropbox_path` 的訊息一律經 `one_line` 並用 `printf '%s\n'` 寫**，不用 `echo`：開了 `xpg_echo` 的 bash 裡，`echo` 會把名稱裡的反斜線加 n 變成換行。runner 把這些訊息原樣寫進 `messages`，`terminal-result` 再原樣印出。
- **`terminal-result` 印東西一律經 `printInterruptibly`**：訊號平常是擋住的，卡在寫入裡就收不到；先看訊號或先 `poll` 再寫，中間都還有空檔（#36 第 6、7 輪）。`printInterruptibly` 讓訊號以預設動作生效，所以印之前不可以先動執行目錄，要全部印完才移除。它會先刪掉工具自己的複本，因為被訊號結束的程序不會跑到 `removeOwnCopy`。
- **判斷 runner 是不是中斷：先看程序在不在，再到鎖內看結果**，順序不可以反過來。runner 先公布結果才結束，所以「不在」之後看到的才是最終狀態；反過來會把剛跑完的報成中斷（#36 第 7 輪）。
- **`dropbox-run` 與 `dropbox-fix.sh` 用完整路徑執行 `/usr/bin/osascript`（叫 Terminal、rename）與 `/usr/bin/shasum`**，不經 `PATH`。`tests/test_local.sh` 的 `setup` 設 `DROPBOX_FIX_OSASCRIPT` 指向替身；沒設時測試會叫到真的 `osascript`、開出真的 Terminal 視窗。讀 `iopolicy.js` 與知識庫的 `osascript` 仍經 `PATH`（測試靠它回答 policy）。
- **僅線上只看 `dataless` flag，不看大小**。佔位檔的 `st_size` 是完整大小。`find` 不加 `-L`；直接給的檔案路徑是 symlink 時拒絕。
- **`download` 印出的路徑要過 `relative`**：控制字元換成 `?`，否則檔名能在 stdout 多造一行 `key=value`。不要改用 `printf %q`，它會把中文檔名變成跳脫碼。
- **hook 用絕對路徑執行 `/usr/bin/osascript` 與 `/bin/mkdir`，不經過 `PATH`**：專案可寫的 `PATH` 目錄可能放同名程式讀到 hook 的輸入（#11）。測試用 `DROPBOX_FIX_OSASCRIPT` 換成替身，不要改回 `PATH`；這個變數只給測試用，當成可信的輸入（設得到它的專案本來就能註冊自己的 hook）。印出 JSON 的 `cat` 也用 `/bin/cat`。
- **hook 只放 `additionalContext`，不放任何 `permissionDecision`**：`deny` 在 0.8.2 拿掉（維護者決定改成提醒，#37），`allow` 會跳過使用者的權限詢問。測試檢查腳本裡沒有這個字。
- **hook 任何失敗都不出聲，而且每一種提醒每個 session 最多一次**。`skill-hint.sh` 的結束碼一律是 0；先用 noclobber 建立記號檔，建立成功才印出 JSON，不要把這個順序倒過來。**`skill-hint.sh` 不可以刪記號檔**（依時間清理也不行）：記號被刪，接回來的舊 session 就會再被提醒。記號目錄只有兩個來源：`DROPBOX_FIX_HINT_DIR`（測試用）與 `CLAUDE_PLUGIN_DATA/hints`，都沒有就什麼都不印。`hooks.json` 的每個 hook 都要有 `timeout`（`PreToolUse` 的預設是 600 秒）。
- **hook 解開捷徑時只查家目錄底下、指令裡沒寫 `..` 的路徑，逐段讀捷徑（readlink），不查捷徑指向的目標**：指令還沒被核准，查 `/net`、`/Volumes` 這類路徑可能掛載網路磁碟或叫醒外接硬碟，查卡住的 File Provider 會跟著卡住（#17）。捷徑目標裡的 `..` 在逐段走的時候往上一層，不要先對整串字做正規化（`..` 前面那一段可能是捷徑）。上限：16 個捷徑、8192 個字元的指令、32 個路徑。`Library/CloudStorage/` 底下一律不 readlink：進了 Dropbox 資料夾之後只做字串上的處理，其他服務的資料夾直接停下、不算（#21）。
- **0.7.0 起 plugin 叫 `mac-dropbox`（之前是 `mac-dropbox-fix`）**：hook 的 slash 前綴新舊兩種都認，`dropbox-fix.sh` 在新資料夾沒有 `problems.local.json` 時讀舊的 `~/.config/mac-dropbox-fix/`；這兩個過渡不要拿掉，除非決定不再支援舊名稱（#27）。
- **hook 只比對解碼後的 `prompt`、`tool_input.command`、`tool_input.file_path`、`cwd`**。原始輸入裡的 `transcript_path` 與 `description` 也可能含 Dropbox；`skill-hint.sh` 對原始輸入做的只是「要不要啟動 `osascript`」的粗篩；原始輸入裡有 `\u00` 加兩個十六進位數字時一律交給 `hint.js`，因為這種跳脫可以把粗篩要找的字藏起來；粗篩之前只用 bash 內建指令（不用 `cat`、`dirname`）。測試用的家目錄是固定的假字串，不可以改回暫存目錄底下的路徑（路徑裡剛好有動詞字樣時，計數的測試會失敗）。
- **改 `hint.js` 開頭的兩個列舉（詞表、子命令）或 `skill-hint.sh` 的 `VERB_RE`（只決定指令裡的捷徑要不要查）時**，同時改四處：規格 `skill-trigger-hooks`、`tests/test_hooks.sh`、README〈plugin 會自己做的事〉、CHANGELOG。提醒的文字會影響模型載不載入 skill，改了要用 `claude -p --plugin-dir plugin` 重跑（2026-12-07 的實跑：讀小檔三次沒有載入，整批備份兩次先載入）。
- **`kb.js`、`iopolicy.js` 與 `hint.js` 跑在 JXA**：沒有 `console.log` 以外的標準輸出函式，輸出一律走檔案開頭的 `out`／`err`。語法維持 ES5，JXA 對較新的語法支援不一致。

## Git 流程

整個 MacHelpdesk 系列共用，正本在 [`mac-helpdesk` 的 CLAUDE.md](https://github.com/MacHelpdesk/mac-helpdesk/blob/main/CLAUDE.md)。這個 repo 的重點：

- `main` 永遠是可發布狀態。工作在短分支 `idd/<issue>-<slug>`，開 PR，squash merge。
- 發布是一個 PR 裡的三件事：bump `plugin.json` 的 version、更新 `CHANGELOG.md`、合併後在 `main` 打 tag `vX.Y.Z`。
- marketplace 索引追這個 repo 的 `main`，沒有釘版本。所以改了 `plugin/`（包含只改 `problems.json`）就要 bump 版本，CI 會檢查。
- CI（`.github/workflows/ci.yml`）跑六項：`/bin/bash -n`、測試、manifest 與知識庫是合法 JSON、知識庫通過 `validate`、`scripts/check-privacy.sh`、PR 上的 `scripts/check-version-bump.sh`。

## Development

- 每次改動都 bump `plugin/.claude-plugin/plugin.json` 的 version，並更新 `CHANGELOG.md`
- 改了 skill 的 description，同步 `README.md`，以及 `mac-helpdesk` 索引裡這個 plugin 的描述
- 本機測 plugin：`claude --plugin-dir plugin`；格式檢查：`claude plugin validate plugin`
- skill 內用 `${CLAUDE_PLUGIN_ROOT}/scripts/` 與 `${CLAUDE_PLUGIN_ROOT}/data/` 找腳本與知識庫
