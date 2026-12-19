---
name: dropbox-use
description: 在 Mac 的 Dropbox 資料夾裡讀取、複製、備份、搬移一批檔案之前，先確認檔案是不是已經在這台 Mac 上；有僅線上的檔案時，先問使用者再下載，並說清楚哪些做法實測過、哪些沒有。使用者說「這些是不是僅線上」「先下載再整理」「整理 Dropbox 裡的資料夾」「複製一份備份」「搬 Dropbox 裡的檔案」時使用；Claude 自己要大量讀取、複製或搬移 ~/Library/CloudStorage 底下 Dropbox 資料夾的檔案時也用；讀 Dropbox 資料夾裡的檔案遇到「Resource deadlock avoided」時也用。只處理 Mac 上以 File Provider 運作的 Dropbox；Dropbox 不同步用 dropbox-fix，Dropbox 的網頁與 API、其他雲端服務都不在範圍。
allowed-tools:
  - Read
---

# dropbox-use：在 Dropbox 資料夾裡動檔案之前，先確認它在不在這台 Mac 上

Dropbox 以 File Provider 運作時，資料夾裡的檔案可能只是佔位檔（僅線上）：`ls -l` 顯示完整大小，內容卻還在雲端。發出讀取的程序的 `materialize_policy` 是 `off` 時，讀取會立刻失敗（`Resource deadlock avoided`，已實測）；`default` 跟隨系統預設 `off`；是 `on` 時，`man getiopolicy_np` 只寫 ON 會讓這個程序能 materialize dataless 檔；2026-12-05 在 `on` 的 Terminal.app 視窗裡用手寫的流程試過兩次，第二次把剩下的五個檔都下載完（見〈驗證到哪裡〉）。Claude 的 shell 量到的是 `off`，Terminal.app 新開的視窗量到過 `on`，所以 `off`／`default` 時改在 Terminal.app 的視窗裡跑下載（見 Step 2）。拿一批佔位檔去複製或搬移，等於邊下載邊做，中途斷線就做了一半。所以這個 skill 先量，需要時先問再下載，最後才做使用者原本要做的事。

**實測範圍**：見最後的〈驗證到哪裡〉。跟使用者說明時，把每一項的驗證狀態一起說出來。

## Step 0：建立任務清單

用 TaskCreate 建立下面四個 task（subject 直接複製），一次建完。做完一個就標 completed。

| # | subject | 類型 |
|---|---|---|
| 1 | 量測檔案在不在這台 Mac 上 | 機械 |
| 2 | ⚠️ 向使用者說明量到什麼；要下載就先問 | **判斷** |
| 3 | 下載並再量一次 | 機械 |
| 4 | 做使用者原本要做的事，說明複製方法的驗證狀態 | **判斷** |

沒有僅線上的檔案時，第 3 個 task 標 completed 並註明「不需要下載」。`materialize_policy` 是 `off` 或 `default` 時不跑 `download`，改用 `download-via-terminal`。第 3 個 task 只在一次成功的 `local-status`（沒有 `scan_errors=`）量到 `online_only=0` 時標 completed，註明哪一種：真的有 Terminal 執行跑完的，註明「經 Terminal.app 下載」；`download-via-terminal` 印 `online_only=0`、沒開 Terminal 的，註明「不需要下載」；落到〈交給使用者在 Finder 下載〉、使用者下載完的，註明「由使用者下載」。回 Step 2 重新徵求同意時，已經跑過的 Terminal 執行次數照算，不重新從第一次算起。

## 腳本的位置

- 腳本：`${CLAUDE_PLUGIN_ROOT}/scripts/dropbox-fix.sh`，與 `dropbox-fix` skill 共用。這個路徑讀不到時，改用載入本 skill 時顯示的 base directory 往上兩層的 `scripts/dropbox-fix.sh`。下文寫成 `dropbox-fix.sh <子命令>`。
- `local-status`、`download`、`download-via-terminal` 都只接受 `~/Library/CloudStorage` 底下 Dropbox 資料夾裡的路徑，其他路徑結束碼是 1。`terminal-result` 與 `terminal-cancel` 只接受 `download-via-terminal` 印出的 run id（8 個英數字），執行目錄在 `~/.local/state/mac-dropbox/runs/<run id>`，只有使用者自己能讀寫。

## 行為界線

下面四張表是封閉列舉，不得依性質相似類推。

### 直接做，做完回報：只有這四件

| # | 動作 |
|---|---|
| 1 | `dropbox-fix.sh local-status PATH`：只讀，不讀任何檔案的內容 |
| 2 | `dropbox-fix.sh terminal-result RUN_ID [SECONDS]`：讀在 Terminal.app 跑的那次下載的結果；跑完了就印出結果並刪掉執行目錄 |
| 3 | `dropbox-fix.sh terminal-cancel RUN_ID`：取消還沒開始的那次下載（Terminal 之後才開始也不會讀任何檔）；已經開始的不會被停掉 |
| 4 | `dropbox-fix.sh probe`：只讀，量 Dropbox 的 File Provider domain 有沒有在服務（`domain_state`）；用法見 Step 2〈先看 Dropbox 的 domain〉 |

### 先問，使用者在這次對話同意才做：只有這三件

| # | 動作 | 問之前要說的 |
|---|---|---|
| 1 | `dropbox-fix.sh download PATH`（`materialize_policy` 是 `on` 或 `unknown` 時） | `local-status` 量到的 `online_only`（幾個僅線上檔案）、`online_only_bytes`（總共多大）、`free_bytes`（剩餘空間）；以及下載完之後，系統之後仍可能把檔案回收成僅線上（要避免，見下一張表） |
| 2 | `dropbox-fix.sh download-via-terminal PATH`（`materialize_policy` 是 `off` 或 `default` 時） | 同上一列：`online_only`、`online_only_bytes`、`free_bytes`，以及下載完仍可能被系統回收成僅線上；另外說明：使用者的桌面會開一個 Terminal 視窗跑下載，視窗裡只顯示啟動那次執行的指令，檔名寫在家目錄底下只有使用者能讀的輸出檔裡、不顯示在視窗上；一次只下載一個檔，檔與檔之間停 180 秒，第一個檔前也可能先等 180 秒，所以 N 個檔至少要 (N−1) × 3 分鐘、最多再加 3 分鐘；Dropbox 的 `fileproviderd` 中途重啟就整批停下；跑完視窗依 Terminal 的設定關閉或留著；第一次用時 macOS 可能先問是否允許控制 Terminal |
| 3 | `dropbox-fix.sh install-tool`（`download-via-terminal`、`terminal-result` 或 `terminal-cancel` 結束碼 10，stderr 說要跑 `install-tool` 時） | 會從 MacHelpdesk/mac-dropbox 的 GitHub Release 下載這個 plugin 版本指定的 `dropbox-run`（Terminal 那條路用的小工具），核對 SHA-256 之後放到 `~/.local/share/mac-dropbox/bin`；對不上就不裝。下載最多等 300 秒，逾時算下載失敗；家目錄的路徑含換行時不安裝（stderr 會說）。這兩種與其他失敗一樣，都是 `install-tool` 沒有回 0。`download-via-terminal` 回 10 而不裝的話，改走〈交給使用者在 Finder 下載〉第 5 種；`terminal-result`、`terminal-cancel` 回 10 的情況不走 Finder，見 Step 3 那兩張表 |

### 只說明步驟，由使用者自己做：只有這兩件

| # | 動作 | 怎麼做 |
|---|---|---|
| 1 | 把資料夾或檔案設為離線存取：避免下載完又被系統回收成僅線上；落到〈交給使用者在 Finder 下載〉的情況時，也靠它下載 | 在 Finder 對資料夾或檔案按右鍵，選 Dropbox 選單的「設為離線存取」（繁體中文介面的文字；同一個選單裡的「設為僅供線上存取」是反方向，會移除本機的下載） |
| 2 | 用 App 打開檔案，可能讓檔案下載（未驗證：只在 `off` 時試過一次，下載是不是 App 觸發的沒有確定） | 在使用者自己的終端機跑 `open 檔案路徑`，或在 Finder 直接打開。會在桌面開 App，私密文件用完要關。Claude 不替使用者跑 `open`。實測一次（2026-12-01）：第一個檔約 2 分鐘內可讀，第二個是不是 App 觸發的沒有確定 |

### 不做：只有這四件

| # | 不做的事 |
|---|---|
| 1 | 把檔案設回僅線上（替使用者騰出空間也不做） |
| 2 | 改 Dropbox 的任何設定 |
| 3 | 碰 Dropbox 的 `nucleus.sqlite3`：不複製、不換檔、不對它跑 `sqlite3` |
| 4 | 處理 `~/Library/CloudStorage` 底下 Dropbox 資料夾以外的路徑 |

## Step 1：量測

```bash
dropbox-fix.sh local-status PATH
```

把輸出原樣給使用者看。五個值，加上只在有錯時出現的 `scan_errors`：

| 鍵 | 意思 |
|---|---|
| `files` | PATH 底下的一般檔案數 |
| `online_only` | 其中僅線上的檔案數（檔案帶 `dataless` flag；不看大小） |
| `online_only_bytes` | 僅線上檔案的大小加總，也就是要下載的量 |
| `online_only_allocated_bytes` | 僅線上檔案已經在這台 Mac 上佔的空間（區塊數 × 512）：大於 0 表示至少一個仍是僅線上的檔已經在本機佔了空間。它是不是等於已下載的量、看不看得出下載到哪裡，都沒有量過，見〈驗證到哪裡〉 |
| `free_bytes` | PATH 所在磁碟的剩餘空間（讀不到時這一行不會出現） |
| `scan_errors` | 只在讀不到路徑底下的每一個檔時出現（有子資料夾列不出來、列檔或排序失敗、有檔案的 flags 讀不到），值是錯誤數；這時 `files` 與 `online_only` 都不完整 |
| `materialize_policy` | 這個程序讀僅線上的檔時會不會讓 File Provider 下載：`off` 不會，讀取立刻回 `Resource deadlock avoided`（已實測）；`on` 依 `man getiopolicy_np` 讓這個程序能 materialize dataless 檔，在 Terminal.app 視窗裡用手寫流程下載完過一次（見〈驗證到哪裡〉）；`default` 依 `man getiopolicy_np` 等同系統預設的 `off`，量過的程序沒有出現過這個值；`unknown` 是量不到 |

這個值會從上層程序繼承，系統預設是 `off`（`man getiopolicy_np`）。2026-12-01 在 Claude Code 的 Bash 工具、launchd 起的一般程序與一個第三方終端機 App 裡量到的都是 `off`；2026-12-02 在 Terminal.app 新開的視窗裡量到 `on`；2026-12-05 用 `osascript` 叫 Terminal 開的視窗也是 `on`，Claude Code 開的 tmux 裡是 `off`（tmux 繼承啟動它的程序）。由什麼決定，沒有量到。

結束碼 1：路徑不存在，或不在 Dropbox 資料夾裡。把 stderr 的原因告訴使用者，停在這裡。結束碼 64 是用法錯誤（沒有給 PATH）：檢查指令再跑一次。其他結束碼（被訊號中斷是 129、130 或 143）表示這一次沒有量到：告訴使用者，再量一次、量到了才往下走。

## Step 2：說明，要下載就先問

每次用 `local-status` 量（Step 1、Step 3 下載後、使用者在 Finder 下載完之後），都先看有沒有 `scan_errors=`：

- 有 `scan_errors=`：量到的不完整，`online_only=0` 也不代表不需要下載，不要進 Step 4。把 stderr 的原因告訴使用者，請他看是哪個子資料夾的權限，處理好再量一次。
- `online_only=0`（而且沒有 `scan_errors=`）：檔案都在這台 Mac 上，不需要下載，直接進 Step 4。
- `online_only` 大於 0（而且沒有 `scan_errors=`）：下面各點要問下載或交給 Finder 之前，先照本節最後的〈先看 Dropbox 的 domain〉量；那張表說停下就停下。
- `online_only` 大於 0 而且 `materialize_policy=off` 或 `materialize_policy=default`（下文稱「off／default 那一點」）：Claude 這個程序下載不了任何檔案（`default` 跟隨系統預設 `off`），`download` 會拒絕（結束碼 5），不要跑它，也不要試別的讀法；改照〈行為界線〉先問，同意後跑 `download-via-terminal`，用 `terminal-result` 讀結果，再跑一次 `local-status`（見 Step 3）。只有落到〈交給使用者在 Finder 下載〉的五種情況，才請使用者在 Finder 對那些檔案或資料夾選「設為離線存取」，等他說下載完了，再跑一次 `local-status`，`online_only=0` 才進 Step 4。
- `free_bytes` 小於 `online_only_bytes`：空間不夠，`download` 會拒絕（結束碼 4）。告訴使用者兩個數字，請他先清出空間，或縮小 PATH。
- 其餘情況，使用者原本的工作要讀取、複製或搬移這些檔案時，照〈行為界線〉先問。

只讀一兩個檔案時，只有 `materialize_policy` 是 `on`，一般的讀取才可能讓那個檔案下載；是 `off` 或 `default` 時照上面 off／default 那一點處理。

### 先看 Dropbox 的 domain

僅線上的檔要靠 Dropbox 的 File Provider domain 下載。2026-12-17 `probe` 量到 `startup_failed` 的同時，另一個 session 回報經 Terminal 讀兩個檔都在約 1 秒內失敗（讀取失敗是回報，這裡沒有量，見〈驗證到哪裡〉）。換別的讀法、或使用者自己在 Finder 選「設為離線存取」，走的是同一個 domain，預期也下載不了（都未驗證）。所以在下面三個時刻各量一次。這是封閉列舉，只有這三個，不得依性質相似類推；其他時候不必量：

1. 每次要跑 `download` 或 `download-via-terminal` 之前。這一次要先徵求同意的（例如第一次、修好之後再來），在問之前量；沿用已有同意的（例如同一個同意的第二次、`install-tool` 之後重跑），在跑之前量。
2. 每次要把檔案交給使用者在 Finder 下載之前。
3. Claude 自己跑的 `download` 印出 `stopped=fast_failures` 之後，做下一件事之前。不含 Terminal 視窗裡的那一次：`terminal-result` 的結果照 Step 3 的結果表處理。

```bash
dropbox-fix.sh probe
```

只看輸出的 `domain_state=` 那一行：有印就照它，不看結束碼；沒有印才算量不到。下表是封閉列舉，只有這三列，不得依性質相似類推。只有 `startup_failed` 停下：只有它量到過，而且當時有讀取失敗的回報。量到的那一次 `domain_startup_error` 是 `sqlite_locked`；其他錯誤種類的 `startup_failed` 沒有量過，照樣停下：

| `domain_state` | 接下來 |
|---|---|
| `alive` | domain 在服務。繼續原本要做的那一步：那一次下載、那一次交接，或 Step 3 對 `stopped=fast_failures` 的說明 |
| `startup_failed` | 停下。不問下載、不跑 `download`、不開 Terminal、也不請使用者到 Finder 下載。告訴使用者量到 `domain_state=startup_failed`（有印 `domain_startup_error=` 就一併說）：Dropbox 的 domain 啟動失敗，這時下載預期會失敗；要處理就改用 `dropbox-fix` skill（它有自己的〈行為界線〉，這個 skill 的表不適用）。修好之後回 Step 1 重新量；之前跑過的 Terminal 次數照算（Step 0）：已經跑過兩次的，仍有僅線上的檔就是〈交給使用者在 Finder 下載〉第 4 種，不跑第三次；在交給 Finder 之前停下的，修好後仍有僅線上的檔就照原本那一種情況交接，不重走下載 |
| 其他：`no_process`、`absent`、`unknown`，或沒有印 `domain_state=` | 不停下。把量到的值照實告訴使用者，繼續原本要做的那一步。`no_process` 是延伸現在沒在跑；`absent` 是 `probe` 沒有讀到 Dropbox 的 domain；`unknown` 或沒有印是量不到（`dump_result` 是 `timeout` 或 `failed`、連結了兩個帳號、dump 讀到了但認不出狀態，或 `probe` 沒跑完）。這些值之下下載會不會失敗，未驗證 |

## Step 3：下載並再量一次

`materialize_policy` 是 `on` 或 `unknown` 時用 `download`（下一節）；是 `off` 或 `default` 時用 `download-via-terminal`（再下一節）。

### 在 Claude 的程序裡下載：`download`

```bash
DROPBOX_FIX_PAUSE=180 dropbox-fix.sh download PATH
```

一次只讀一個檔，檔與檔之間停 `DROPBOX_FIX_PAUSE` 秒（不設時不停；連續讀檔時看過 Dropbox 的 `fileproviderd` 自己結束，見 #34，所以一律帶 180）。兩次執行之間的等待只有 Terminal 那條路有，這裡沒有。讀檔前記下 `fileproviderd` 的 pid，每讀完一個、每停完一次都比對；pid 變了就不再讀，印出 `stopped=fileproviderd_restarted`，結束碼 2（開始時沒有 `fileproviderd` 在跑就不比對）。查 pid 失敗時照常往下讀：stderr 有一行去掉開頭的空格之後，以 `fileproviderd could not be looked up (pgrep failed` 開頭（`pass ` 開頭的行是檔名，不算）。看到就告訴使用者：那一行結尾是 `will not be noticed` 時，這次下載整次都沒有檢查 `fileproviderd` 有沒有重啟；結尾是 `was not checked this time` 時，那一次沒有檢查，下一次查得到時仍會和開始時的 pid 比。某個讀取停不下來也不再讀，印出 `stopped=read_not_stopped`。

結束碼 1 的幾列由上往下，先符合的為準；比對的是 stderr 每一行的**開頭**，不是行內任何位置（檔名裡可能剛好有同樣的字）。

| 結束碼 | 意思 | 接下來 |
|---|---|---|
| 0 | 僅線上的檔案都下載了 | 跑 `local-status`：沒有 `scan_errors=` 而且 `online_only=0` 才進 Step 4；量到又有僅線上的檔（下載完又被系統回收了）就回 Step 2，重新說明、重新徵求同意 |
| 2 | 還有檔案是僅線上，輸出逐一列出 `online_only_file=` | 把清單給使用者看，不要對這些檔案做原本的工作；沒有 `stopped=` 行時見下面以「輸出沒有」開頭的那一段；輸出有 `stopped=fast_failures` 時見下面的說明，不要重跑；有 `stopped=fileproviderd_restarted` 或 `stopped=read_not_stopped` 時停下，告訴使用者 Dropbox 的背景程序中途重啟了（#34）或有一個讀取停不下來，請他確認 Dropbox 正常之後再決定要不要繼續 |
| 4 | 剩餘空間不夠，一個檔都沒讀 | 照 Step 2 空間不夠的那一點處理，不再問下載 |
| 5 | `materialize_policy` 是 `off` 或 `default`：這個程序下載不了檔案，一個檔都沒讀 | 改走 Step 2 的 off／default 那一點：照〈行為界線〉第 2 列重新說明 Terminal 視窗等事項並徵求同意，同意後才跑 `download-via-terminal`（下一節） |
| 7 | 讀不到路徑底下的每一個檔（有子資料夾列不出來、列檔或排序失敗，或有檔案的 flags 讀不到），一個檔都沒讀 | 把 stderr 的原因告訴使用者；`local-status` 的 `scan_errors=` 是同一件事。不要對這個路徑做原本的工作，請使用者看是哪個子資料夾的權限 |
| 1，stderr 有 `a read could not be stopped` 或 `fileproviderd changed` | 有一個讀取停不下來（可能還在跑），或 Dropbox 的背景程序中途重啟了，摘要又寫不出去 | 停下，不重跑，也不回 Step 2 再要一次下載。把 stderr 告訴使用者，請他確認 Dropbox 正常之後再決定 |
| 1，stderr 有 `the pause was cut short` | 檔與檔之間的停頓被訊號打斷（INT、TERM 或 HUP），沒有印摘要；打斷之前讀完的檔已經下載 | 不自己重跑。跑 `local-status`，照 Step 2 先看 `scan_errors=`，把結果給使用者看，由他決定要不要繼續 |
| 1，stderr 有 `could not write the result` | 摘要寫不出去（例如輸出接到的地方寫不進去，或讀輸出的那一端已經關了）：結果不明，檔案可能讀過，也可能一個都沒讀 | 跑 `local-status`，照 Step 2 先看 `scan_errors=`，照量到的結果判斷：`online_only=0` 就進 Step 4，否則回 Step 2 |
| 1，其他 | 路徑錯誤，或下載途中檔案清單寫不進去或讀不到（結果不明，沒有印摘要） | 路徑錯誤見 Step 1；清單的錯誤就跑 `local-status` 把結果給使用者看 |
| 129、130 或 143 | 讀取進行中被訊號中斷（HUP、INT、TERM），沒有印摘要；正在讀的那個檔可能下載到一半 | 同停頓被打斷那一列：不自己重跑，跑 `local-status` 把結果給使用者看 |
| 64 | 用法錯誤：沒有給 PATH，或 `DROPBOX_FIX_PAUSE`、`DROPBOX_FIX_READ_MAX` 不是 1 到 5 位數字 | 檢查指令 |
| 其他 | 上面沒有列的結束碼（例如程序被外力結束的 137） | 停下，把結束碼與 stderr 告訴使用者；跑 `local-status` 重新量測，不對這個路徑做原本的工作 |

stderr 每讀一個檔印一行 `pass <輪>, file <第幾個>/<這輪共幾個>: <路徑>`，讀完印 `done in`、`failed after` 或 `stopped after` 加秒數，長時間沒有結果時可以看出卡在哪個檔。`stopped after` 那一行還寫出是哪個上限停的（`with no growth for <秒>s` 或 `at the upper limit`），以及那個檔已經在這台 Mac 上佔了多少（`<位元組> of <大小> bytes allocated on this Mac`）。

讀取期間，`download` 每秒看一次檔案在本機佔的區塊數（只讀 metadata）：還在增加就繼續等，連續 `DROPBOX_FIX_READ_WAIT` 秒（預設 300）沒有增加才停；不論有沒有增加，最久 `DROPBOX_FIX_READ_MAX` 秒（預設 3600）。讀取期間區塊數會不會增加沒有量過（見〈驗證到哪裡〉）；不增加時，讀取和以前一樣在 `DROPBOX_FIX_READ_WAIT` 秒停。

逾時被停掉不一定代表下載失敗。2026-11-14 實測一次：200 MB 的檔第一輪讀到 300 秒被停掉，第二輪 1 秒就讀完，被停掉的讀取沒有讓下載從頭來過；同一輪裡，四個幾十 byte 的小檔各花了 78 到 123 秒，當時那個大檔正在下載。這兩點都只看過一次。

輸出有 `stopped=fast_failures` 時，表示連續三個檔案的讀取都很快就失敗（約三秒內）、檔案仍是僅線上：讀取被拒絕，不是逾時，原因沒有判定；不要再重跑 `download`。先照 Step 2〈先看 Dropbox 的 domain〉跑 `probe`（第 3 個時刻）：是 `startup_failed` 就照那張表停下，不往下。是那張表的另外兩列時，再跑 `local-status` 看 `materialize_policy`，是 `off` 或 `default` 就照 Step 2 改用 `download-via-terminal`；是 `on` 或 `unknown` 時，請使用者看 Dropbox 本身：選單列的 Dropbox 圖示有沒有錯誤、同步是不是暫停了、是不是要重新登入，必要時結束 Dropbox 再打開（只說明步驟，由使用者自己做）。這個情況在 `on` 的程序上還沒有實測（#6）。

輸出有 `stopped=timeouts` 時，表示連續三個檔案讀取逾時就停了。最常見的原因是這台 Mac 沒有網路；網路正常時，也可能是有一個很大的檔正在下載，接下來的幾個檔都等太久。請使用者確認網路後再跑一次。每個檔案的讀取，在區塊數連續 `DROPBOX_FIX_READ_WAIT` 秒（預設 300）沒有增加時停，最久 `DROPBOX_FIX_READ_MAX` 秒（預設 3600）；網路正常但檔案很大時，可以把其中一個設大一點再跑，但要先問使用者：第一次的同意不包含這一次。

輸出沒有 `stopped=` 行、仍有檔案是僅線上時（例如只有一個大檔，它的讀取被停掉之後沒有下一輪），把清單與 `still_online_only_allocated_bytes`（這些檔已經在這台 Mac 上佔的空間；是不是等於已下載的量沒有量過）告訴使用者。要把 `DROPBOX_FIX_READ_WAIT` 或 `DROPBOX_FIX_READ_MAX` 設大一點再跑一次 `download`，先問使用者：第一次的同意不包含這一次。

下載完再跑一次 `local-status`，確認 `online_only=0`。

### 在 Terminal.app 的視窗裡下載：`download-via-terminal`

```bash
dropbox-fix.sh download-via-terminal PATH
```

它在使用者的桌面開一個 Terminal.app 視窗跑同一個 `download`，等 Terminal 接下指令就返回（最多等 60 秒），印出 `run_id=<8 個英數字>`。這條路的檢查、鎖與計時由 plugin 附的小工具 `dropbox-run` 做（#36）；沒有核對過的 `dropbox-run` 時結束碼 10，改走〈交給使用者在 Finder 下載〉第 5 種。路徑不會寫進 AppleScript 或視窗裡的指令；它的契約是：交給視窗的東西與這次執行寫出的所有檔案（下載清單、進度、結果、停止原因），都只放在它自己建立的執行目錄 `~/.local/state/mac-dropbox/runs/<run id>` 裡；`runs` 資料夾與執行目錄都必須是使用者自己的、權限剛好 700、沒有任何 ACL；從家目錄到 `runs` 的每一層不可以是捷徑，從 `/` 到 `runs` 的每一層都不能讓別的帳號修改（屬於使用者或 root、group 與 others 不能寫（有 sticky bit 的除外）、沒有允許權限的 ACL 項目；只收回權限的 deny 項目不擋），由上往下逐層開啟、逐層檢查，交給 Terminal 的是檢查過的實體路徑；否則不開 Terminal。只防別的帳號：同一個帳號的程序本來就能改這些檔案，視為可信。視窗跑的是建立執行目錄當下複製的腳本與 `dropbox-run`，之後更新 plugin 不影響它。一次只能有一個 Terminal 下載：視窗裡的程式對 `runs/lock` 取得系統的檔案鎖，它啟動的下載與每一個讀取都持有同一把鎖，最後一個結束時由系統釋放，所以不會有殘留的鎖要清；另一個在跑時，新的會被拒絕（結束碼 9；建立執行目錄前與叫 Terminal 前各查一次）。

視窗那邊一次只下載一個檔，檔與檔之間停 180 秒；每次執行的第一個讀取前，都先等到距離上一次執行最後一個讀取滿 180 秒（時間記在 `runs/last-read`）；沒有可信的紀錄（第一次用、紀錄寫不進去或讀不到、上次執行沒跑完、重開過機）就等滿 180 秒；計時不看系統時鐘，改系統時間不影響。`fileproviderd` 的 pid 中途變了就整批停下，輸出 `stopped=fileproviderd_restarted`（2026-12-05 連續讀檔時 `fileproviderd` 自己結束過一次，見 #34）；開始時沒有 `fileproviderd` 在跑就不做這個比對。查 pid 失敗時照常往下讀：`--- download messages ---` 之後有一行去掉開頭的空格之後，以 `fileproviderd could not be looked up (pgrep failed` 開頭（`pass ` 開頭的行是檔名，不算）。看到就告訴使用者：那一行結尾是 `will not be noticed` 時，這次下載整次都沒有檢查 `fileproviderd` 有沒有重啟；結尾是 `was not checked this time` 時，那一次沒有檢查，下一次查得到時仍會和開始時的 pid 比。某個讀取停不下來也整批停下，輸出 `stopped=read_not_stopped`。這兩個停止原因優先於 `stopped=timeouts`、`stopped=fast_failures`。每個檔的讀取上限是預設的 300 秒。結束碼：

| 結束碼 | 意思 | 接下來 |
|---|---|---|
| 0，印 `run_id=` | 已交給 Terminal | 用 `terminal-result` 讀結果（下面） |
| 0，印 `online_only=0` | 沒有僅線上的檔，什麼都沒開，不算一次 Terminal 執行 | 跑 `local-status`：沒有 `scan_errors=` 而且 `online_only=0` 才進 Step 4；仍有僅線上的檔（檔案在這之間又變回僅線上），回 Step 2 重新說明、重新徵求同意 |
| 4 | 空間不夠，沒開 Terminal | 照 Step 2 空間不夠的那一點處理，不再問下載 |
| 6，沒有印 `run_id=` | 叫不動 Terminal（`osascript` 失敗，常見原因是沒有允許控制 Terminal），這次執行已取消（清理不完時執行目錄會留著，但不會再開始） | 〈交給使用者在 Finder 下載〉第 1 種 |
| 6，有印 `run_id=` | `osascript` 60 秒內沒回應（可能是 macOS 在問是否允許控制 Terminal；stderr 會說它停掉了沒有），或狀態不明；Terminal 仍可能開始跑 | 不要再叫一次，也還不要交給 Finder：先用 `terminal-result` 讀這個 run id |
| 7 | 讀不到路徑底下的每一個檔，沒開 Terminal | 同上一節結束碼 7 |
| 9 | 另一個 Terminal 下載正在跑，或它啟動的讀取還沒結束（stderr 說是哪個 run id），沒開 Terminal | 不要再開一個，告訴使用者；是這次對話開的就用 `terminal-result` 讀它。系統會在它們都結束時釋放鎖，之後再問一次；不需要也不要去刪 `runs/lock` |
| 1，沒有印 `run_id=` | 路徑錯誤、`runs` 資料夾不符合契約（不是使用者自己的、不是 700、有 ACL），或家目錄的實體路徑含反斜線、驚嘆號或控制字元（Terminal 用的 shell 對引號裡的這些字解讀可能不同，所以不交給它；掃描後沒有東西要下載時不受影響），沒開 Terminal；既有資料夾的權限不會被改 | 把 stderr 的原因告訴使用者。路徑含這些字時這條路走不了，但不在〈交給使用者在 Finder 下載〉的五種情況裡：停下回報，由使用者決定 |
| 1，有印 `run_id=`（在 stderr） | 已經交給 Terminal，但 `run_id=` 寫不到標準輸出：那次執行可能會開始 | 不是 Finder 的情況：用 stderr 裡的 run id 跑 `terminal-result` |
| 1，沒有印 `run_id=`，stderr 說 `dropbox-run` 已安裝但準備不了 | 指定的 `dropbox-run` 裝好了，但執行前要用的核對複本準備不了，只有這六種：`~/.local/share/mac-dropbox` 底下建不了私有資料夾、建出來的資料夾做不成只屬於使用者（ACL 去不掉、不是使用者的、不是空的）、安裝檔讀不進複本、複本的大小讀不到、複本的 SHA-256 算不出來、複本設不成可執行；沒開 Terminal，什麼都沒跑 | 停下，把 stderr 原樣告訴使用者。不問 `install-tool`（工具已經裝好，重裝不會改變結果），也不走 Finder（不在那五種情況裡） |
| 10 | 沒有核對過的 `dropbox-run`，沒開 Terminal。stderr 只有這兩種說法 | stderr 只說改走 Finder、沒有提 `install-tool`（這個 plugin 版本沒有指定工具，或開發測試用的 `DROPBOX_FIX_TOOL` 被設成不能用的值，這時即使有指定的工具也不會去找）：直接是〈交給使用者在 Finder 下載〉第 5 種，並把 stderr 告訴使用者。stderr 說要跑 `install-tool`（指定的工具沒裝、不是一般檔、太大或對不上）：照〈行為界線〉先問第 3 列；`install-tool` 回 0 就用同一個同意再跑一次 `download-via-terminal`，不裝或裝不成就是第 5 種 |
| 129、130 或 143 | 被訊號中斷（HUP、INT、TERM）。還沒叫 Terminal 就被中斷時，這次執行會被移除、不印 `run_id=`（移除不了時 stderr 說 `the run folder could not be removed`：執行目錄留著，但沒有叫 Terminal，不會開始）；叫了之後被中斷時，取消得了就取消，否則印 `run_id=` | 有印 `run_id=`：用 `terminal-result` 讀它。沒有印：告訴使用者被中斷了（執行目錄留著的話把 stderr 一起給他），不自己重跑，也不是 Finder 的情況 |
| 64 | 用法錯誤 | 檢查指令 |
| 其他 | 上面沒有列的結束碼。掃描的程序被外力結束時，launcher 把它的結束碼原樣傳出（例如 137），這時沒有叫 Terminal；launcher 自己被強制結束時狀態不明 | 停下，把結束碼與 stderr 告訴使用者；有印 `run_id=` 就用 `terminal-result` 讀它，沒有印就跑 `local-status` 重新量測，回 Step 2。不是 Finder 的情況 |

讀結果，每次最多等 SECONDS 秒（建議 120，Bash 工具一次呼叫有時間上限）。SECONDS 只算等結果的時間；執行目錄的鎖被另一個 `terminal-result` 或 `terminal-cancel` 佔住時，每次取鎖另外最多等 10 秒（等滿就回 1，stderr 以 `; ask again` 結尾），不算在 SECONDS 裡。不帶 SECONDS 的呼叫最多取四次鎖，所以最多多 40 秒；帶 SECONDS 時每等一秒查看一次，每次查看各取一次鎖。結果印出來之後才取不到鎖時，結束碼仍是 0，stderr 說執行目錄留著。印結果本身沒有時間上限，看讀的那一端。配合時間上限時，SECONDS 不要設到貼近上限：

```bash
dropbox-fix.sh terminal-result RUN_ID 120
```

還沒跑完時印 `started=yes|no`、`finished=no`，另外可能有 `cancelled=yes`（已取消）或 `interrupted=yes`（視窗在跑完之前結束了）。跑完時印 `started=yes`、`finished=yes`、`exit_code=<n>`，有停止原因時另印 `stopped=<原因>`，接著是 `--- download output ---` 與 `download` 的輸出、`--- download messages ---` 與它的進度訊息，並刪掉執行目錄。停止原因只看這個 `stopped=` 行，不從輸出內文找。`exit_code=8` 是視窗裡的程式拒絕執行：交接檔的內容不對，或它自己的程序編號記不下來；`exit_code=9` 是另一個 Terminal 下載或它啟動的讀取還在；兩者都一個檔都沒讀。執行目錄本身不符合契約時，視窗裡的程式什麼都不寫就結束，`terminal-result` 會找不到這個 run（結束碼 1）。視窗裡的程式已經不在、但它在結束前公布了結果時，照跑完處理，不會印 `interrupted=yes`。

結果印出來之後才刪執行目錄，結果的三個檔最後刪。刪到結果檔之前就失敗時（目錄裡有不是這次執行的東西、有刪不掉的檔或資料夾、`runs` 資料夾不讓刪），結果、`claim` 與標記檔都留著，stderr 會說，同一個 run id 可以再讀一次。刪結果檔的途中失敗時，stderr 會說是哪個檔刪不掉，這時不保證能再讀。結果檔都刪了、只剩標記檔刪不掉時，下一次 `terminal-result` 回 1、說沒有東西在跑這個 run（下表第 3 列），不會報成還在跑。

`terminal-result` 的結束碼，下表是封閉列舉：

| 結束碼 | 意思 | 接下來 |
|---|---|---|
| 0 | 印出了狀態或結果 | 照上面與下面的說明處理 |
| 1，stderr 結尾是 `ask again` | 執行目錄被另一個 `terminal-result` 或 `terminal-cancel` 鎖住，等了 10 秒還拿不到；什麼都沒動 | 過一會兒用同一個 run id 再問一次 |
| 1，stderr 有 `nothing is running it` | 這個 run 只剩 runner 的 `claim`，沒有程序編號也沒有結果：沒有東西在跑它。兩種原因都可能：上一次讀完結果之後的移除沒做完，或視窗裡的程式記不下自己的程序編號、又拿不回 `claim` | 不當成還在跑，不繼續等。跑 `terminal-cancel RUN_ID`（它會回 1，見下表）。`terminal-cancel` 的 stderr 說 `was removed`：沒有東西在跑，跑 `local-status`，照 Step 2 先看 `scan_errors=`，回 Step 2（仍有僅線上的檔就重新說明、重新徵求同意）。說 `could not be removed`：停下，把 stderr 告訴使用者 |
| 1，stderr 有 `could not write the result of run` | 結果印到一半寫不出去（例如讀輸出的那一端關了）：已經印出來的不完整，即使有 `finished=yes` 與 `exit_code=` 也不能用。執行目錄留著 | 不照印出來的部分做事。用同一個 run id 再讀一次；再遇到一次就停下，把 stderr 告訴使用者 |
| 1 | 其他沒有印出結果的情況：run id 找不到、等待途中執行目錄被刪了、結果或 `claim` 讀不到或查不到（已經跑完的也一樣）、另一個 `terminal-result` 或 `terminal-cancel` 同時把這個執行讀走或移除了（這一個會等對方做完；對方在這一個查看之後才讀走的話，這一次仍印「還沒跑完」，下一次就找不到這個 run id）、執行目錄鎖不住，或 stderr 說 `dropbox-run` 已安裝但準備不了（`terminal-cancel` 遇到也一樣） | 停下，把 stderr 告訴使用者。不問 `install-tool`、不走 Finder；執行目錄還在的話，之後可以用同一個 run id 再讀 |
| 10 | run id 發出之後，核對過的 `dropbox-run` 不見了或對不上（例如 plugin 更新了、安裝檔被刪）。stderr 會說這個 run 沒有工具就讀不了、不要在 Finder 下載同一批檔，結尾只有兩種 | 不是 Finder 的情況：那次執行可能還會開始，或正在讀檔。告訴使用者，請他不要同時在 Finder 下載同一批檔。stderr 結尾是 `Run install-tool, then ask again`：照〈行為界線〉先問第 3 列，裝好後用同一個 run id 再讀；使用者不同意安裝或安裝沒有回 0，就停下，把 run id 告訴使用者，不走 Finder。stderr 結尾是 `Report this message`（這個 plugin 版本沒有指定工具，或 `DROPBOX_FIX_TOOL` 被設成不能用的值）：停下，把 stderr 與 run id 告訴使用者，不問 `install-tool` |
| 64 | 用法錯誤：run id 不是 8 個英數字，或秒數不是 1 到 5 位數字 | 檢查指令，用 `download-via-terminal` 印出的 run id |
| 129、130 或 143 | 被訊號中斷（等結果、等執行目錄的鎖、包裝還沒啟動工具，或正在印結果時）：執行目錄沒有被動到，Terminal 那邊不受影響。正在印時被中斷的話，印出來的可能不完整。結果全部印完、等鎖要移除時才被中斷的，結束碼是 0，執行目錄留著 | 不照已經印出來的部分做事，之後用同一個 run id 再讀 |
| 其他 | 表上沒有的結束碼（例如被強制結束的 137）：結果不明 | 不假設執行目錄沒被動，也不走 Finder。用同一個 run id 再跑一次 `terminal-result`，照它的結果決定；只再讀這一次，第二次仍是表上沒有的結束碼就停下，把兩次的結束碼與 stderr 告訴使用者，不走 Finder |

`terminal-cancel` 的結束碼，下表是封閉列舉：

| 結束碼 | 意思 | 接下來 |
|---|---|---|
| 0，印 `cancelled=yes` | 取消了，Terminal 之後才開始也不會讀任何檔 | 照下面 `started=no` 那一點 |
| 0，印 `cancelled=no`、`started=yes` | 已經開始了，沒有被停掉 | 繼續用 `terminal-result` 等 |
| 1，stderr 結尾是 `ask again` | 執行目錄被另一個 `terminal-result` 或 `terminal-cancel` 鎖住，等了 10 秒還拿不到；什麼都沒改 | 過一會兒再跑一次 `terminal-cancel` |
| 1，stderr 有 `nothing was running it` 或 `nothing is running it` | 這個 run 只剩 runner 的 `claim`，沒有程序編號也沒有結果：沒有東西在跑它。兩種原因都可能：上一次讀完結果之後的移除沒做完，或視窗裡的程式記不下自己的程序編號、又拿不回 `claim`。不是進行中的執行，所以不印 `cancelled=` | `terminal-cancel` 的 stderr 說 `was removed`：沒有東西在跑，跑 `local-status`，照 Step 2 先看 `scan_errors=`，回 Step 2（仍有僅線上的檔就重新說明、重新徵求同意）。說 `could not be removed`：停下，把 stderr 告訴使用者 |
| 1 | 其他沒有確認取消的情況：run id 找不到、`claim` 既不是 `runner` 也不是 `cancel`、執行目錄鎖不住，或 `dropbox-run` 已安裝但準備不了 | 停下，把 stderr 告訴使用者；不走 Finder，那次執行仍可能開始 |
| 10 | 核對過的 `dropbox-run` 不見了或對不上，沒有取消 | 同 `terminal-result` 的結束碼 10：不是 Finder 的情況，告訴使用者不要同時在 Finder 下載。stderr 結尾是 `Run install-tool, then ask again`：照〈行為界線〉先問第 3 列，裝好後再取消一次；使用者不同意安裝或安裝沒有回 0，就停下，把 run id 告訴使用者，不走 Finder。結尾是 `Report this message`：停下，把 stderr 與 run id 告訴使用者 |
| 64 | 用法錯誤 | 檢查指令 |
| 129、130 或 143，stderr 有 `interrupted; nothing was changed` | 開始之前或等執行目錄的鎖時被訊號中斷：確定什麼都沒改，鎖放開之後也不會補做（取消一旦開始就會做完，不會停在一半） | 還要取消就再跑一次 `terminal-cancel` |
| 129、130 或 143，stderr 沒有那一句 | 包裝還沒啟動工具就被中斷，或中斷發生在別的地方：有沒有改到不明 | 照下一列 |
| 其他 | 表上沒有的結束碼（例如被強制結束的 137）：結果不明，可能已經寫下取消的 `claim` | 不假設沒有改動，也不走 Finder。用同一個 run id 跑一次 `terminal-result`：印 `cancelled=yes` 就視為已取消，那次執行不會讀任何檔，接著跑 `local-status`，照 Step 2 先看 `scan_errors=`，回 Step 2；其他結果照 `terminal-result` 的表（那張表的「其他」同樣只再讀一次） |

還沒跑完就再呼叫一次，有兩個上限。這兩個上限限的是 Claude 在對話裡等多久，不是下載本身：停止等待之後，Terminal 那邊照樣會跑完，之後隨時可以用同一個 run id 再呼叫 `terminal-result` 讀結果。

- `started=no`：最多等 2 分鐘（呼叫一次 `terminal-result RUN_ID 120`）。仍是 `started=no`，就跑 `terminal-cancel RUN_ID`：印 `cancelled=yes` 才是〈交給使用者在 Finder 下載〉第 2 種；印 `cancelled=no`、`started=yes` 表示剛好開始了，回到下一點繼續等；其他結束碼照上面 `terminal-cancel` 的表。
- `started=yes`、`finished=no`，而且沒有 `interrupted=yes`（有的話照下一點，不繼續等）：最多等「僅線上檔數 × (300 + 180) 秒，再加 5 分鐘」（300 是讀取沒有進度時的上限。0.10.3 起讀取一直有進度時，一個檔最久可以讀 3600 秒，這時等待可能會比下載先結束，照這一點處理即可。Terminal 那條路通常用這兩個預設的上限，Claude 這邊改不了：Claude 設的環境變數傳不到 Terminal 新開的視窗；使用者在自己的 shell 設定檔匯出（`export`）這兩個上限時，用的是那裡的值；這一點是讀程式得到的，沒有在真的 Terminal 量過）。超過就停止等待，告訴使用者 Terminal 那個視窗還沒跑完、run id 是什麼，請他之後再叫 Claude 讀結果；這時不建議同時在 Finder 下載同一批檔，Claude 也不自己開始 Finder 那一步。
- `interrupted=yes`：視窗裡的程式在跑完之前就不在了（例如視窗被關掉）；它啟動的讀取可能還在收尾，狀態不明；鎖會在那些讀取結束時由系統釋放。不自己重跑、不建議另開下載；跑 `local-status`，照 Step 2 的規則先看有沒有 `scan_errors=`（有就照那一點停下，不把 `online_only=0` 當成都下載完了），再把結果給使用者看，由他決定。

跑完之後照下表處理。由上往下找第一個符合的列，這張表是封閉列舉，不得依性質相似類推：

| 順序 | 結果 | 接下來 |
|---|---|---|
| 1 | `stopped=fileproviderd_restarted`、`stopped=read_not_stopped` 或 `stopped=unknown` | 停下，告訴使用者原因（`fileproviderd` 重啟見 #34），請他確認 Dropbox 正常之後再決定；不跑第二次，也不交給 Finder |
| 2 | `exit_code` 是 1、4、7、8 或 9 | 停下，把原因告訴使用者（4、7 同上一節的結束碼表；1 是路徑錯誤、下載中的檔案清單或結果寫不進去，或下載在停頓中被中斷（視窗在兩個檔之間被關掉或按了 Ctrl-C，訊息裡有 `the pause was cut short`）；8、9 見上面）；不跑第二次 |
| 3 | `exit_code=5` | 那個視窗的 policy 也是 `off` 或 `default`：〈交給使用者在 Finder 下載〉第 3 種 |
| 4 | `exit_code` 是 0 或 2 | 跑 `local-status`。有 `scan_errors=` 就照 Step 2 停下；`online_only=0` 就進 Step 4；仍有僅線上的檔時（不論結果有沒有 `stopped=` 行）：這是第一次，就先照 Step 2〈先看 Dropbox 的 domain〉跑 `probe`（第 1 個時刻），是 `startup_failed` 就照那張表停下、不跑第二次，否則用同一個同意再跑第二次 `download-via-terminal`（讀取逾時或失敗之後檔案仍可能自己下載完：2026-12-05 看過一次，2026-11-14 也看過一次大檔第二輪 1 秒就讀完）；這是第二次，就是〈交給使用者在 Finder 下載〉第 4 種，交接前的量測由那一節做。結果的 `stopped=` 行是 `timeouts` 或 `fast_failures` 時，把它一併告訴使用者；第二次之後仍是 `fast_failures` 時，另外請使用者看 Dropbox 本身（選單列圖示、暫停、重新登入、重開 Dropbox） |
| 5 | 其他 `exit_code` | 停下，把輸出告訴使用者 |

### 交給使用者在 Finder 下載：只有這五種情況

下表是封閉列舉，不得依性質相似類推。交給 Finder 之前，先照 Step 2〈先看 Dropbox 的 domain〉跑 `probe`（第 2 個時刻）：量到 `startup_failed` 時，這五種都不適用，照那張表停下（這時在 Finder 下載預期同樣不行，未驗證）；其他值就繼續交接。落到任一種，就照〈只說明步驟，由使用者自己做〉第 1 列請使用者在 Finder 選「設為離線存取」，等他說下載完了再跑 `local-status`（先看 `scan_errors=`，同 Step 2）。

| # | 情況 |
|---|---|
| 1 | `download-via-terminal` 結束碼 6，而且沒有印 `run_id=`（叫不動 Terminal）。告訴使用者原因；他允許 Claude 控制 Terminal 之後可以再試一次 |
| 2 | `terminal-result` 等過 2 分鐘之後仍是 `started=no`（包括結束碼 6 但有印 `run_id=` 的那一次），而且 `terminal-cancel` 印出 `cancelled=yes`。取消之後 Terminal 才開始也不會讀任何檔，不會跟 Finder 同時下載 |
| 3 | Terminal 裡的下載回 `exit_code=5`（那個視窗的 policy 也是 `off` 或 `default`） |
| 4 | 第二次 `download-via-terminal` 跑完、照上表第 4 列處理之後，沒有 `scan_errors=` 的 `local-status` 仍量到 `online_only` 大於 0 |
| 5 | `download-via-terminal` 結束碼 10（沒有核對過的 `dropbox-run`），而且 stderr 只說改走 Finder（這個 plugin 版本沒有指定工具，或 `DROPBOX_FIX_TOOL` 被設成不能用的值）、使用者不同意 `install-tool`，或 `install-tool` 沒有回 0。`terminal-result`、`terminal-cancel` 的結束碼 10 不算在內 |

## Step 4：做使用者原本要做的事

照使用者的原始要求做。要複製或備份時，照下一節說明每個方法的驗證狀態。

## 複製或備份 Dropbox 裡的檔案

每個檔案都帶 `com.dropbox.attrs` 與 `com.dropbox.internal` 兩個延伸屬性，而 macOS 的 `cp` 預設會連延伸屬性一起複製。下表是目前知道的做法：

| 做法 | 實際發生什麼 | 驗證狀態 |
|---|---|---|
| 先 `download`，再用 `cp -pRX` 複製（保留修改時間、不帶延伸屬性），之後只補回 `com.apple.FinderInfo` | 117 個檔的副本與原檔 sha256 全部一致，修改時間保留；剛複製完的幾分鐘副本沒有 `com.dropbox.*` 屬性，幾小時後再看，117 個副本中 116 個有了 Dropbox 自己的屬性 | verified：macOS 27.3、Dropbox 280.3.5020，2026-11-14 實測一次；Dropbox 有沒有上傳副本沒量 |
| 先 `download`，再在同一個 Dropbox 資料夾裡 `mv`（改名或搬到子資料夾） | 搬移前後 sha256 一致，修改時間保留 | verified：macOS 27.3、Dropbox 280.3.5020，2026-11-14 實測一次；對僅線上檔案直接 `mv` 沒量 |
| 一般的 `cp -p`，副本帶著原檔的 `com.dropbox.attrs` 與 `com.dropbox.internal` | 90 秒內 Dropbox 換上副本自己的 `com.dropbox.attrs`，沒有出現衝突的複本，副本沒有被當成原檔；不帶屬性的 `cp -pX` 副本同樣在 90 秒內拿到自己的屬性 | verified：macOS 27.3、Dropbox 280.3.5020，2026-11-14 實測一次（一個 40 byte 的檔）；副本有沒有出現在 dropbox.com 沒有在網頁上核對 |

`-X` 也會丟掉 Finder 的顏色標記（`com.apple.FinderInfo`）。要保留時，對原本帶這個屬性的檔案逐一補回：`xattr -wx com.apple.FinderInfo "$(xattr -px com.apple.FinderInfo 原檔 | tr -d ' \n')" 副本`。另外，檔案經過「設為僅供線上存取」再下載之後，Finder 顏色標記本身也會消失（2026-11-14 觀察一次），所以重要的標記不要只靠 Finder 顏色保存。

複製完用 hash 比對：對來源與副本各做一份相對路徑的 `shasum -a 256` 清單，兩份要完全相同。

## 驗證到哪裡

| 行為 | 狀態 |
|---|---|
| 僅線上的檔案帶 `dataless` flag，`ls -l` 仍顯示完整大小 | 已實測（macOS 27.3、Dropbox 280.3.5020，2026-11-14） |
| 讀取檔案內容會讓 File Provider 下載它 | 已實測一次（2026-11-14）：117 個檔、約 117 MB、約 18 分鐘；當時是四個檔平行讀取，不是 `download` 子命令；當時還沒有 `materialize_policy`，那個程序的 policy 沒量 |
| `local-status` 與 `download` 的輸出、結束碼、空間檢查、逾時、連續逾時就停、查 pid 失敗時照常往下讀 | 只在測試裡用替身指令驗過（`tests/test_local.sh`） |
| `download-via-terminal`、`terminal-result`、`terminal-cancel`、`install-tool` 的輸出與結束碼、AppleScript 不含路徑、執行目錄的建立、契約檢查與刪除、取消與開始互斥、兩個 Terminal 下載的鎖（讀取還活著時鎖不放）、檔與檔之間與兩次執行之間的停頓、`fileproviderd` 重啟就停 | 只在測試裡用替身 `osascript`、`pgrep`、`curl` 驗過（`tests/test_local.sh`），`dropbox-run` 的 ACL、權限、計時紀錄另有 `swift test`；測試不開真的 Terminal |
| #36 verify 第 2 到 8 輪的修正：核對複本改放安裝檔旁邊（`~/.local/share/mac-dropbox/tool.XXXXXX`，不放 `$TMPDIR`），資料夾去掉所有 ACL、複本由工具自己在結束時刪，`terminal-result` 在印結果之前就刪（工具從第一行就擋住訊號），留下來的超過一天後，由下一次通過核對的執行清掉（工具對不上或沒裝的結束碼 10，與「準備複本失敗」的結束碼 1，那次呼叫不刪自己複本以外的東西；工具通過核對之後才回的結束碼 1，例如找不到那個 run，不在此限，那次呼叫照樣會清。安裝資料夾是捷徑時也清得到。用 `DROPBOX_FIX_TOOL` 時不建也不清任何複本，工具也不把結尾有斜線的路徑、或名為 `tool.x` 的捷徑當成自己的複本）；工具已安裝但複本準備不了是結束碼 1；包裝直接變成工具（exec），送給包裝的訊號就是送給工具，結束碼就是工具的；`terminal-result` 等待中、`terminal-cancel` 也處理訊號；等執行目錄的鎖最多 10 秒、可以被中斷（鎖剛好在訊號之後放開也一樣），`terminal-result` 印結果時訊號立刻生效（印到一半也會結束，執行目錄留著），被中斷的 `terminal-cancel` 什麼都不改；只剩 runner 的 `claim`、沒有程序編號也沒有結果的 run 不算進行中（`terminal-result` 回 1，`terminal-cancel` 清掉）；視窗裡的程式寫不出程序編號時公布結束碼 8，連結果也寫不出就把 `claim` 拿掉，不碰原本就在的檔；還沒開始下載就開不了輸出檔時也一樣還原，那次執行可以取消；背景的讀取（安裝檔的、直接 `download` 的）與 `curl` 啟動時收到的訊號等 pid 記下來才處理；路徑檢查的每一種訊息與下載的進度都只有一行（開了 `xpg_echo` 也一樣）；讀輸出的那一端關了時，下載的摘要寫不出去是結束碼 1；`pace` 子命令不擋訊號，收到就結束；家目錄的路徑含反斜線、驚嘆號或控制字元時不交給 Terminal（沒有東西要下載時不受影響）；launcher 被中斷時照實說執行目錄有沒有移除；掃描被中斷或輸出過多時連它啟動的程序一起停；執行目錄先全部看過才刪、結果檔最後刪、先刪標記檔再刪 `claim`；結果與「跑完了沒」的查看都在執行目錄的鎖裡做；`terminal-result`、`terminal-cancel` 沒有工具時（結束碼 10）說不要在 Finder 下載；`exit_code` 長度不限、`stopped=` 以位元組比對；工具自己設 umask；`osascript` 與 `shasum` 用完整路徑；`install-tool` 用 rename、`curl` 可以被中斷、不留暫存檔；停頓中被中斷（INT、TERM，或關視窗的 HUP）是結束碼 1；`last-read` 是 FIFO 時移除 | 只在測試裡用替身驗過（`tests/test_local.sh`、`swift test`），沒有在真的 Terminal 與 Dropbox 上跑過。只有 `swift test` 的：取不到執行目錄的鎖就什麼都不做、查不到不當成不存在（含 `claim`）、腳本送不進 `osascript` 算失敗、拿到鎖時訊號已經在等、或已經超過時間上限，就不做鎖底下的事。用 bash 的 DEBUG trap 在腳本的那一行前面插入動作驗的，不是真的時序：包裝在啟動工具前收到訊號、安裝目的地在檢查之後才變成資料夾、安裝檔在檢查之後才變成 FIFO、背景的讀取與 `curl` 的 pid 記下來之前收到訊號。「PATH 上的 `osascript` 不會被執行」與「複本的大小或 SHA-256 取不到是結束碼 1」是在禁止執行 `/usr/bin/osascript`、`/usr/bin/stat`、`/usr/bin/shasum` 的 sandbox 底下驗的。測試沒涵蓋的：工具被強制結束（KILL），或 exec 之後、執行檔載入完成之前收到訊號時，`tool.XXXXXX` 會留在安裝資料夾（超過一天後由下一次通過核對的執行清掉，這個清理有測；「第一行就擋住訊號」做不出確定的時序來測）；`terminal-result` 回報「還沒跑完」之前 run 才被另一個讀取移除、或 runner 才結束的時序（程式先確認 runner 不在，再到鎖內看一次結果）；「掃描的 leader 已結束」的測試證明的是訊號在等、leader 已結束還沒被收割時不留下子程序，它分不出是 launcher 的哪一個分支做的；包裝（bash）啟動時 INT 就被忽略的話，`install-tool` 與啟動工具之前的 INT 接不到，這是 bash 的限制；已經跑完的 run 的 `claim` 讀不到時回 1；launch 各個檢查點的訊號處理只測了「一開始就有訊號在等、鎖又被別人持有」這一種；取不到執行目錄的鎖時 launch 印的訊息；視窗裡的程式剛公布結果就結束、`terminal-result` 剛好在兩次查看之間的情況（程式會再查一次，但做不出確定的時序來測）；刪結果檔途中失敗。已知限制（#36 第 8 輪之後維護者決定不再修）：下載途中磁碟滿了、視窗裡的程式寫不出 `exit_code` 時，`terminal-result` 報中斷、`terminal-cancel` 說已經開始，執行目錄要手動刪；讀 stderr 的那一端在下載途中關了時，`download` 會被 SIGPIPE 結束（141）；執行被丟下之後，它的程序編號剛好被另一個帳號的程序重用時，`terminal-result` 仍說還沒跑完，不說中斷 |
| 裝好的 `dropbox-run` 能不能信任 | 信任等同 plugin 本身的腳本（維護者 2026-12-06 決定）：兩者都放在使用者自己的資料夾裡，所在的各層資料夾都不逐層檢查。執行前會先把裝好的檔複製到安裝檔旁邊新建的私有資料夾（`~/.local/share/mac-dropbox` 底下，不是 `$TMPDIR`），對複本核對 SHA-256，對上才執行複本。安裝資料夾本身別的帳號寫得進去時（例如權限是 777）不在防護範圍，與 plugin 的資料夾相同 |
| 在 Terminal.app 的視窗裡下載（`download-via-terminal` 的做法） | 實測兩次（macOS 27.3、Dropbox 282.3.8974，2026-12-05），都不是用這一版的 `download-via-terminal`，停頓與 pid 檢查當時還沒有：`osascript` 叫 Terminal 開的視窗裡 `materialize_policy=on`，從 Claude Code 開的 tmux 裡是 `off`。第一次在一個視窗連續讀檔：前兩個約 7 MB 的檔讀到 300 秒被停、停在約 4 MB，一個約 0.5 MB 的檔讀了 127 秒失敗、之後檔案變成本機的，沒有一個讀取在上限內讀完；18:40 `fileproviderd` 自己結束（#34）。第二次 18:59 到 19:24，一個視窗只讀一個檔、檔與檔之間停 180 秒：剩下的五個檔全部下載完，`fileproviderd` 的 pid 沒變。只有這一次，停頓是不是讀得完的原因未驗證。2026-12-06 用 bash 版的 `download-via-terminal` 跑過一次（同樣的 macOS 與 Dropbox 版本，停頓設 10 秒）：一個約 150 KB 的僅線上檔讀了 154 秒，`exit_code=0`，`fileproviderd` 的 pid 沒變。`dropbox-run` 版實跑一次（macOS 27.3、Dropbox 284.3.5233，2026-12-16，本機編譯、未簽章、以 `DROPBOX_FIX_TOOL` 指定）：一個約 190 KB 的僅線上檔，先停 180 秒再讀 117 秒，`exit_code=0`，之後 `online_only=0`、內容讀得到，`fileproviderd` 的 pid 沒變，執行目錄清掉了。已發佈的 0.10.0（同一天、同樣的版本，經 `install-tool` 從 GitHub Release 安裝）再跑一次：一個約 47 KB 的僅線上檔讀了 200 秒，離上一次讀取已超過 180 秒所以沒有停頓，`exit_code=0`，內容完整，`fileproviderd` 的 pid 沒變。開了視窗後立刻 `terminal-cancel`：`cancelled=yes`，檔案沒有下載，執行目錄清掉了。讀取途中取消或中斷在真的 Terminal 上未驗證 |
| `local-status` 在真的 Dropbox 資料夾上，分得出本機與僅線上 | 已實測（macOS 27.3、Dropbox 280.3.5020，2026-11-14）：5 個檔設為僅供線上存取後量到 `online_only=5`（當時還沒有 `materialize_policy` 這一行） |
| `download` 在真的 Dropbox 資料夾上跑 | 已實測一次（macOS 27.3、Dropbox 280.3.5020，2026-11-14）：5 個檔、200 MB，712 秒，結束碼 0；大檔第一輪 300 秒被停、第二輪 1 秒讀完；沒有留下讀取程序。當時還沒有 `materialize_policy`，那個程序的 policy 沒量 |
| 連線狀態下，讀到上限時停掉真的讀取 | 已實測兩次（macOS 27.3、Dropbox 280.3.5020，2026-11-14）：`stopped after 300s`，之後沒有殘留的讀取程序 |
| 讀取期間，僅線上檔在本機佔的區塊數（`st_blocks`）會逐步增加，所以 `download` 能看出讀取有沒有進度；`st_blocks` × 512 等於已下載的量 | 未驗證（#57）。2026-12-18（macOS 27.4、Dropbox 284.3.5251）只在沒有讀取時量過一個 391 MB 的僅線上檔：早上第二次執行被中斷之後約 88 MiB，14:09 約 216 MiB，之後 20 秒沒有變；那個檔同時帶 `compressed` flag。區塊數不增加時，讀取和以前一樣在 `DROPBOX_FIX_READ_WAIT` 秒停；有進度就延長、`DROPBOX_FIX_READ_MAX` 與以時鐘計的上限只在替身測試裡驗過 |
| `local-status` 的 `online_only_allocated_bytes`（區塊數 × 512）與 `stat` 一致 | 已實測一次（macOS 27.4、Dropbox 284.3.5251，2026-12-18）：一個仍帶 dataless、已有配置區塊的 391 MB 僅線上檔印出 `online_only_allocated_bytes=226492416`，同一時間 `stat -f %b` 是 442,368（× 512 相同）。這只說明欄位算得對，不說明讀取期間區塊數會增加 |
| Dropbox 的 domain 啟動失敗時先停下（Step 2〈先看 Dropbox 的 domain〉） | `probe` 量到 `domain_state=startup_failed`、`domain_startup_error=sqlite_locked` 實測一次（macOS 27.4、Dropbox 284.3.5251，2026-12-17，系統更新並重開機之後）；同一時間另一個 session 回報經 Terminal 讀兩個檔都在約 1 秒內失敗（不是這裡量的）；之後用 `dropbox-fix` 重啟 `fileproviderd`，`domain_state` 回到 `alive`（重啟後有沒有下載成功，沒有量）。照那張表停下並轉到 `dropbox-fix` 的流程沒有實際跑過，只有測試檢查 skill 的文字。`startup_failed` 時在 Finder 選「設為離線存取」能不能下載、錯誤不是 `sqlite_locked` 的 `startup_failed`、其他值（`no_process`、`absent`、`unknown`）之下下載會不會失敗，未驗證 |
| 離線時 `download` 停得下來（`stopped=timeouts`） | 未驗證（只在替身測試裡驗過） |
| Finder 右鍵選單裡 Dropbox 的「設為離線存取」與「設為僅供線上存取」 | 選單文字已核對（macOS 27.3、Dropbox 280.3.5020，繁體中文介面，2026-11-14）；英文介面的文字未核對 |
| 下載後被系統回收成僅線上 | 觀察到一次（macOS 27.3、Dropbox 281.3.5375）：2026-11-14 全部下載的資料夾，2026-11-18 量到 148 個檔裡 143 個回到僅線上；那個資料夾沒有設為離線存取。設為離線存取之後會不會被回收，未驗證（#3） |
| 從 Claude Code 的 Bash 工具讀僅線上的檔立刻回 `Resource deadlock avoided`，`download` 每個檔約 1 秒失敗 | 已實測（macOS 27.3、Dropbox 281.3.5423，2026-12-01）：直接讀取在兩個 session 各一次，`download` 每檔約 1 秒失敗只在第一個 session 量過。更早一次（2026-11-18、Dropbox 281.3.5375）看到的是讀取逾時與讀取錯誤，沒有看到這個錯誤，也沒量 policy |
| Claude Code 的 Bash 工具開出的 shell 與 launchd 起的一般程序，`materialize_policy` 都是 `off` | 已實測（macOS 27.3，2026-12-01）：Claude Code 的 shell 兩個 session、launchd 起的程序一次；一個第三方終端機 App 裡的 shell 也是 `off`。Terminal.app 新開的視窗裡的 shell 是 `on`（2026-12-02 量一次）。`man getiopolicy_np` 寫明系統預設是 `off`。`on` 的 Terminal 視窗裡用手寫流程下載完過一次（見上面 Terminal.app 那一列）；是誰把它設成 `on`，未驗證 |
| `local-status` 印出 `materialize_policy=off`，`download` 以結束碼 5 結束、一個檔都沒讀 | 已實測一次（macOS 27.3、Dropbox 281.3.5423，2026-12-01）：一個僅線上檔，結束後仍是僅線上 |
| `materialize_policy=off` 時，使用者在 Finder「設為離線存取」能把檔案下載下來 | 未驗證 |
| 程序自己把 policy 改成 `on` 再讀 | 試過一次（2026-12-01）：改得成，但讀取卡住約 4 分鐘仍沒下載完，原因沒查出。當天由 App 開檔也花了約 2 分鐘到 10 分鐘以上，可能只是 Dropbox 慢；這一版不用 |
| 從 launchd 另起一個程序讀（`launchctl submit`） | 試過一次（2026-12-01）：回 `Operation not permitted`；所以不用 |
| 交給 `open`（LaunchServices）由 App 開檔 | 試過一次（2026-12-01）：第一個僅線上檔約 2 分鐘內可讀；第二個在 10 分鐘以上之後那次量測時已下載，中間沒量，是不是 App 開檔觸發的沒有確定。會在使用者的桌面開 App；這一版 skill 不用，要不要提供由維護者決定（#18） |
| plugin 的 hook：每則訊息、每個 Bash 指令與每次 Read 都會啟動一支很短的腳本；Bash 指令或 Read 碰到 Dropbox 資料夾、或工作目錄在裡面時，附一則提醒說明這個 skill（不擋任何指令；0.8.1 以前是每個 session 第一次先擋下） | 提醒送到模型、指令照常執行已實測（Claude Code 2.1.337、macOS 27.3、`claude -p --plugin-dir`、模型 claude-haiku-5-5，2026-12-07，三次），三次讀小檔的任務裡模型都沒有因為提醒載入這個 skill；兩次整批備份的任務，第一個動作都是載入它（由隨訊息的說明觸發）。0.8.1 以前的擋下 3 次中 3 次先載入（Claude Code 2.1.327、Sonnet）。判斷規則只在 `tests/test_hooks.sh` 驗過；提醒不保證模型載入。0.10.0 把提醒裡 `off`／`default` 那一句改成經 Terminal.app 下載，改過的文字沒有重跑 |
| 其他 macOS 版本、其他 Dropbox 版本 | 未驗證 |
