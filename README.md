# mac-dropbox

Dropbox 在 Mac 上卡住不同步時，量測 Dropbox 與 macOS File Provider 的狀態，對照一份已知問題的知識庫找出是哪一種，再照每個解法標明的界線處理。要在 Dropbox 資料夾裡整理、複製、搬移一批檔案時，也能先確認檔案在不在這台 Mac 上，需要時先問再下載。

與 [`mac-printer-setup`](https://github.com/MacHelpdesk/mac-printer-setup)、[`mac-network-test`](https://github.com/MacHelpdesk/mac-network-test) 同一個系列：先量測，再判讀，最後才動手。

> **狀態：v0.10.5。** 不同步的知識庫裡，兩筆條目在 macOS 27.3、Dropbox 280.3.5012 上實際發生並處理過，其中一筆在 Dropbox 281.3.5375 上又發生一次；其餘來自更早的事故紀錄或沒有實測，每一筆都標了狀態。檢查與下載僅線上檔案的部分，在 macOS 27.3、Dropbox 280.3.5020 的測試資料夾實測過一次；離線時的行為還沒實測。0.3.0 加上兩個 hook，在 Claude Code 2.1.327 上各實跑過，次數很少；0.4.0 讓它們也認出提到 Dropbox 的訊息、讀取指令與捷徑，這部分只在測試裡驗過。0.6.0 起 `download` 遇到 `default` 也不讀。0.5.0 讓 `local-status` 量出這個程序能不能下載檔案（`materialize_policy`）：從 Claude Code 開出的 shell 量到 `off`，這時 `download` 不讀檔。0.9.0 起這時改由 Claude 經 Terminal.app 跑下載（`download-via-terminal`），先問你；同樣的做法在 Terminal 視窗裡用手寫的流程試過兩次，第二次一次一個檔、檔與檔之間停 180 秒，剩下的五個檔都下載完；bash 版的這個子命令 2026-12-06 在真的 Terminal 與 Dropbox 上跑過一次，0.10.0 改由 Swift 小工具 `dropbox-run` 做檢查、鎖與計時，2026-12-16 在真的 Terminal 與 Dropbox 上下載成功兩次，其中一次用的是已發佈的工具。只有在封閉的五種情況下才請你在 Finder 下載。0.8.2 起 hook 不再擋任何指令，只附提醒（工作目錄、Bash、Read）；提醒送到模型在 Claude Code 2.1.337 實跑三次，0.10.0 改過的提醒文字還沒重跑。0.10.2 起 `dropbox-use` 在三個時刻先跑 `probe`（每次下載之前：要先問的在問之前、沿用同意的在跑之前；交給 Finder 之前；`download` 連續快速失敗之後），Dropbox 的 domain 啟動失敗（`startup_failed`）就停下並轉到 `dropbox-fix`，不再換下載方式重試；這個狀態實際量到一次，停下的流程沒有實際跑過。見〈驗證到哪裡〉。

## 它解決什麼

Dropbox 在 Mac 上分成兩半：選單列的主程式，以及由 macOS 的 `fileproviderd` 帶起來的延伸 `DropboxFileProvider`。實際搬檔案的是延伸。主程式看起來正常、同步卻完全不動時，問題常常在 `fileproviderd` 那一側，從 Dropbox 的畫面看不出來。

| 你遇到的 | 原因 | 知識庫條目 |
|---|---|---|
| 當機或強制關機後重開，Dropbox 一直顯示同步中但數字不動 | `fileproviderd` 啟動 Dropbox 的 domain 時自己的資料庫被鎖，啟動失敗後不會重試 | `fileprovider-domain-startup-locked` |
| 重開機後 `fileproviderd` 很吃 CPU，以為卡住 | 正在重建 Spotlight 索引，這跟檔案同步是兩件事 | `spotlight-reindex-after-unclean-shutdown` |
| 某天開始完全不同步，重開機也沒用 | 可能是同步進度指標損壞，或延伸卡死。這兩筆是線索，要另外確認 | `sync-anchor-dropped`、`fileprovider-xpc-deadlock` |
| 同步卡住，先前有人對 Dropbox 的資料庫跑過 `sqlite3` | 殘留的程序可能握著鎖 | `stray-sqlite3-on-nucleus` |

另一種情況是同步正常，但你要動資料夾裡的檔案：

| 你遇到的 | 原因 | 用哪個 |
|---|---|---|
| `ls` 看起來檔案都在、大小也對，讀起來卻很慢，或複製到一半卡住 | 檔案是僅線上的佔位檔，內容還在雲端；能讓 Dropbox 下載的程序讀它時才會下載（見下面「`Resource deadlock avoided`」那一列） | `dropbox-use`（先 `local-status` 量，再決定要不要 `download`） |
| 想先把整個資料夾下載下來再整理 | 這版 macOS 的 `fileproviderctl` 沒有下載的指令 | `download` 逐檔讀取，讓 Dropbox 下載 |
| 在 Claude Code 裡讀僅線上的檔，立刻回 `Resource deadlock avoided`；`download` 每個檔約 1 秒就失敗（量過一次） | 發出讀取的程序的 `materialize_policy` 是 `off`：讀僅線上的檔不會讓 Dropbox 下載。`man getiopolicy_np` 寫明 `off` 是系統預設、會從上層程序繼承；Claude Code 的 shell、launchd 起的程序、一個第三方終端機 App 量到的是 `off`，Terminal.app 新開的視窗量到的是 `on`，由誰決定沒查出 | `dropbox-use`：`local-status` 量到 `off` 或 `default` 時，先問你，再經 Terminal.app 的新視窗跑 `download`（`download-via-terminal`）；只有 `dropbox-use` 列出的五種情況（叫不動 Terminal、取消了沒開始的執行、視窗裡也是 `off`、第二次之後仍有僅線上的檔、沒有核對過的 `dropbox-run`）才請你在 Finder「設為離線存取」 |
| 經 Terminal 下載僅線上的檔，每個都在約 1 秒內失敗（2026-12-17 系統更新並重開機之後，另一個 session 回報過一次） | 同一時間 `probe` 量到 `domain_state=startup_failed`（Dropbox 的 File Provider domain 啟動失敗），推測是原因，未驗證。這時在 Finder「設為離線存取」預期也下載不了，未驗證 | `dropbox-use` 在每次下載之前（要先問的在問之前）、交給 Finder 之前、`download` 連續快速失敗之後會先跑 `probe`，是 `startup_failed` 就停下並轉到 `dropbox-fix` |

範圍是封閉的：Mac 上以 File Provider 運作的 Dropbox（資料夾在 `~/Library/CloudStorage` 底下），只處理兩件事：不同步時的量測與處理，以及動檔案之前確認它們在不在這台 Mac 上。Dropbox 帳號、空間額度、分享連結、選擇性同步的設定、Dropbox 的網頁與 API、其他雲端服務都不處理。

## 五個部分

| 部分 | 位置 | 做什麼 |
|---|---|---|
| skill | `/mac-dropbox:dropbox-fix` | 不同步時：量測 → 對照知識庫 → 向你說明 → 依界線處理 → 再量一次並記錄 |
| skill | `/mac-dropbox:dropbox-use` | 動檔案之前：量哪些是僅線上 → 要下載就先問 → 下載並再量一次 → 說明複製方法的驗證狀態 |
| 知識庫 | `plugin/data/problems.json` | 每筆問題的症狀、量得到的訊號、原因、解法、試過無效的做法、驗證到哪裡 |
| 腳本 | `plugin/scripts/dropbox-fix.sh`、`plugin/scripts/iopolicy.js` | 量測、比對、檢查與下載僅線上的檔案；會改動東西的子命令見下文 |
| hook | `plugin/hooks/hooks.json`、`plugin/scripts/skill-hint.sh` | 在用得上 skill 的時候告訴 Claude 有這個 skill；見〈plugin 會自己做的事〉 |

## 安裝

```bash
/plugin marketplace add MacHelpdesk/mac-helpdesk
/plugin install mac-dropbox@mac-helpdesk
```

0.7.0 之前這個 plugin 叫 `mac-dropbox-fix`。裝過舊名稱的話，先移除再裝新的，並把個人資料夾搬過去（沒搬之前，腳本仍會讀舊資料夾裡的條目）：

```
/plugin uninstall mac-dropbox-fix@mac-helpdesk
/plugin install mac-dropbox@mac-helpdesk
[ -e ~/.config/mac-dropbox ] || mv ~/.config/mac-dropbox-fix ~/.config/mac-dropbox
```

新資料夾已經存在時（例如升級後 skill 已經寫過一份紀錄），上面那行不會搬，請自己把舊資料夾的 `records/` 與 `problems.local.json` 合併進新資料夾：兩邊都有 `problems.local.json` 時，腳本只讀新的那份。

## 使用

```
Dropbox 卡住了，同步數字一直不動
→ /mac-dropbox:dropbox-fix

我要整理 Dropbox 裡的這個資料夾，先確認檔案都在本機
→ /mac-dropbox:dropbox-use
```

腳本不透過 Claude Code 也能用。clone 這個 repo 之後：

```bash
plugin/scripts/dropbox-fix.sh probe      # 量測，一行一個 訊號=值
plugin/scripts/dropbox-fix.sh match      # 量測並列出符合的已知問題：id、驗證狀態、來源、標題（結束碼 3：沒有符合的）
plugin/scripts/dropbox-fix.sh list       # 知識庫裡的每一筆
plugin/scripts/dropbox-fix.sh show <id>  # 一筆的完整內容
plugin/scripts/dropbox-fix.sh validate   # 檢查知識庫與你自己的條目

plugin/scripts/dropbox-fix.sh local-status <路徑>     # 路徑底下幾個檔、幾個僅線上、要下載多少、剩多少空間、能不能下載
plugin/scripts/dropbox-fix.sh terminal-result <run id> [秒數]   # download-via-terminal 那次跑完沒有、結束碼與輸出
plugin/scripts/dropbox-fix.sh terminal-cancel <run id>          # 取消還沒開始的那次執行

plugin/scripts/dropbox-fix.sh restart-fileproviderd   # 會改動東西，見下一節
plugin/scripts/dropbox-fix.sh download <路徑>         # 會下載檔案，見下一節
plugin/scripts/dropbox-fix.sh download-via-terminal <路徑>   # 在 Terminal.app 的新視窗跑 download，見下一節
```

`local-status` 的輸出長這樣（路徑只接受 `~/Library/CloudStorage` 底下 Dropbox 資料夾裡的）：

```
files=5
online_only=5
online_only_bytes=209715307
online_only_allocated_bytes=0
free_bytes=31457280000
materialize_policy=default
```

`online_only_allocated_bytes`（0.10.3 起）是這些僅線上的檔已經在這台 Mac 上佔的空間（區塊數 × 512），大於 0 表示至少一個仍是僅線上的檔已經在本機佔了空間。它是不是等於已下載的量、看不看得出下載到哪裡，都沒有量過（見〈驗證到哪裡〉）。範例裡的 `online_only_allocated_bytes=0` 是 0.10.3 補上的示意值，原本那次量測時還沒有這個欄位。

`materialize_policy` 是發出量測的程序讀僅線上的檔時會不會讓 Dropbox 下載：`off` 不會，讀取立刻回 `Resource deadlock avoided`（已實測）；`on` 依 `man getiopolicy_np` 讓這個程序能 materialize dataless 檔，在 Terminal.app 視窗裡用手寫流程下載完過一次（見〈驗證到哪裡〉）；`default` 依 `man getiopolicy_np` 等同系統預設的 `off`；`unknown` 是量不到。這個值會從上層程序繼承，系統預設是 `off`。2026-12-02 在 macOS 27.3 上，Terminal.app 新開的視窗量到 `on`；2026-12-05 用 `osascript` 叫 Terminal 開的視窗也是 `on`，Claude Code 開的 tmux 裡是 `off`。2026-12-01 在 macOS 27.3 上，Claude Code 的 Bash 工具與 launchd 起的一般程序量到的都是 `off`；哪些程序會是 `on`，沒有量到。

`probe` 的輸出長這樣：

```
dropbox_app=running
dropbox_extension=not_running
fileproviderd=running
stray_sqlite3=0
dump_result=ok
domain_state=startup_failed
domain_startup_error=sqlite_locked
needs_auth=no
index_dropped=no
sync_anchor_drop=no
last_drop_reason=Error while indexing a batch
last_drop_date=2026-01-01 00:00:00 +0000
pending_indexable=734720
total_indexable=1283295
```

讀得到 Dropbox 的 `Domains.plist` 時還會有一行 `domain_count`。讀不到的值不會出現，或寫成 `unknown`：系統很忙時 `fileproviderd` 對兩個索引數字回報逾時，那兩行就沒有。連結了兩個 Dropbox 帳號（`domain_count` 大於 1）時，這一版不讀 domain 的狀態。

## plugin 會自己做的事

裝了很多 skill 的機器上，Claude Code 的 skill 清單會把描述拿掉、只留名稱，Claude 就看不到「什麼時候該用這個 skill」。所以這個 plugin 帶了掛在兩個事件上的 hook（`UserPromptSubmit`，以及 `PreToolUse` 的 Bash 與 Read），在用得上的時候告訴 Claude。**hook 只附說明：不擋任何訊息、指令或讀取，也不替你核准任何東西。** 裝了這個 plugin，下面這些事就會發生：

| 事件 | 什麼時候有動作 | 做什麼 |
|---|---|---|
| `UserPromptSubmit`（你送出每一則訊息時） | 訊息提到 Dropbox | 有「卡住、不同步」這一類的詞時，隨訊息附上一段說明，告訴 Claude 有 `mac-dropbox:dropbox-fix`；沒有的話，附上的說明列出兩個 skill 各自什麼時候用 |
| `UserPromptSubmit` | 訊息沒提 Dropbox，但工作目錄在 Dropbox 資料夾裡（含經由家目錄底下的捷徑） | 隨訊息附上 `mac-dropbox:dropbox-use` 的說明 |
| `PreToolUse`（Claude 執行每一個 Bash 指令之前） | 指令寫到 Dropbox 資料夾、工作目錄在裡面，或指令經由家目錄底下的捷徑進到 Dropbox 資料夾 | 指令照常走原本的流程，附一則提醒：檔案可能是僅線上的佔位檔，讀取或搬動前先用 `mac-dropbox:dropbox-use` 量；`materialize_policy` 是 `off` 或 `default` 時這個程序自己下載不了，照 skill 先問、再經 Terminal.app 下載，不行時才請你在 Finder 下載 |
| `PreToolUse`（Read，Claude 讀一個檔之前） | 要讀的檔在 Dropbox 資料夾裡（含經由家目錄底下的捷徑） | 同上一列的提醒 |

- **每個 session 最多一次的有三種**：不同步的說明、隨訊息的說明（提到 Dropbox，或工作目錄在裡面）、工具呼叫的提醒（Bash 與 Read 共用）。工作目錄的說明出現過，就不再出工具呼叫的提醒，因為內容相同；只因訊息提到 Dropbox 出現的說明不影響工具呼叫的提醒。
- **提醒跟著工具結果送到，那個指令或 Read 已經跑過了。** 0.8.1 以前，複製、搬移、讀取類的指令在每個 session 第一次會先被擋下；0.8.2 起不擋，所以拿僅線上的檔去批次複製或打包時，模型要等那一步跑完才看到提醒。
- **成本。** 每則訊息、每個 Bash 指令與每次 Read 都會啟動一次 `skill-hint.sh`。輸入裡沒有 `dropbox` 字樣、（Bash）沒有動詞清單裡的字（`cp`、`mv`、`rsync`、`ditto`、`tar`、`zip`、`cat`、`head`、`tail`、`less`、`more`、`pdftotext`、`pdfinfo`、`textutil`、`unzip`、`shasum`、`md5`，以整個字比對）、而且工作目錄（Read 是要讀的檔）的路徑裡沒有捷徑時，它在第一步就結束。Read 那條路 0.8.2 量到：第一步結束約 10 ms、要用 `osascript` 解讀輸入時約 120 ms、提醒過之後約 14 ms（macOS 27.3，2026-12-07，各 10 次平均）；訊息與 Bash 在 0.4.0 時量到第一步約 5.5 ms、解讀輸入約 51 ms。提醒過之後，記號檔讓它在第一步結束。**例外：工作目錄或要讀的路徑裡有捷徑、但那個捷徑不通往 Dropbox 時，每次都會跑到 `osascript`**，因為沒有東西可提醒，也就沒有記號。在 Dropbox 資料夾裡開的 session，每則訊息與每個工具呼叫都走到 `osascript`，直到對應的記號都有了。
- **出錯時什麼都不說。** 輸入讀不懂、`osascript` 失敗、記號檔寫不了、逾時（10 秒），訊息、指令與 Read 都照常進行。
- **已經在用 skill 就不打擾。** 指令在執行 plugin 自己的 `dropbox-fix.sh`（或把它的路徑存進變數），或訊息是 `/mac-dropbox:…`（0.7.0 之前的 `/mac-dropbox-fix:…` 也認）、`/dropbox-fix`、`/dropbox-use` 開頭時，不附說明；屬於 `dropbox-use` 的那些（`local-status`、`download`、`download-via-terminal`、`terminal-result`、`terminal-cancel`、`/dropbox-use`）之後也不再出工具呼叫的提醒。`dropbox-fix.sh` 只是別的指令的參數（例如被打包的檔案）時不算。
- **會誤判。** 判斷只看指令的文字，不解析 shell 語法。會多提醒的情況：指令只是在文字裡寫到 Dropbox 路徑；工作目錄在 Dropbox 資料夾裡的任何指令（例如 `git status`）。會漏掉的情況：Dropbox 路徑先存進變數、在另一個指令才用到；指令裡寫的捷徑，而指令沒有動詞清單裡的字、整份輸入沒有 `dropbox` 字樣、工作目錄也沒有捷徑（例如 `python3 link/read.py`）；同一行裡既執行 `dropbox-fix.sh` 又做別的事；家目錄以外的捷徑、捷徑指向家目錄以外、指令裡寫成含 `..` 的路徑、指令裡第 33 個以後的路徑、超過 8192 個字元的指令裡的路徑、要經過超過 16 個捷徑的路徑、沒有 `/` 的捷徑名稱（指令還沒被核准，這些路徑一律不去查，以免掛載網路磁碟或叫醒外接硬碟）；捷徑本身指向的 `../…` 會照常解開，只要結果仍在家目錄底下；`~/Library/CloudStorage` 底下的路徑（不分大小寫）一律不讀捷徑：Dropbox 資料夾裡的捷徑不解開，其他雲端服務的資料夾直接不算。
- **只看 Bash 與 Read。** 其他工具（例如 Edit、Write、Glob、Grep）不在範圍內。
- **寫入的東西。** 每個 session 最多三個空的記號檔，放在 Claude Code 給這個 plugin 的資料目錄（`CLAUDE_PLUGIN_DATA`）底下的 `hints/`，檔名是 session 的代號。hook 不會刪這些檔：記號在，同一個 session 才不會被提醒第二次，隔多久接回來都一樣。想清掉可以自己刪 `hints/` 資料夾，影響只是進行中的 session 可能再被告知一次。Claude Code 沒有提供這個資料目錄時，hook 什麼都不做。hook 不讀你的檔案內容，不連網路；為了認出捷徑，它會查家目錄底下、指令裡寫到的路徑指向哪裡（只查路徑，不讀內容）。
- 詞表、子命令與路徑的寫法是封閉列舉，在 `plugin/scripts/hint.js` 開頭；動詞清單在 `plugin/scripts/skill-hint.sh` 的粗篩裡，只用來決定指令裡的捷徑要不要查。不想要這些 hook，目前的做法是停用這個 plugin，兩個 skill 也會一起停用。只關掉這個 plugin 的 hook、留下 skill 的做法，沒有驗證過。

## 會改動東西的子命令

`restart-fileproviderd` 對目前使用者的 `fileproviderd` 送結束訊號，等 launchd 啟動新的。iCloud 雲碟、Google Drive、OneDrive 這些同一個 daemon 管的雲端資料夾會跟著中斷幾秒再重連。它不動任何資料庫檔，也不動 Dropbox 的帳號連結。

`download` 逐檔讀取路徑底下僅線上的檔案，讓 Dropbox 把它們下載到這台 Mac；會用掉網路與磁碟空間，但不修改、搬移或刪除任何檔案。

- `materialize_policy` 是 `off` 或 `default` 時一個檔都不讀，印出 `materialize_policy=<值>`，結束碼 5：`off` 的程序讀了只會失敗（已實測），`default` 跟隨系統預設 `off`。
- 剩餘空間小於要下載的總量時，一個檔都不讀，結束碼 4。
- 讀取期間每秒看一次檔案在本機佔的區塊數（只讀 metadata）：連續 `DROPBOX_FIX_READ_WAIT` 秒（預設 300）沒有增加，或從開始讀已過 `DROPBOX_FIX_READ_MAX` 秒（預設 3600，0.10.3 起），就停掉這次讀取；被停掉的那一行進度寫出是哪個上限（兩個都過了時寫先到期的那個），以及那個檔已在本機佔了多少。這兩個時間也看時鐘，`stat` 變慢時不會拉長，但檢查要等 `stat` 返回才做（#59），Mac 睡眠的時間也算進去（#61）。讀取期間區塊數會不會增加沒有量過；不增加時就和 0.10.2 以前一樣，`DROPBOX_FIX_READ_WAIT` 秒停。實測一次（0.10.2 以前）：200 MB 的檔第一輪被停掉之後，第二輪 1 秒就讀完。`DROPBOX_FIX_READ_MAX` 不是 1 到 5 位數字（空值也算）時是用法錯誤（結束碼 64），前導零讀成十進位。
- 上一輪有檔案下載成功才跑下一輪，最多三輪；連續三個檔逾時就停（`stopped=timeouts`），這通常是沒有網路。
- 結束時還是僅線上的檔逐一列成 `online_only_file=`，在它們之前印 `still_online_only_allocated_bytes=`（這些檔已在本機佔的空間，0.10.3 起），結束碼 2；stderr 每讀一個檔印一行進度。
- 路徑底下有子資料夾列不出來、列檔或排序失敗、或有檔案的 flags 讀不到時，一個檔都不讀，結束碼 7（0.9.0 起；`local-status` 這時多印 `scan_errors=`）。
- 一次只讀一個檔，檔與檔之間停 `DROPBOX_FIX_PAUSE` 秒（預設 0，`dropbox-use` 一律帶 180）。讀檔前記下 `fileproviderd` 的 pid，每讀完一個、每停完一次都比對；變了就不再讀，印 `stopped=fileproviderd_restarted`，結束碼 2（0.9.0 起；2026-12-05 連續讀檔時 `fileproviderd` 自己結束過一次，#34）。開始時沒有 `fileproviderd` 在跑就不比對。查 pid 失敗時那一次不比對、照常往下讀，stderr 印 `fileproviderd could not be looked up`；一開始就失敗則整次都不比對（0.10.5 起，#68）。某個讀取停不下來也不再讀，印 `stopped=read_not_stopped`，結束碼 2。這兩個停止原因優先於 `stopped=timeouts` 與 `stopped=fast_failures`。
- 下載途中檔案清單或結果寫不進去、讀不完整時，不印摘要，結束碼 1（結果不明，要再跑 `local-status`）。

`download-via-terminal` 在 `materialize_policy` 是 `off` 或 `default` 時使用：Claude 的程序讀不了，Terminal.app 新開的視窗裡量到過 `on`。

- 檢查路徑與剩餘空間的方式與 `download` 相同（結束碼 1、4、7）；沒有僅線上的檔就印 `online_only=0`，不開 Terminal。
- 契約：交給 Terminal 的東西與這次執行寫出的所有檔案（下載清單、進度、結果、停止原因、`osascript` 的錯誤訊息），都只放在它自己建立的執行目錄 `~/.local/state/mac-dropbox/runs/<run id>` 裡，鎖與 `last-read` 放在 `runs` 資料夾。這些檢查、鎖與計時由 Swift 寫的小工具 `dropbox-run` 做（0.10.0 起，#36；原始碼在 repo 根目錄的 `Package.swift` 與 `Sources/`）：它把家目錄解析成實體路徑一次，從 `/` 開始逐層以檔案描述元開啟（不跟隨捷徑），每一層都用剛開啟的描述元檢查之後才開或建立下一層，不再用名稱重找。`runs` 資料夾與執行目錄都必須是你自己的、權限剛好 700（sticky 與 set-id 位元也不能有）、沒有任何 ACL 項目（ACL 讀不到也算有）。路上的每一層都必須以 UID 屬於你或 root、group 與 others 不能寫（有 sticky bit 的除外），ACL 以 `acl_get_fd_np` 逐項讀它的種類：只有 deny 項目可以放行，有 allow 或其他種類的項目、或讀不到，就不通過。只收回權限的 deny 項目不擋：deny 只會拿走權限，不會讓別的帳號能改那一層，macOS 的家目錄常帶 `group:everyone deny delete`（是否帶依設定而定），不放行的話這樣的 Mac 都會被拒絕。這是維護者 2026-12-06 的決定。不符合就不開 Terminal，結束碼 1，既有資料夾的權限不會被改。`terminal-result`、`terminal-cancel` 找 run 時用同一套檢查，不建立任何東西。runner 開始時也再檢查一次自己的執行目錄與 `runs`。
- 只防別的帳號。同一個帳號的程序本來就能讀寫這些檔案，視為可信；檢查與使用之間被同帳號的程序換掉檔案，不在防範範圍內。
- 建一個以 8 個英數字為名的執行目錄，寫入標記檔與當下 `dropbox-fix.sh`、`iopolicy.js`、`dropbox-run` 的複本（腳本複本要先通過 `bash -n`，否則不開 Terminal、結束碼 1），在執行目錄裡用腳本複本做掃描與空間檢查，再寫入路徑與停頓秒數，都是唯讀檔。用 `/usr/bin/osascript`（完整路徑，不經 `PATH`；測試用 `DROPBOX_FIX_OSASCRIPT` 換成替身）叫 Terminal 開新視窗跑複本的 `dropbox-run run <執行目錄>`，等 Terminal 接下指令（最多 `DROPBOX_FIX_OSA_WAIT` 秒）就返回並印 `run_id=`。家目錄的實體路徑含反斜線時不交給 Terminal（結束碼 1）：Terminal 用使用者自己的 shell 跑那一行，有些 shell（例如 fish）對引號裡的反斜線解讀不同。AppleScript 是固定的文字，工具與執行目錄只以參數傳入、用 `quoted form of` 引號化，檔名不會變成 AppleScript 或 shell 的原始碼；視窗裡只顯示啟動那次執行的一行，檔名寫在執行目錄的輸出檔裡。
- 一次只能有一個 Terminal 下載。runner 對一般檔 `runs/lock` 取得系統的檔案鎖（`flock`），它啟動的 `download` 與每一個讀取都繼承同一個描述元，最後一個結束時由系統釋放：讀取還活著時鎖不會放，runner 被強制結束也不會留下殘留的鎖，所以沒有要手動清的東西。另一個在跑時，`download-via-terminal` 不開 Terminal、結束碼 9（建立執行目錄前與叫 Terminal 前各查一次），runner 也拒絕（結果的 `exit_code=9`）。
- runner 先確認自己的執行目錄與 `runs` 符合契約，不符合就什麼都不寫、結束（`terminal-result` 會找不到這個 run）。接著先建立符號連結 `claim`（指向 `runner`）佔住這次執行，已經有 `claim` 就什麼都不做；佔住之後才寫 `pid`、取鎖（最多試五次、間隔 0.2 秒）；確認 `path` 剛好一個非空路徑、`pause` 剛好一行數字，不符合就不讀，結束碼記成 8；拒絕的原因寫得進 `output` 才公布結束碼。`download` 在自己的 process group 裡跑，標準輸入是 `/dev/null`、標準輸出寫進 `output`、進度訊息寫進 `messages`，視窗收到的 Ctrl-C 或關窗訊號由 runner 轉給它。runner 跑的是執行目錄裡的複本，下載途中改了或更新了 plugin 也不會影響它（2026-12-05 看過一次：從工作樹跑的下載中途腳本被改寫，檔案都下載完了，結束碼卻因 bash 讀到改寫後的內容而報錯）。`download` 的工作清單放在執行目錄的 `work` 裡；每個讀取前在 `runs/last-read` 記 `pending`、讀完記 `done`（停不下來的讀取留著 `pending`），紀錄是一行 `mac-dropbox-pace 1 <開機 uuid> <單調時鐘奈秒> <狀態>`。下一次執行的第一個讀取前，只有同一次開機的 `done` 紀錄才照它算剩下的秒數，否則（第一次用、寫不進去、讀不到、上次沒跑完、重開過機）等滿停頓秒數；用的是不受系統時間調整影響的單調時鐘。紀錄寫不進去時移除舊紀錄，連移除都不行就停下（結束碼 1）。視窗裡的下載一次一個檔、檔與檔之間停 `DROPBOX_FIX_PAUSE` 秒（預設 180）。直接跑的 `download` 不記這個紀錄。
- 第一次用時 macOS 會問是否允許控制 Terminal（系統設定的「隱私權與安全性 > 自動化」）。`osascript` 失敗時，先把這次執行標成取消：成功就結束碼 6、不印 `run_id=`（清理不完時執行目錄留著，但不會再開始）；runner 已經佔住就照常印 `run_id=`；狀態不明時印 `run_id=`、結束碼 6。`run_id=` 印不出來時，改印在 stderr、結束碼 1：那次執行可能會開始。`DROPBOX_FIX_OSA_WAIT` 秒（預設 60）內沒回應，結束碼 6，印 `run_id=`（Terminal 之後仍可能開始；stderr 說 `osascript` 停掉了沒有）。launch 從頭到尾擋住 INT、TERM、HUP，在固定的檢查點處理：叫 Terminal 之前收到就刪掉執行目錄，之後收到就盡量取消，取消不了印 `run_id=`，結束碼 128 加訊號編號。
- 沒有核對過的 `dropbox-run` 時，`download-via-terminal`、`terminal-result`、`terminal-cancel` 結束碼 10。`download-via-terminal` 的 stderr 說要跑 `install-tool` 或改走 Finder，`dropbox-use` 照著做；`terminal-result`、`terminal-cancel` 已經有 run id，那次執行可能還會開始或正在讀檔，所以 stderr 說的是不要在 Finder 下載同一批檔，接著是「跑 `install-tool` 再問一次」或「回報這段訊息」。工具的來源只有兩個：環境變數 `DROPBOX_FIX_TOOL`（開發與測試用；跟 `$HOME` 一樣來自同一個使用者，視為可信），或這個 plugin 版本的 `plugin/data/dropbox-run.pin`（`version=` 與 `sha256=` 兩行，由發版步驟寫入，發版前不存在）加上 `~/.local/share/mac-dropbox/bin/dropbox-run-<版本>`、SHA-256 對得上的那一個。`install-tool` 從 GitHub Release 下載指定版本、核對 SHA-256 才安裝。已安裝的檔的信任等同 plugin 本身的腳本：兩者都放在使用者自己的資料夾裡，所在的各層資料夾都不逐層檢查（維護者 2026-12-06 的決定）。另外，已安裝的檔不在原地執行：每次先讀一次、複製到用 `mktemp -d` 在安裝檔旁邊新建的私有資料夾（`~/.local/share/mac-dropbox/tool.XXXXXX`，700；不放在 `$TMPDIR`，別的帳號寫得進 `$TMPDIR` 時就影響不到核對之後啟動的是哪個檔），去掉那個資料夾繼承來的所有 ACL、確認它是你的而且是空的，對複本算 SHA-256（`/usr/bin/shasum`），對上 pin 才執行複本；複本在工具結束時由工具自己刪掉（工具從第一行就擋住訊號；被強制結束，或 exec 之後、執行檔還沒載入完就收到訊號時，那個資料夾會留著，超過一天後由下一次通過核對的執行清掉；工具對不上或沒裝的結束碼 10、與準備複本失敗的結束碼 1，那次呼叫不刪自己複本以外的東西（工具通過核對之後才回的結束碼 1 不在此限）；安裝資料夾是捷徑時也清得到；用 `DROPBOX_FIX_TOOL` 時不建也不清任何複本）；能跑的只有對上 pin 的位元組。安裝資料夾本身別的帳號寫得進去時（例如權限是 777）不在防護範圍，與 plugin 的資料夾相同。工具裝好了、但複本準備不了時（建不了那個資料夾、資料夾做不成只屬於你、安裝檔讀不進複本、複本的大小讀不到、SHA-256 算不出來、複本設不成可執行，只有這六種），結束碼是 1 不是 10，stderr 會說明這不是 `install-tool` 也不是 Finder 的情況，`dropbox-use` 會停下來把訊息給你看。包裝直接變成工具（`exec`）：送給包裝的 INT、TERM、HUP 就是送給工具，結束碼就是工具的；還沒變成工具之前收到訊號，工具不會啟動、複本會被清掉。`terminal-result` 等待中收到訊號就結束（128 加訊號編號），執行目錄不動。`terminal-result` 與 `terminal-cancel` 等執行目錄的鎖最多 10 秒，每 50 毫秒試一次、中間看訊號：逾時回 1 並說稍後再問一次（stderr 以 `; ask again` 結尾），被中斷回 128 加訊號編號（鎖剛好在訊號之後放開也一樣）；`terminal-result` 的秒數只算等結果的時間，等鎖的時間另外算，每次取鎖最多 10 秒（不帶秒數的呼叫最多取三次鎖，帶秒數時每次查看各取一次）；要印結果時先等標準輸出寫得進去、同時看訊號，輸出接到塞滿而沒人讀的管線時收到訊號也會結束、不印任何東西；結果印出來之後才被中斷時結束碼仍是 0，執行目錄留著可以再讀；`terminal-cancel` 在開始之前或等鎖時被中斷就什麼都不改，鎖放開之後也不會補做。`install-tool` 以 `rename(2)` 換上新檔（不用 `mv`，目的地在檢查之後變成資料夾時會失敗，不會把檔案搬進去），`curl` 最多跑 300 秒、可以被中斷，任何方式結束都不留下載到一半的暫存檔。複製時最多讀 64 MiB 加 1 位元組、20 秒內讀不完就停（路徑被換成 FIFO 不會卡住、換成很大的檔不會寫滿磁碟），超過就不用。沒檢查的部分（安裝資料夾本身、複製前那一次讀取）信任等同 plugin。`DROPBOX_FIX_TOOL` 必須是絕對路徑，設成空值也算沒有工具。預建的二進位會以 Developer ID 簽章並公證，這一步在發版時做。
- `terminal-result <run id> [秒數]` 讀結果，最多等那麼多秒；找這個 run 時不建立也不修改任何資料夾，也不在執行目錄以外寫任何暫存檔。還沒跑完時印 `started=`、`finished=no`，可能另有 `cancelled=yes` 或 `interrupted=yes`（runner 已經不在了，它啟動的讀取狀態不明；鎖會在那些讀取結束時由系統釋放）。跑完時印 `started=yes`、`finished=yes`、`exit_code=`，`output` 有 `stopped=` 這一行時另印 `stopped=`（第一行為準；不是已知原因、包括空值，都印 `unknown`），接著是 `--- download output ---` 與輸出、`--- download messages ---` 與進度訊息，都讀完、寫出之後（「跑完了沒」的查看與三個檔的讀取都在執行目錄的鎖裡做：另一個 `terminal-result` 或 `terminal-cancel` 正在移除同一個 run 時，這一個會等它做完，然後結束碼 1、不印任何結果，不會印出缺一塊的結果或「還沒跑完」；結果一段一段寫出；`exit_code` 的數字照原樣印，長度不限），才刪掉它自己寫的檔再刪目錄。run id 不是 8 個英數字是用法錯誤（64）；`runs` 或執行目錄不符合契約、沒有標記檔、等待途中被刪掉、結果或訊息不是一般檔、讀不到或查不到（查不到不當成不存在）時，不刪任何東西，結束碼 1。刪除之前先把執行目錄全部看過：有不是這次執行的東西、有該是一般檔卻是捷徑的、有帶著不可刪旗標的，就什麼都不刪，結果照印、結束碼 0，同一個 run id 可以再讀一次。真的開始刪之後，結果的三個檔排在最後：前面的東西刪不掉時結果還在、可以再讀；刪結果檔途中失敗時會說是哪個檔，不保證能再讀。`terminal-cancel` 的刪除也是同一套，先刪標記檔再刪 `claim`，取消過的執行不會變成有標記檔而沒有 `claim` 的狀態。視窗裡的程式寫不出程序編號時，在執行目錄的鎖內公布結束碼 8；連結果也寫不出就把 `claim` 拿掉（只收回這次自己建的檔，原本就在的不動），那次執行回到還沒被佔住的狀態，可以照常取消。只剩 runner 的 `claim`、沒有程序編號也沒有結果的執行（讀完結果之後標記檔刪不掉留下的）不算進行中：`terminal-result` 回 1、說沒有東西在跑它，`terminal-cancel` 把殘留清掉並回 1。
- `terminal-cancel <run id>` 取消還沒開始的那次執行：沒有 `claim` 時才建立指向 `cancel` 的 `claim`，讀回確認之後依序刪掉執行目錄的檔與 `scan`、`work`，再刪 `claim`，再刪標記檔，最後刪目錄，印 `cancelled=yes`；有東西刪不掉時保留 `claim` 與標記檔，這次執行仍然是取消的、也還查得到。runner 已經佔住時印 `cancelled=no`、`started=yes`，目錄留著；`claim` 不是符號連結時不動它，結束碼 1。

其餘子命令不改動任何設定。`probe` 會啟動 `fileproviderctl dump`，讀到需要的欄位就把它結束掉：domain 正常時這份 dump 有上百萬行。

## 知識庫

`plugin/data/problems.json` 的一筆條目：

| 欄位 | 內容 |
|---|---|
| `id`、`title`、`symptoms` | 名稱與使用者看得到的現象 |
| `match.all` | 一組條件，全部成立才算符合。條件只能用 `signals` 列出的訊號，運算只有 `equals`、`not_equals`、`gte`、`lte` |
| `cause` | 原因 |
| `confirm` | 進一步確認用的指令，不改動設定 |
| `fixes` | 解法，由上往下試。每個解法有 `class`：`direct`（直接做）、`ask`（先問）、`user`（只能由你自己做） |
| `not_fixes` | 試過無效的做法與當時看到的結果 |
| `evidence` | `verified`（實際做過並確認解決）、`reported`（來自事故紀錄，沒有重新跑過）、`unverified` |

檔案最上面的 `never` 列出任何情況都不做的事，一共四項。第一項是不直接碰 Dropbox 自己的資料庫 `nucleus.sqlite3`。

`problems` 的順序就是比對的優先順序。`probe` 沒有回報的訊號，以及值是 `unknown` 的訊號，條件一律不成立（指名要 `unknown` 的 `equals` 除外）：讀不到不會被當成符合。

### 加你自己遇過的問題

寫在 `~/.config/mac-dropbox/problems.local.json`，格式相同，只需要 `schema_version` 與 `problems`。腳本兩份一起讀；你的檔案格式有錯時會被略過並印出原因，不會蓋掉內建的條目。`id` 不能跟內建的重複。

`match`、`list`、`show` 都會標出每一筆的來源（`shipped` 或 `local`）。skill 對兩者的處理不同：內建條目的確認指令可以直接執行；你自己的條目沒有經過審查，裡面的每一道指令都會先問你。

```bash
plugin/scripts/dropbox-fix.sh validate
```

不要改 plugin 安裝目錄裡的 `problems.json`，下次更新就會被換掉。覺得某一筆別人也用得到，歡迎開 issue 或 PR；請先拿掉家目錄路徑、帳號、資料夾名稱與 UUID。

## 這個 repo 只放方法與工具

這個 repo 是公開的。你的條目與處理紀錄在你家目錄的 `~/.config/mac-dropbox/`：

- `problems.local.json`：你自己加的條目。
- `records/`：每次處理的紀錄，一次一個檔案，內容是處理前後的訊號、符合的條目、做了什麼。
- 想留修改紀錄，就在那個資料夾 `git init`，只留在本機就好。

`fileproviderctl dump` 的輸出含有 domain 的 UUID 與家目錄底下的路徑。回報問題時把 UUID 換成 `00000000-0000-0000-0000-000000000000`，路徑拿掉使用者名稱。這個 repo 的 `.gitignore` 擋掉 `problems.local.json`、`records/`、`results/`，CI 也會檢查追蹤的檔案裡有沒有家目錄路徑與真實的 UUID。

## 要知道的六件事

1. **實際同步檔案的是延伸，不是主程式。** 選單列的圖示在，不代表延伸在跑。`probe` 的 `dropbox_extension` 才是答案。
2. **重開 Dropbox 主程式救不回啟動失敗的 domain。** domain 的狀態在 `fileproviderd` 裡，主程式重開時它已經是錯誤狀態。
3. **`launchctl kickstart -k` 不能用來重啟 `fileproviderd`。** 它受 SIP 保護，會回結束碼 150。一般的結束訊號可以。
4. **`fileproviderd` 很忙不等於卡住。** 不正常關機後它會把整個 Dropbox 資料夾重新交給 Spotlight 索引，上百萬個項目要跑很久；看 `pending_indexable` 有沒有在下降。
5. **檔案大小不能說明檔案在不在本機。** 僅線上的佔位檔在 `ls -l` 裡顯示完整大小；看 `ls -lO` 的 `dataless`，或用 `local-status`。
6. **大檔下載中時，小檔也可能很慢。** 實測一次：一個 200 MB 的檔下載時，四個幾十 byte 的檔各花了 78 到 123 秒。

## 驗證到哪裡

| 行為 | 狀態 |
|---|---|
| `probe` 讀得出 domain 啟動失敗（資料庫被鎖）與正常兩種狀態 | 已實測 |
| `probe` 在 dump 有上百萬行時幾秒內讀完並結束 dump（量到 1 到 3 秒） | 已實測 |
| 對 `fileproviderd` 送結束訊號後 12 秒內出現新的，延伸隨後啟動，同步恢復 | 已實測一次，當時是手動送訊號 |
| `restart-fileproviderd` 子命令本身 | 已實測一次（2026-11-18、Dropbox 281.3.5375）：1 秒後出現新的 `fileproviderd`，約 30 秒後 domain 是 alive；同步是否恢復沒有回報 |
| 其餘訊號的判讀、知識庫的檢查 | 只在測試裡用替身指令與合成的 dump 驗過（`test_probe.sh` 177 項、`test_kb.sh` 49 項） |
| 有程序的參數帶不合法的 UTF-8 時，`probe` 仍找得到程序；`pgrep` 查詢失敗時印 `unknown` | 前一項用真的 `pgrep` 與真的起來的程序驗過（macOS 27.4，2026-12-20，在測試裡）；後一項，以及 `restart-fileproviderd` 一開始就查不到時不送訊號，在擋掉系統程序查詢服務（`sysmond`）的沙盒裡讓真的 `pgrep` 失敗，實跑過一次（2026-12-20，同一版 macOS）；`download` 遇到查詢失敗，在測試裡用替身驗過，#68 第 2 輪 verify 另外讓真的 `pgrep` 失敗跑過一次（其他指令是替身）；送了訊號之後才查不到，只用替身驗過 |
| 結束殘留的 sqlite3、解除帳號連結重新登入 | 來自更早的事故紀錄，沒有用這個工具重新做過 |
| `open -a Dropbox` | 未驗證 |
| 連結兩個 Dropbox 帳號的 Mac | 不支援：`probe` 只回報有幾個 domain |
| `local-status` 分得出本機與僅線上的檔 | 已實測（macOS 27.3、Dropbox 280.3.5020，2026-11-14）：設為僅供線上存取的 5 個檔量到 `online_only=5`；當時還沒有 `materialize_policy`，那一次的 policy 沒量 |
| `download` 在真的 Dropbox 資料夾上下載 | 已實測一次：5 個檔、200 MB，712 秒，結束碼 0，沒有留下讀取程序；大檔第一輪 300 秒被停、第二輪 1 秒讀完；當時還沒有 `materialize_policy`，policy 沒量 |
| `cp -p` 帶著原檔的 Dropbox 屬性複製 | 已實測一次：90 秒內 Dropbox 換上副本自己的屬性，沒有衝突的複本；副本有沒有出現在 dropbox.com 沒在網頁上核對 |
| `local-status`、`download`、`download-via-terminal`、`terminal-result`、`terminal-cancel`、`install-tool` 的輸出、結束碼、空間檢查、逾時、重試、停頓與停止規則（含 `fileproviderd` 重啟就停、讀取還活著時鎖不放）；`dropbox-run` 的 ACL、權限與計時紀錄；`dropbox-use` 的表 | 只在測試裡用替身指令驗過（`tests/test_local.sh` 1217 項、`tests/test_skill_use.sh` 413 項、`swift test` 36 項，2026-12-20）；測試不開真的 Terminal |
| #36 verify 第 2 到 8 輪的修正（核對複本的位置與它的資料夾（去掉 ACL、由工具自己刪）、複本準備不了是結束碼 1、包裝直接變成工具（exec）、`terminal-result` 與 `terminal-cancel` 處理訊號、掃描被中斷或輸出過多時連子程序一起停、先看過才刪執行目錄而且結果檔最後刪、結果在執行目錄的鎖裡讀、`exit_code` 長度不限、工具自己設 umask、`osascript` 與 `shasum` 用完整路徑、`install-tool` 用 rename 並且可以被中斷、停頓中被中斷（INT、TERM，或關視窗的 HUP）是結束碼 1、`last-read` 是 FIFO 時移除、等執行目錄的鎖最多 10 秒而且可以被中斷、被中斷的 `terminal-cancel` 什麼都不改、只剩 runner 的 `claim`（沒有程序編號也沒有結果）的 run 不算進行中、留下來的複本資料夾一天後清掉、launcher 被中斷時照實說執行目錄有沒有移除、鎖剛好在訊號之後放開也算被中斷、視窗裡的程式寫不出程序編號時公布結束碼 8 或把 `claim` 拿掉、舊的複本資料夾只在工具通過核對之後清、路徑檢查的每一種訊息與下載的進度都只有一行（開了 `xpg_echo` 也一樣）、`terminal-result` 印結果時訊號立刻生效而執行目錄留著、runner 只收回自己建的檔、開不了輸出檔時把執行還原成可以取消、家目錄路徑含反斜線、驚嘆號或控制字元時不交給 Terminal、超過時間上限才拿到的鎖不算拿到） | 只在測試裡用替身驗過，沒有在真的 Terminal 與 Dropbox 上跑過。只有 `swift test` 的：取不到執行目錄的鎖就什麼都不做、查不到不當成不存在（含 `claim`）、腳本送不進 `osascript` 算失敗、拿到鎖時訊號已經在等、或已經超過時間上限，就不做鎖底下的事。用 bash 的 DEBUG trap 在腳本的那一行前面插入動作驗的，不是真的時序：包裝在啟動工具前收到訊號、安裝目的地在檢查之後才變成資料夾、安裝檔在檢查之後才變成 FIFO、背景的讀取（安裝檔的、直接 `download` 的）與 `curl` 的 pid 記下來之前收到訊號。「PATH 上的 `osascript` 不會被執行」與「複本的大小或 SHA-256 取不到是結束碼 1」是在禁止執行 `/usr/bin/osascript`、`/usr/bin/stat`、`/usr/bin/shasum` 的 sandbox 底下驗的。沒涵蓋：工具被強制結束（KILL），或 exec 之後、執行檔載入完成之前收到訊號時，`tool.XXXXXX` 留在安裝資料夾（超過一天後由下一次通過核對的執行清掉，這個清理有測；工具「第一行就擋住訊號」做不出確定的時序來測）；`terminal-result` 回報「還沒跑完」之前 run 才被另一個讀取移除、或 runner 才結束的時序（程式先確認 runner 不在，再到鎖內看一次結果）；「掃描的 leader 已結束」的測試證明的是訊號在等、leader 已結束還沒被收割時不留下子程序，它分不出是 launcher 的哪一個分支做的；包裝（bash）啟動時 INT 就被忽略的話，`install-tool` 與啟動工具之前的 INT 接不到，這是 bash 的限制；已經跑完的 run 的 `claim` 讀不到時回 1；launch 各個檢查點的訊號處理只測了「一開始就有訊號在等、鎖又被別人持有」一種；取不到執行目錄的鎖時 launch 印的訊息；視窗裡的程式剛公布結果就結束、`terminal-result` 剛好在兩次查看之間的情況；刪結果檔途中失敗。已知限制：下載途中磁碟滿了、視窗裡的程式寫不出 `exit_code` 時，執行目錄讀不到結果也取消不了，要手動刪；讀 stderr 的那一端在下載途中關了時，`download` 是 141；執行被丟下之後，它的程序編號剛好被另一個帳號的程序重用時，`terminal-result` 仍說還沒跑完，不說中斷 |
| 連線狀態下，讀到上限時停掉真的讀取 | 已實測兩次：之後沒有殘留的讀取程序 |
| 讀取期間，僅線上檔在本機佔的區塊數（`st_blocks`）會逐步增加，所以 `download` 能看出讀取有沒有進度；`st_blocks` × 512 等於已下載的量 | 未驗證（#57）。2026-12-18（macOS 27.4、Dropbox 284.3.5251）只在沒有讀取時量過一個 391 MB 的僅線上檔：早上第二次執行被中斷之後約 88 MiB，14:09 約 216 MiB，之後 20 秒沒有變；那個檔同時帶 `compressed` flag。有進度就延長、`DROPBOX_FIX_READ_MAX` 與以時鐘計的上限只在替身測試裡驗過 |
| `local-status` 的 `online_only_allocated_bytes`（區塊數 × 512）與 `stat` 一致 | 已實測一次（macOS 27.4、Dropbox 284.3.5251，2026-12-18）：一個仍帶 dataless、已有配置區塊的 391 MB 僅線上檔印出 `online_only_allocated_bytes=226492416`，同一時間 `stat -f %b` 是 442,368（× 512 相同）。這只說明欄位算得對，不說明讀取期間區塊數會增加 |
| 沒有設為離線存取的資料夾，下載後會被系統回收成僅線上 | 觀察到一次（macOS 27.3、Dropbox 281.3.5375）：2026-11-14 全部下載的資料夾，2026-11-18 量到 148 個檔裡 143 個回到僅線上 |
| 離線時 `download` 停得下來；「設為離線存取」之後檔案還會不會被回收 | 未驗證（追蹤在 #3） |
| 讀取被拒絕時 `download` 連續三個快速失敗就停（`stopped=fast_failures`，實際約三秒內；原因沒有判定） | 只在測試裡驗過；`on` 的程序上沒有實測（#6） |
| 從 Claude Code 的 Bash 工具讀僅線上的檔立刻回 `Resource deadlock avoided`，`download` 每個檔約 1 秒失敗 | 已實測（macOS 27.3、Dropbox 281.3.5423，2026-12-01）：直接讀取在兩個 session 各一次，`download` 每檔約 1 秒失敗只在第一個 session 量過。更早一次（2026-11-18、Dropbox 281.3.5375）看到的是讀取逾時與讀取錯誤，沒有看到這個錯誤，也沒量 policy |
| Claude Code 的 Bash 工具與 launchd 起的一般程序，`materialize_policy` 都是 `off`；`download` 以結束碼 5 結束、一個檔都沒讀 | 已實測（macOS 27.3、Dropbox 281.3.5423，2026-12-01）：policy 在 Claude Code 的 shell 兩個 session、launchd 起的程序一次；一個第三方終端機 App 裡的 shell 也是 `off`；Terminal.app 新開的視窗是 `on`（2026-12-02 量一次）；結束碼 5 一次。`on` 的程序讀取能不能下載完未驗證 |
| 在 Terminal.app 的視窗裡下載 | 實測兩次（macOS 27.3、Dropbox 282.3.8974，2026-12-05），都不是用 0.9.0 的子命令：`osascript` 叫 Terminal 開的視窗是 `on`，Claude Code 開的 tmux 裡是 `off`。第一次在一個視窗連續讀檔：兩個約 7 MB 的檔讀到 300 秒被停、停在約 4 MB，一個約 0.5 MB 的檔讀了 127 秒失敗、之後變成本機的，沒有一個讀取在上限內讀完；18:40 `fileproviderd` 自己結束（#34）。第二次 18:59 到 19:24，一個視窗只讀一個檔、檔與檔之間停 180 秒：剩下的五個檔全部下載完，`fileproviderd` 的 pid 沒變。停頓是不是讀得完的原因，只有這一次，未驗證 |
| `download-via-terminal`、`terminal-result`、`terminal-cancel` 在真的 Terminal 與 Dropbox 上 | bash 版實跑一次（macOS 27.3、Dropbox 282.3.8974，2026-12-06，停頓設 10 秒）：一個約 150 KB 的僅線上檔讀了 154 秒，`exit_code=0`，`fileproviderd` 的 pid 沒變。`dropbox-run` 版實跑一次（macOS 27.3、Dropbox 284.3.5233，2026-12-16，本機編譯、未簽章、以 `DROPBOX_FIX_TOOL` 指定）：一個約 190 KB 的僅線上檔，先停 180 秒再讀 117 秒，`exit_code=0`，之後 `online_only=0`、內容讀得到，`fileproviderd` 的 pid 沒變，執行目錄清掉了。已發佈的 0.10.0（同一天、同樣的版本，經 `install-tool` 從 GitHub Release 安裝）再跑一次：一個約 47 KB 的僅線上檔讀了 200 秒，離上一次讀取已超過 180 秒所以沒有停頓，`exit_code=0`，內容完整，`fileproviderd` 的 pid 沒變。開了視窗後立刻 `terminal-cancel`：`cancelled=yes`，檔案沒有下載，執行目錄清掉了。讀取途中取消或中斷在真的 Terminal 上未驗證 |
| Dropbox 的 domain 啟動失敗時先停下（`dropbox-use` 往下之前先跑 `probe`） | `probe` 量到 `domain_state=startup_failed`、`domain_startup_error=sqlite_locked` 實測一次（macOS 27.4、Dropbox 284.3.5251，2026-12-17，系統更新並重開機之後）；同一時間另一個 session 回報經 Terminal 讀兩個檔都在約 1 秒內失敗（不是這裡量的）；之後用 `dropbox-fix` 重啟 `fileproviderd`，`domain_state` 回到 `alive`（重啟後有沒有下載成功，沒有量）。照那張表停下並轉到 `dropbox-fix` 的流程沒有實際跑過，只有測試檢查 skill 的文字。`startup_failed` 時在 Finder 選「設為離線存取」能不能下載、錯誤不是 `sqlite_locked` 的 `startup_failed`、其他值（`no_process`、`absent`、`unknown`）之下下載會不會失敗，未驗證 |
| `materialize_policy=off` 時，在 Finder「設為離線存取」能把檔案下載下來 | 未驗證 |
| 程序自己把 policy 改成 `on` 再讀；從 launchd 另起一個程序讀；交給 `open` 由 App 開檔 | 都試過一次（2026-12-01），這一版都不用。第一種：讀取卡住約 4 分鐘沒下載完，當天 Dropbox 本身也慢，原因沒查出。第二種：回 `Operation not permitted`。第三種（交給 LaunchServices 由 App 開檔）：第一個僅線上檔約 2 分鐘內可讀，第二個在 10 分鐘以上之後那次量測時已下載、中間沒量，是不是 App 開檔觸發的沒有確定；會在使用者的桌面開 App |
| hook 腳本對合成輸入的判斷：詞表、動詞與路徑、每個 session 一次、失敗時放行、只看解碼後的欄位 | 只在測試裡驗過（`tests/test_hooks.sh` 199 項） |
| 0.8.2 的提醒在真的 Claude Code 裡：工作目錄的說明、Bash 與 Read 的提醒送到模型，指令與 Read 照常執行 | 已實測（Claude Code 2.1.337、macOS 27.3、`claude -p --plugin-dir`、模型 claude-haiku-5-5，2026-12-07）：三次各一種情境，提醒都出現在對話紀錄裡，工具結果是指令的輸出，沒有任何拒絕。讀取失敗的那一次提醒有沒有送到、從 marketplace 安裝後的行為，未驗證。0.10.0 把提醒裡 `off`／`default` 那一句改成經 Terminal.app 下載，改過的文字沒有在真的 Claude Code 重跑 |
| 模型收到 0.8.2 的提醒之後載入 `dropbox-use` | 上面三次讀一個小檔的任務都**沒有**載入。另外兩次要它把整個假資料夾備份出去（工作目錄在裡面、外面各一次），第一個動作都是載入 `dropbox-use`；那時只出現過隨訊息的說明，工具呼叫的提醒還沒觸發。只靠工具呼叫的提醒會不會讓模型載入、其他模型，未驗證。0.8.1 以前的擋下在 Sonnet 上 3 次中 3 次先載入；改成提醒之後會不會變少，沒有同條件比較過 |
| 0.3.0 到 0.8.1 的行為：`UserPromptSubmit` 的說明送到模型；`PreToolUse` 在指令執行前擋下（0.8.2 起不再擋） | 當時已實測（Claude Code 2.1.327、macOS 27.3，`claude -p --plugin-dir plugin`，2026-11-18 與 11-19）：說明送到 2 次；擋下 5 次，每次重送都照常執行 |
| 模型收到 hook 的說明之後載入對應的 skill | 已實測，次數很少（同上的版本，模型是 Sonnet）：訊息情境 2 次中 2 次載入 `dropbox-fix`，但訊息本身就提到 Dropbox 不同步，分不出是不是說明的作用；用現在的說明文字，3 次中 3 次先載入 `dropbox-use` 再跑 `local-status`（備份整個資料夾 1 次、複製單一路徑 2 次）。hook 不保證模型一定載入 |
| 從 marketplace 安裝後的 hook、subagent 裡的 hook、工作目錄在 Dropbox 資料夾裡的實際 session | 未驗證 |
| 其他 macOS 與 Dropbox 版本 | 未驗證。`fileproviderctl dump` 的格式沒有公開文件 |

## 需求

- macOS（實測 27.3），內建的 `fileproviderctl`、`pgrep`、`osascript`；`local-status` 與 `download` 另外用到內建的 `find`、`stat`、`df`、`dd`；`download-via-terminal` 用到內建的 Terminal.app，並要允許執行它的程式控制 Terminal（自動化權限），以及 `dropbox-run`（發版時預建、簽章並公證；沒有時改走 Finder）
- 除了 `dropbox-run` 不需要另外安裝任何東西；從原始碼建 `dropbox-run` 要 Xcode 或 Command Line Tools（`swift build`）；讀 JSON 與量 `materialize_policy` 用的是 macOS 內建的 JavaScript（`osascript -l JavaScript`）
- 不需要管理者權限

## 相關

- [`mac-helpdesk`](https://github.com/MacHelpdesk/mac-helpdesk)：這個系列的索引與共用規則
