# Changelog

## 0.10.5 — 2026-12-20

`pgrep` 查詢失敗不再當成「沒有這個程序」（#68）。`dropbox-run` 沒有改，`dropbox-run.pin` 仍指定 0.10.0 的執行檔。

- 原因：在 UTF-8 的 locale 下，只要有一個屬於使用者的程序帶有不合法的 UTF-8，macOS 的 `pgrep` 就可能什麼都不印、以 3 結束。在 macOS 27.4 上量到：位元組在任何一個參數裡時，`pgrep -f` 失敗（`probe` 的延伸與殘留的 `sqlite3`）；在程序的名稱（argv[0]）裡時，`pgrep -x` 也失敗（Dropbox 主程式與 `fileproviderd`，包括 `download` 與 `restart-fileproviderd`）。腳本只看有沒有印出 pid，於是把正在跑的程序報成沒在跑。沒有樣式的 `pgrep -g` 不受影響。
- `dropbox-fix.sh` 的每一次查詢都改用 `LC_ALL=C`，這種程序不再影響結果。
- 查詢仍然失敗時（結束碼不是 0 或 1）：`probe` 的 `dropbox_app`、`dropbox_extension`、`fileproviderd`、`stray_sqlite3` 印 `unknown`，知識庫裡用到它們的條件不成立（指名要 `unknown` 的除外）；`download` 照常讀下一個檔，在 stderr 說這次沒有查到 `fileproviderd`，下一次查到時照常比對（開始時就查不到，這次下載不比對，也說一聲）；`restart-fileproviderd` 說查不到，不送訊號，也不說沒在執行。送了訊號之後才查不到時，說不知道新的有沒有出現，結束碼仍是 2。`pgrep` 自己的錯誤都留在 stderr；`probe` 對每個查不到的訊號、`download` 對每次沒做的檢查、`restart-fileproviderd` 對讓它停下或沒有結論的那一次，另外印出結束碼。
- 驗證：`LC_ALL=C` 讓 `probe` 找得到程序，是用真的 `pgrep` 與真的起來的程序驗的（macOS 27.4）。`probe` 印 `unknown`、`match` 不因此對到條目、`restart-fileproviderd` 一開始就查不到時不送訊號，在沙盒裡讓真的 `pgrep` 失敗，實跑過一次（2026-12-20）。`download` 遇到查詢失敗，在測試裡用替身驗過，#68 第 2 輪 verify 另外讓真的 `pgrep` 失敗跑過一次（其他指令是替身）；送了訊號之後才查不到，只在測試裡用替身驗過。
- `dropbox-fix` 把 `probe` 的輸出存下來，`match` 比對同一份，不再量第二次；說明 `unknown` 的意思與對照時怎麼說、`restart-fileproviderd` 的結束碼 1 與 2 各有哪幾種情形，以及 `confirm` 指令裡的 `pgrep` 印出 `illegal byte sequence` 時怎麼辦。`dropbox-use` 說明 stderr 出現 `fileproviderd could not be looked up` 時要告訴使用者。
- 測試裡找真的程序的地方（`tests/test_local.sh` 的 `pids_of`）也改用 `LC_ALL=C`，並把查詢失敗和「沒有這個程序」分開。

同一版也補上 `read_one` 時鐘規則的測試（#66，只有測試與文件）：

- 五個新測試，各釘住一條原本改壞了也測不出來的規則：時鐘剛好等於上限還不算過、剛好等於 wait 也不算過、時鐘只比輪詢數多一秒時停止行寫輪詢數、多兩秒時寫時鐘的秒數、每次停頓之後只讀一次 `%b`。「慢的 `stat` 不會拉長 wait」的 wait 由 2 秒改成 3 秒，時鐘剛好過了一秒，多等一秒的改法與從讀取前的 `%b` 就開始計時的改法都會失敗。
- 假造的時鐘改寫：先 `unset SECONDS`，它就變成普通變數，不會在兩個指令之間自己多走一秒；0.10.4 條目裡讀回 `SECONDS` 容許差一秒的檢查與各個記號，由一份照順序的紀錄取代。每個假造時鐘的測試（21 個）都照紀錄檢查：每次讀取之前剛好跳一次，每次停頓之後接一次取樣與一次 `%b`，或接讀取結束。

## 0.10.4 — 2026-12-19

#56 第 2 輪 verify 留下的九項（#64）。只有第一項改變行為，其餘是測試與文件。`dropbox-run` 沒有改，`dropbox-run.pin` 仍指定 0.10.0 的執行檔。

- `download` 的讀取在一秒的停頓裡結束時，不再多讀一次 `%b`：`sleep 1` 之後先看讀取還在不在，已結束就不取樣。之前會多跑一次 `stat`，`stat` 卡住時（#59）連已經結束的讀取也跟著等。附帶的影響：被拒絕的讀取（結束碼 1、檔仍僅線上）遇到慢的 `stat` 時，花的秒數不再多算那一次 `stat`，所以比以前更常落在 2 秒以內、算進 `stopped=fast_failures` 的連續三次；秒數因此更接近讀取本身花的時間。
- `dropbox-use` 的 Terminal 等待規則：那條路「通常」用預設的上限，不是「一律」。Claude 設的環境變數傳不到 Terminal 新開的視窗，Claude 改不了；使用者在自己的 shell 設定檔匯出（`export`）這兩個上限時，用的是那裡的值（runner 繼承 Terminal 那個 shell 的環境；這是讀程式得到的，沒有在真的 Terminal 量過）。
- 更正 0.10.3 的三句：睡眠同時跨過 `DROPBOX_FIX_READ_MAX` 時，停止行寫兩個上限之中先到期的那一個，不一定是 no growth；那個 391 MB 的檔量到的是已配置約四分之一的區塊，不是已下載約四分之一；量的時間是第二次執行（`DROPBOX_FIX_READ_WAIT=540`，跑到一半被使用者中斷）之後，不是第一次在 300 秒停下之後。
- README 與 `dropbox-use` 的驗證表：量到的那個檔寫成「仍帶 dataless、已有配置區塊」，不寫「下載到一半」（沒有量過）；約 88 MiB 是早上第二次執行被中斷之後量的。
- 測試：替身的成長只在那個檔的第一次讀取開始之後才算，讀取前的 `%b`（`scan` 的、讀取前的第一次）不算成長，測試不再依賴腳本讀了幾次 `%b`（#62 拿掉 `scan` 那次之後也一樣）；讀取的結束記號在下一次讀取開始時清掉。`download` 的讀取測試裡，停止行的秒數一律在假造的時鐘上（`BASH_ENV` 加 DEBUG trap 設 `SECONDS`）比對，共 16 個：hanging read 與 progress（兩次讀取各一行，都是 2 秒）、停止行、讀到上限（4 秒）、上限小於 wait（3 秒）、先成長後停滯（4 秒）、慢的 `stat` 兩個（取樣成本 3 秒，並檢查只取樣一次）、「兩個上限誰先到期」的三個（上限先到、no growth 先到、同一秒）、`DROPBOX_FIX_READ_MAX` 是 `08`（8 秒）與 `0`（2 秒）、`%b` 不是整數的下載（2 秒）、停不下來的讀取的兩種形式（都是 4 秒，不含停下讀取的那 2 秒）。其中 9 個比對整行；讀到上限、上限小於 wait、先成長後停滯、兩個慢 `stat`、`08` 與 `0` 這 7 個比到括號前的開頭（它們的 Example 寫的就是開頭）。16 個都另外數停止行（含停不下來的那種）總共幾行，多印一行秒數不同的停止行就會失敗。仍看真實時鐘的只有五個測試的牆上時間上下限：讀取卡住時 15 秒內停、讀到上限 4 到 10 秒、上限小於 wait 至少 3 秒、先成長後停滯 20 秒內、讀取正在開始時收到訊號 8 秒內結束；它們只限制測試跑多久，不比停止行的秒數。假造的時鐘在 `read_one` 的 `sleep 1`、`READ_PID=$!` 與取樣各留一個記號，每次讀取之前另外跳 1000 秒，取樣時讀回 `SECONDS`、確認與這次設的值相差不超過一秒；記號少一個、讀回的值不符，或記下的讀取與 `dd` 替身看到的不是同一批時，測試失敗並說明是哪一種。progress 另外依序比對進度標頭與結果行，每次讀取後面要各接自己的那一行。取樣之前先等（有上限）那個檔的這一次讀取開始，同一個檔再讀一次時也等；等不到就留下記號、測試失敗並說明原因，事件的順序不靠程序啟動的快慢。「讀取在停頓中結束」的測試用握手：讀取在迴圈看到它還在之後、第一次停頓之前結束，`read_one` 等它結束才往下（對 `read_one` 來說就是讀取在停頓中結束：下一次看讀取是停頓之後的那次檢查）。`%b` 不是整數的兩個 Example 多放一個區塊數正常、排在前面的僅線上檔（scan 依名稱排序），檢查總和保留它（1536，不是被歸零），stderr 沒有算術錯誤。每個改過或新增的測試都對它該抓到的突變跑過一次，都會失敗。

## 0.10.3 — 2026-12-18

讀取期間檔案的區塊數有增加時，`download` 不再固定在 300 秒停下；輸出也看得出一個僅線上的檔已經在本機佔了多少空間（#56）。`dropbox-run` 沒有改，`dropbox-run.pin` 仍指定 0.10.0 的執行檔。Terminal 那條路的 runner 在 Terminal 新開的 shell 裡跑，繼承那個 shell 的環境，另外設 `DROPBOX_FIX_RUN_DIR`、`DROPBOX_FIX_PAUSE`、`DROPBOX_FIX_TOOL`；Claude 這邊設的環境變數傳不過去，所以那條路通常用下面的預設值。

- 讀取期間，`download` 每秒讀一次檔案在本機佔的區塊數（`stat -f %b`，只讀 metadata）。區塊數連續 `DROPBOX_FIX_READ_WAIT` 秒（預設 300）沒有增加，或從開始讀已過新的 `DROPBOX_FIX_READ_MAX` 秒（預設 3600），就停掉這次讀取；停法（TERM、有上限地等、再 KILL）不變。兩個時間除了數每秒一次的輪詢，也看 shell 的時鐘（`SECONDS`）：每次輪詢都跑一次 `stat`，`stat` 變慢時上限不會跟著拉長（約多一秒加一次 `stat`）。這不是精確的截止：檢查在兩次 `stat` 之間做，`stat` 不返回時兩個檢查都不會執行（#59）；回報的秒數是讀取本身跑的時間，不含停下讀取花的時間。時鐘也算進 Mac 睡眠的時間：睡眠超過 `DROPBOX_FIX_READ_WAIT` 秒、醒來後第一次取樣沒看到成長，讀取就停下，睡眠的時間也算進 `DROPBOX_FIX_READ_MAX`；睡眠同時跨過 `DROPBOX_FIX_READ_MAX` 時，停止行寫兩個之中先到期的那一個，可能是 `at the upper limit`（從程式推得，沒有實測；#61）。`DROPBOX_FIX_READ_MAX` 不是 1 到 5 位數字（空值也算）時是用法錯誤（結束碼 64），前導零讀成十進位；小於 `DROPBOX_FIX_READ_WAIT` 時以 `DROPBOX_FIX_READ_WAIT` 為準。
- 被停掉的讀取，stderr 那一行寫出是哪個上限停的（`with no growth for <秒>s` 或 `at the upper limit`），以及 `<位元組> of <大小> bytes allocated on this Mac`。兩個條件在同一次檢查都成立時（`stat` 很慢時會發生），寫在時鐘上先到期的那一個，同一秒算沒有成長。停不下來的讀取，那一行是 `could not be stopped after <秒>s` 加上同樣的上限說明。
- `local-status` 在 `online_only_bytes=` 之後多印 `online_only_allocated_bytes=`；`download` 結束時仍有僅線上的檔，在 `still_online_only=` 之後多印 `still_online_only_allocated_bytes=`。兩者都是區塊數 × 512；大於 0 只表示至少一個仍是僅線上的檔已經在本機佔了空間。
- `dropbox-use` Step 3：結果沒有 `stopped=`、仍有檔案僅線上時，把已在本機佔的空間告訴使用者；要把上限設大再跑一次之前先問（第一次的同意不包含這一次）。這是無人值守的診斷先取的保守做法（#56 的 Choice Default Record），維護者可以改。
- 之前的行為：每次讀取固定在 `DROPBOX_FIX_READ_WAIT` 秒停，不看有沒有進度；輸出只用 dataless flag 計數，下載到一半的檔與完全沒下載的檔看起來一樣。2026-12-18 一個 391 MB 的僅線上檔讀到 300 秒被停、輸出 `downloaded=0`；之後用 `DROPBOX_FIX_READ_WAIT=540` 再跑一次，跑到一半被使用者中斷，這時量到它在本機已配置約四分之一的區塊（是不是等於已下載的量，沒有量過）。
- 未驗證（#57）：讀取期間區塊數會不會逐步增加，以及區塊數 × 512 是不是等於已下載的量。2026-12-18 只在沒有讀取時量過那個檔：早上第二次執行被中斷之後約 88 MiB，14:09 約 216 MiB，之後 20 秒沒有變；那個檔同時帶 `compressed` flag。區塊數不增加時，讀取和以前一樣在 `DROPBOX_FIX_READ_WAIT` 秒停。像這次只有一個檔時，讀到一半停下的檔同一次執行不會再讀（同一輪有別的檔變成本機的，就會再跑一輪），追蹤在 #58。
- 測試（verify 第 1 輪）：補上停不下來的讀取（用 `BASH_ENV` 讓 TERM 與 KILL 都停不掉）、`stat` 很慢而且沒有成長、兩個上限同時過了、`%b` 不是整數、`DROPBOX_FIX_READ_MAX` 的前導零與空值；「先成長、後停滯」改成檢查停止行的秒數，讀取上限的測試改成檢查秒數範圍，部分下載的測試比對完整的 stdout。

## 0.10.2 — 2026-12-17

`dropbox-use` 在每次下載之前（要先徵求同意的在問之前）、交給 Finder 之前，以及 `download` 連續快速失敗之後，先看 Dropbox 的 File Provider domain 有沒有啟動成功（#49）。腳本沒有改：用的是既有的 `probe`。

- 〈行為界線〉：`dropbox-fix.sh probe` 進「直接做」（唯讀）。
- Step 2 新增〈先看 Dropbox 的 domain〉：在三個時刻跑 `probe`（封閉列舉）：每次要跑 `download` 或 `download-via-terminal` 之前（要先徵求同意的在問之前，沿用已有同意的在跑之前）、每次要交給使用者在 Finder 下載之前、Claude 自己跑的 `download` 印出 `stopped=fast_failures` 之後。照 `domain_state` 的三列封閉列舉處理：`startup_failed` 停下，不問下載、不開 Terminal、不請使用者到 Finder，改用 `dropbox-fix`；`alive` 與其他值（`no_process`、`absent`、`unknown`、沒有印）繼續原本要做的那一步，其他值先照實告訴使用者。有印 `domain_state=` 就照它，不看結束碼。
- Terminal 的結果仍有僅線上的檔時，不論有沒有 `stopped=` 行，跑第二次或交給 Finder 之前都先跑 `probe`；`startup_failed` 時不跑第二次、不交給 Finder。停下之前跑過的 Terminal 次數照算。
- 之前的行為（照舊的 skill 文字）：`materialize_policy` 是 `off` 或 `default`、而 domain 啟動失敗時，第一次 Terminal 的結果是結束碼 0 或 2、仍有僅線上的檔時，skill 會再開第二次（每次可能先停 180 秒）；第二次之後仍有僅線上的檔，才請使用者到 Finder；policy 是 `on` 或 `unknown` 時則是在三次快速失敗後請使用者看 Dropbox 本身。
- 只有 `startup_failed` 會停下，因為只有它量到過：`probe` 量到 `startup_failed`（`sqlite_locked`）一次（macOS 27.4、Dropbox 284.3.5251，2026-12-17），同一時間另一個 session 回報經 Terminal 讀兩個檔都在約 1 秒內失敗，重啟 `fileproviderd` 後回到 `alive`。停下並轉到 `dropbox-fix` 的流程沒有實際跑過；這時 Finder 能不能下載、其他值之下下載會不會失敗，未驗證。

## 0.10.1 — 2026-12-16

只改說明，行為不變（#46）。`dropbox-run` 沒有改，`dropbox-run.pin` 仍指定 0.10.0 的執行檔，裝過的人不必重裝。

- README 與 `dropbox-use` 的〈驗證到哪裡〉補上 0.10.0 發佈之後在真的 Terminal 與 Dropbox 上的結果（macOS 27.3、Dropbox 284.3.5233，2026-12-16）：經 `install-tool` 安裝的工具下載完一個約 47 KB 的僅線上檔（讀 200 秒、沒有停頓）；開始讀之前的取消成功。讀取途中取消或中斷仍未驗證。
- README 開頭的狀態不再寫 `dropbox-run` 這一版還沒實跑。

## 0.10.0 — 2026-12-16

Terminal 路線的檢查、鎖與計時改由 Swift 小工具 `dropbox-run` 做，bash 只負責串接（#36）。0.9.0 沒有單獨發佈，與這一版一起合併。這一版也包含 0.8.2 的 hook 改動（只提醒、不擋，#37）。

### dropbox-run（新）

- repo 根目錄的 Swift package（`Package.swift`、`Sources/DropboxRunCore`、`Sources/dropbox-run`），只用 Darwin。子命令 `launch`、`run`、`result`、`cancel`、`pace`，由 `dropbox-fix.sh` 呼叫。
- 資料夾檢查：家目錄解析成實體路徑一次，從 `/` 起逐層以描述元開啟（`O_NOFOLLOW`），用描述元檢查擁有者、權限與 ACL 之後才開或建立下一層。ACL 以 `acl_get_fd_np` 逐項讀種類：路上只接受 deny 項目，`runs` 與執行目錄不能有任何項目；讀不到就不通過。
- 鎖改成一般檔 `runs/lock` 上的 `flock`：runner 啟動的 `download` 與每個讀取繼承同一個描述元，最後一個結束時由系統釋放；讀取還活著時不放，runner 被強制結束也不會留下鎖。0.9.0 的手動清鎖步驟拿掉。
- runner：先佔住 `claim` 再寫 `pid`；交接檔嚴格檢查（`path` 剛好一個非空路徑、`pause` 剛好一行）；拒絕原因寫得進 `output` 才公布結束碼；`download` 在自己的 process group 裡跑，標準輸入、輸出、錯誤都不接視窗，視窗的 Ctrl-C、關窗訊號由 runner 轉給它。
- 計時紀錄 `runs/last-read` 改成一行 `mac-dropbox-pace 1 <開機 uuid> <單調時鐘奈秒> <pending|done>`，以暫存檔加 `renameat` 寫入；每個讀取前記 `pending`、讀完記 `done`，停不下來的讀取留 `pending`；另一次開機、`pending`、格式不對都等滿停頓。不用系統時鐘。直接跑的 `download` 不碰這個紀錄、也不讀時鐘。
- `result`：在 Swift 裡解析，不在執行目錄以外寫暫存檔。
- `launch`：INT、TERM、HUP 從頭擋住，在固定的檢查點處理；寫入都檢查，不受 SIGPIPE 中斷。

### dropbox-run 修正

- verify 第 1 輪之後的修正：claim 與刪除執行目錄都在執行目錄本身的 `flock` 底下做，runner 只在標記檔還在時佔住（取消與 runner 不會再留下查不到的目錄）；家目錄路徑照位元組 `/` 切（名稱以組合字元開頭時不會少查一層）；新建資料夾不受 umask 影響，一律 0700；關閉的標準描述元先補上唯讀的 `/dev/null`；launch 把被忽略的訊號設回預設，child 結束或被停掉之後再看一次訊號；腳本送不進 `osascript` 算交接失敗；鎖以描述元 9 交給下載（下載腳本用的是 3），每一個 spawn 設定都檢查；啟動失敗的拒絕原因寫得進去才公布；查不到（不是「不存在」）的檔一律不當成不存在；`result` 的輸出與訊息沒有大小上限，空的輸出不補換行。
- 已安裝的 `dropbox-run` 的信任等同 plugin 本身的腳本，兩者都不逐層檢查所在的資料夾（維護者 2026-12-06 決定）。
- 複製已安裝的 `dropbox-run` 時最多讀 64 MiB 加 1 位元組、20 秒讀不完就停，超過上限就拒絕並刪掉複本（自動安全審查的 MEDIUM：路徑換成 FIFO 會卡住、換成很大的檔會寫滿磁碟）。
- verify 第 2 輪之後的修正：
  - 已安裝工具的核對複本改放安裝檔旁邊（`~/.local/share/mac-dropbox/tool.XXXXXX`），不放 `$TMPDIR`。工具已安裝但複本準備不了（第 3 輪起六種：建不了資料夾、資料夾做不成只屬於使用者、安裝檔讀不進複本、複本的大小讀不到、SHA-256 算不出來、複本設不成可執行）是結束碼 1，stderr 寫明不是 `install-tool` 也不是 Finder 的情況；結束碼 10 的訊息都指出下一步。
  - 取不到執行目錄的鎖（不是被訊號打斷）就不做鎖底下的事：`terminal-cancel` 結束碼 1，runner 結束碼 8，launch 與 `terminal-result` 印警告並留下執行目錄。
  - launch 在第一次查鎖、`bash -n` 結束、掃描結束、啟動 `osascript` 前後與錯誤分支都先處理等待中的訊號。（這一輪的包裝層訊號轉送在第 3 輪改成 exec，見下。）
  - 送腳本給 `osascript` 之前，先關掉自己這一端的讀端。
  - 刪除執行目錄之前先全部看過：有不認得的名稱、型別不對（該是一般檔卻是捷徑）、查不到、帶著不可刪的旗標，就什麼都不刪。
  - `terminal-result` 每次查找分成找到、不存在、查不到三種，查不到時結束碼 1 並留下執行目錄；`exit_code` 不限位數，pid 另外解析；結果一段一段寫出，不再多留一份。
  - `dropbox-run` 一開始就把自己的 umask 設成 077：`umask 0700` 下新建的資料夾、`umask 0200` 下新建的鎖檔之後都還開得了。
  - `install-tool` 以 `rename(2)` 換上新檔（經 `/usr/bin/osascript`），不用 `mv`；下載到一半被中斷也不留暫存檔。
  - 停頓中被 INT、TERM 或 HUP（關掉 Terminal 視窗）打斷一律是結束碼 1（原本可能是 130、143，HUP 是 129）；不在停頓中仍是 128 加訊號編號；runner 啟動的下載在停頓是 0 時也會問一次 `pace wait`。
  - 掃描在自己的 process group 裡跑，launch 被中斷或掃描輸出過多時整組停掉，不留掃描啟動的子程序。
  - `runs/last-read` 是 FIFO 這類可以移除的東西時移除它、下次等滿停頓；是資料夾時仍然停下。
- verify 第 3 輪之後的修正：
  - 包裝不再留下來轉送訊號，改成 `exec` 直接變成工具：送給包裝的訊號就是送給工具，結束碼就是工具的。變成工具之前收到訊號時不啟動工具、清掉核對複本。核對複本由工具自己在結束時刪（只刪自己執行檔所在、名稱以 `tool.` 開頭、屬於本人的那個資料夾）；工具被強制結束時資料夾會留著。
  - `terminal-result`、`terminal-cancel` 也把被忽略的 INT、TERM、HUP 設回預設並擋住：`terminal-result` 等待時每 100 毫秒看一次，收到就以 128 加訊號編號結束；`terminal-cancel` 整段做完。
  - launch：建立執行目錄之後到叫 Terminal 之前的每一個出口都先看等待中的訊號；`osascript` 啟動之後、送腳本之前再看一次，有訊號就停掉它、移除執行目錄。取不到執行目錄的鎖時，訊息明講鎖取不到、執行目錄原樣留著，並印 run id。
  - `osascript` 用 `/usr/bin/osascript`、`shasum` 用 `/usr/bin/shasum`，不經 `PATH`；測試用 `DROPBOX_FIX_OSASCRIPT`（絕對路徑才採用）換成替身。
  - 刪除執行目錄：`runs` 資料夾帶不可刪旗標時也什麼都不刪；結果的三個檔（`messages`、`output`、`exit_code`）排在其他項目之後才刪，之前失敗時結果、`claim`、標記檔都留著，可以再讀；先刪標記檔再刪 `claim`，不再有「把 `claim` 放回去」這一步。
  - `terminal-result`：三個檔在執行目錄的鎖裡一次讀完（兩個同時讀同一個 run 時，不會有一個印出沒有訊息的成功結果）；`claim` 查不到時結束碼 1；runner 已不在時再查一次 `exit_code`，有就當成已完成，不報 `interrupted=yes`；`exit_code` 的讀取沒有長度上限；`stopped=` 的值以位元組和四個已知原因比對，不解碼。
  - 掃描的輸出超過 4096 位元組就立刻整組停掉、結束碼 1，結束後的讀取也受同一個上限。
  - runner 佔住執行之後 `pid` 寫不進去時，照拒絕處理（結束碼 8，原因寫得進去就公布），不再留下永遠是「已開始」的執行。
  - 核對複本的資料夾去掉所有 ACL（從安裝資料夾繼承來的項目可能讓別的帳號在核對之後換檔）、必須是本人的而且是空的，複本以 noclobber 建立；讀安裝檔的背景程序在包裝結束時會被停掉，逾時後不再無上限地等它；複本的大小或 SHA-256 取不到是結束碼 1，量到太大或對不上才是結束碼 10。
  - `install-tool`：`curl` 在背景跑、加上 300 秒上限，包裝收到訊號立刻結束並停掉它；家目錄路徑含換行時不安裝；下載檔的 SHA-256 取不到時明講。
  - `terminal-result` 對 `exit_code` 與 `claim` 的查看也放進執行目錄的鎖裡，查完再確認執行目錄還在：另一個 `terminal-result` 或 `terminal-cancel` 正在移除同一個 run 時，這一個等它做完，然後結束碼 1、不印任何結果，不會把刪到一半的執行報成還沒跑完。
  - `terminal-result`、`terminal-cancel` 沒有核對過的工具時（結束碼 10），stderr 不再說改走 Finder：那次執行可能還會開始或正在讀檔，訊息改成不要在 Finder 下載同一批檔，結尾是「跑 `install-tool` 再問一次」或「回報這段訊息」。`download-via-terminal` 的訊息不變。
  - 文件不再把權限 777 的安裝資料夾寫成受保護：安裝資料夾與 plugin 同等信任，別的帳號寫得進去時不在防護範圍。
- verify 第 4 輪之後的修正：
  - `terminal-result` 與 `terminal-cancel` 取執行目錄的鎖改成每 50 毫秒試一次、中間看訊號、最多 10 秒：逾時回 1（stderr 說稍後再問一次），被中斷回 128 加訊號編號。`terminal-cancel` 在取鎖前、等鎖時、拿到鎖後都先看訊號，被中斷就什麼都不改。
  - `terminal-result` 在鎖內一次看 `exit_code`、`claim`、`pid` 與執行目錄；runner 已不在時先在鎖內再看一次才報 `interrupted=yes`（結果已公布就報完成，執行目錄不在就回 1）。已經跑完的執行 `claim` 讀不到時也回 1。
  - 只剩 runner 的 `claim`、沒有 `pid` 也沒有 `exit_code` 的執行不算進行中：`terminal-result` 回 1 並說沒有東西在跑它，`terminal-cancel` 在鎖內把殘留清掉並回 1（說清掉了或清不掉）。原本這種執行會一直被報成「已開始」，也取消不了。
  - `dropbox-run` 從第一行就擋住 INT、TERM、HUP；`find_tool` 建新的核對複本資料夾之前，刪掉屬於本人、超過一天的 `tool.*` 資料夾。exec 之後、執行檔載入完成之前收到的訊號仍會留下複本。
  - 啟動背景的 `head`（讀安裝檔）與 `curl` 時收到的訊號，等 pid 記下來之後才處理，包裝結束時一定停得掉它們。
  - 掃描的 leader 已經結束、它啟動的程序還在時被中斷，launcher 也會結束那一組。
  - 設了 `DROPBOX_FIX_TOOL` 時包裝不把 `DROPBOX_FIX_TOOL_COPY_DIR` 傳給工具；工具不把名為 `tool.x` 的捷徑當成自己的複本資料夾。
  - launcher 被中斷時，執行目錄真的移除了才說「the run was removed」，否則說沒有叫 Terminal、執行目錄移除不了。
  - 「no such file or folder」訊息裡的路徑，控制字元換成 `?`。
- verify 第 5 輪之後的修正：
  - 取執行目錄的鎖：拿到鎖之後、做事之前再看一次訊號，有就放掉鎖、什麼都不做（訊號剛好在鎖放開前到也不會漏掉）；10 秒上限改用單調時鐘量。`terminal-result` 印結果之前再看一次訊號。結果印出來之後、等移除用的鎖時被中斷，結束碼仍是 0，執行目錄留著可以再讀。
  - `terminal-result`：`pid` 的內容也在鎖內讀；runner 佔住的執行在回報「還沒跑完」之前一律在鎖內再看一次。鎖逾時的訊息以 `; ask again` 結尾。秒數只算等結果的時間，等鎖另外算。
  - runner 寫不了 `pid` 時在執行目錄的鎖內就地處理：寫得出結果就公布結束碼 8，寫不出就把 `claim` 拿掉，那次執行可以照常取消。
  - 清掉舊的核對複本資料夾移到工具通過核對之後；結束碼 10 或 1 的那次呼叫不刪自己複本以外的東西；安裝資料夾是捷徑時也清得到。
  - 直接 `download` 的讀取啟動時收到的訊號，等 pid 記下來才處理。
  - `pace` 子命令不擋訊號，收到就結束。
  - 路徑檢查的每一種訊息（不存在、捷徑、進不去、不在 Dropbox 裡）都把路徑的控制字元換成 `?`。
  - launcher 在沒有僅線上檔（`online_only=0`）的那條路上被中斷時，也照實說執行目錄有沒有移除。
  - `DROPBOX_FIX_TOOL_COPY_DIR` 結尾有斜線時，工具不把它當成自己的複本資料夾。
- verify 第 6 輪之後的修正：
  - `terminal-result` 要印結果時先等標準輸出寫得進去，每 100 毫秒看一次訊號：輸出接到塞滿而沒人讀的管線時，收到訊號會以 128 加訊號編號結束，不印任何東西，執行目錄不動。
  - runner 寫不了 `pid`、拒絕的結果也寫不出時，只收回這次自己建的 `output`、`messages`，原本就在的檔不動。
  - `terminal-result` 判斷 runner 還在不在，用的是第二次鎖內查看讀到的程序編號。
  - 執行目錄的路徑含反斜線時不交給 Terminal（結束碼 1，說明家目錄的路徑含反斜線）：Terminal 用使用者自己的 shell 跑那一行，有些 shell 對引號裡的反斜線解讀不同。
  - 取執行目錄的鎖：等過之後、超過時間上限才拿到的鎖會放掉，當成還被佔著。
  - 路徑檢查的訊息改用 `printf` 寫，開了 `xpg_echo` 時名稱裡的反斜線加 n 不會變成換行。
- verify 第 7 輪之後的修正（第 6 輪的三項改寫）：
  - `terminal-result` 印結果時讓訊號以預設動作生效，取代「先等標準輸出寫得進去」：已經在等的訊號會在第一個位元組之前結束它，印到一半被中斷也立刻結束；執行目錄要全部印完才移除，所以都能再讀。
  - `interrupted=yes` 的判定改成先確認 runner 不在、再到鎖內看一次結果：正常跑完的執行不會被報成中斷。
  - 家目錄路徑的檢查移到掃描之後、真的要交給 Terminal 之前，沒有東西要下載時照樣回 `online_only=0`；除了反斜線，驚嘆號與控制字元也不交。
  - runner 的程序編號直接建成新檔，不經過暫存檔，原本就在的檔（含 `.tmp`）都不動。還沒開始下載就開不了 `output`、`messages`，或拒絕的原因寫不出去時，把自己的檔、`pid` 與 `claim` 收回，那次執行可以照常取消。
  - 取執行目錄的鎖：訊號比時間上限先看，被中斷不會被報成鎖還被佔著。
  - 腳本開頭關掉 `xpg_echo`，下載的進度也不會被檔名拆成兩行；讀輸出的那一端關了時，摘要寫不出去是結束碼 1，不是被 SIGPIPE 結束。
- verify 第 8 輪之後的修正：
  - runner 把執行還回去之後，同時在讀的 `terminal-result` 照第二次查看的結果回報「還沒開始」，不報成中斷。
  - 「runner 不在了」的說明也在訊號生效時才寫，stderr 塞滿時中斷得了；狀態寫不出去時說明原因。
  - runner 的拒絕在執行目錄的鎖內直接建新檔，原本就在的 `exit_code.tmp` 不動。runner 建了 `pid` 還沒寫就被強制結束時，留下的空檔不算程序編號，`terminal-cancel` 清得掉。
  - 空的 `exit_code` 同樣當成沒有；結果或狀態寫不出去的說明也在訊號生效時才寫。
  - 家目錄路徑含反斜線時，核對複本的 SHA-256 不會被誤判成取不到。
  - 已知限制（不再修）：下載途中磁碟滿了而 `exit_code` 寫不出去；讀 stderr 的那一端在下載途中關了；執行被丟下之後，它的程序編號剛好被另一個帳號的程序重用時，`terminal-result` 仍說還沒跑完，不說中斷。
- Swift tools 版本是 6.0；測試名稱不用反引號識別字。

### Scripts

- `download-via-terminal`、`terminal-result`、`terminal-cancel`：找得到核對過的 `dropbox-run` 才做，否則結束碼 10。來源只有 `DROPBOX_FIX_TOOL`，或 `plugin/data/dropbox-run.pin`（發版時寫入）加上 SHA-256 對得上的已安裝檔。
- `install-tool`（新）：下載 pin 指定版本的 Release 檔，SHA-256 對上才安裝；目的地是資料夾等非一般檔時不裝。
- 已安裝的 `dropbox-run` 不在原地執行：讀一次複製到 `mktemp -d` 的私有資料夾，對複本算 SHA-256、對上才執行複本，結束時刪掉（自動安全審查的 MEDIUM：原本算完雜湊後照路徑執行，路上的資料夾若別的帳號寫得進去，可以在中間換檔）。包裝以 `exec` 直接變成工具；`DROPBOX_FIX_TOOL` 必須是絕對路徑。
- `preflight`（新，內部）：`dropbox-run launch` 在執行目錄裡用它做掃描與空間檢查。
- 刪掉 bash 版的 runner、AppleScript、ACL 解析、權限檢查、鎖、執行目錄處理、結果解析與 `last-read` 處理。

### Hook

- 工作目錄與工具呼叫的兩則提醒（0.8.2 加的）裡，`materialize_policy` 是 `off` 或 `default` 的那一句，從「照 skill 請使用者下載」改成「這個程序自己下載不了，照 skill 經 Terminal.app 下載（`download-via-terminal`），不行時才請使用者在 Finder 下載」，與 `dropbox-use` 一致。hook 仍然只附提醒，不擋也不核准任何指令。

### Skill

- `dropbox-use`：〈只說明步驟，由使用者自己做〉剩兩件（拿掉清鎖）；`install-tool` 進「先問」；結束碼 9 改成「另一個下載或它的讀取還在，系統會釋放鎖」；結束碼 1 分成有沒有印 `run_id=`；新增結束碼 10 與退回 Finder 的第 5 種情況；驗證表補上 2026-12-06 的實跑。verify 第 2 輪：`download-via-terminal` 的結束碼表多一列「結束碼 1、沒有 `run_id=`、stderr 說工具已安裝但準備不了」，處置是停下回報，不問安裝、不走 Finder（`terminal-result`、`terminal-cancel` 相同）；`interrupted=yes` 重新量測時先照 Step 2 看 `scan_errors=`；`exit_code=1` 的說明加上停頓中被中斷（關視窗或 Ctrl-C）；驗證表多一列這一輪的修正與沒測到的部分。verify 第 3 輪：`terminal-result` 與 `terminal-cancel` 各有一張封閉的結束碼表（0、1、10、64、被中斷），其中結束碼 10（run id 發出之後工具不見了）不是 Finder 的情況；`terminal-result`、`terminal-cancel` 的結束碼 10 依 stderr 的結尾分兩種（跑 `install-tool` 再問一次／回報）；`download-via-terminal` 的表補上被中斷的一列，結束碼 10 分成「stderr 只說改走 Finder」（沒有指定工具，或 `DROPBOX_FIX_TOOL` 被設成不能用的值）與「stderr 說要跑 `install-tool`」兩種，退回 Finder 的第 5 種跟著改；說明清理沒做完時什麼情況可以再讀；複本準備不了從四種改成六種。verify 第 4 輪：直接 `download` 的表補上停頓中被打斷、讀取中被中斷、用法錯誤與其他結束碼；`local-status` 補上 64 與其他結束碼；`download-via-terminal` 補上其他結束碼（例如掃描被外力結束的 137）；`terminal-result`、`terminal-cancel` 的結束碼 1 分出「鎖被佔住，稍後再問」與「殘留的執行」兩列；`interrupted=yes` 優先於繼續等；`install-tool` 寫明 300 秒上限與家目錄路徑含換行。verify 第 5 輪：`terminal-result`、`terminal-cancel` 各加一列「其他結束碼」（結果不明，不假設沒改、不走 Finder，用 `terminal-result` 再讀一次）；`terminal-cancel` 被中斷分成「stderr 說什麼都沒改」與「沒有這句、結果不明」兩列；殘留的執行在兩張表都寫出清掉了與清不掉兩種下一步；結束碼 10 之後使用者不同意安裝或安裝失敗就停下、不走 Finder；寫明秒數與等鎖的 10 秒怎麼疊加。verify 第 6 輪：復原步驟有收尾（`terminal-result` 的其他結束碼只再讀一次，第二次仍不在表上就停下回報；`terminal-cancel` 之後讀到 `cancelled=yes` 視為已取消、重新量測）；殘留的執行在兩張表用同一句下一步，並寫出兩種原因；直接 `download` 補上摘要寫不出去的結束碼 1 與下載完又變回僅線上；取鎖的時間寫成每次最多 10 秒、不帶秒數時最多三次；launcher 的結束碼 1 涵蓋家目錄路徑含反斜線；驗證表改成只有「準備複本失敗」的結束碼 1 不刪自己複本以外的東西。

### 實測範圍

- 只在測試裡驗過：`tests/test_local.sh` 996 項（含讀取還活著時第二個下載被拒、讀完才放行，與 Ctrl-C 傳到下載）、`tests/test_skill_use.sh` 292 項、`swift test` 36 項。
- verify 第 2 到 8 輪的修正都只在測試裡用替身驗過。只有 `swift test` 的：取不到執行目錄的鎖就什麼都不做、查不到不當成不存在（含 `claim`）、腳本送不進 `osascript` 算失敗、拿到鎖時訊號已經在等、或已經超過時間上限，就不做鎖底下的事。用 bash 的 DEBUG trap 在腳本的那一行前面插入動作驗的，不是真的時序：包裝在啟動工具前收到訊號、安裝目的地在檢查之後才變成資料夾、安裝檔在檢查之後才變成 FIFO、背景的讀取（安裝檔的、直接 `download` 的）與 `curl` 的 pid 記下來之前收到訊號。「PATH 上的 `osascript` 不會被執行」與「複本的大小或 SHA-256 取不到是結束碼 1」是在禁止執行 `/usr/bin/osascript`、`/usr/bin/stat`、`/usr/bin/shasum` 的 sandbox 底下驗的。沒涵蓋：工具被強制結束（KILL），或 exec 之後、執行檔載入完成之前收到訊號時，`tool.XXXXXX` 留在安裝資料夾（超過一天後由下一次通過核對的執行清掉，這個清理有測；工具「第一行就擋住訊號」做不出確定的時序來測）；`terminal-result` 回報「還沒跑完」之前 run 才被另一個讀取移除、或 runner 才結束的時序（程式會在鎖內再看一次，並用那一次讀到的程序編號判斷）；「掃描的 leader 已結束」的測試證明的是訊號在等、leader 已結束還沒被收割時不留下子程序，它分不出是 launcher 的哪一個分支做的；包裝（bash）啟動時 INT 就被忽略的話，`install-tool` 與啟動工具之前的 INT 接不到，這是 bash 的限制；已經跑完的 run 的 `claim` 讀不到時回 1；launch 各個檢查點的訊號處理只測了「一開始就有訊號在等、鎖又被別人持有」一種；取不到執行目錄的鎖時 launch 印的訊息；視窗裡的程式剛公布結果就結束、`terminal-result` 剛好在兩次查看之間的情況；刪結果檔途中失敗。「讀取留下來仍持有鎖」的測試等 pid 寫完整、確認 process group 的列舉看得到讀取、其他持有者都結束而讀取還在，才測拒絕與放行。
- hook 的判斷與提醒文字只在測試裡驗過（`tests/test_hooks.sh` 199 項）。兩則提醒改過的文字沒有在真的 Claude Code 重跑。
- bash 版的 `download-via-terminal` 實跑一次（macOS 27.3、Dropbox 282.3.8974，2026-12-06，停頓 10 秒）：約 150 KB 的僅線上檔讀了 154 秒，`exit_code=0`，`fileproviderd` 的 pid 沒變。`dropbox-run` 版實跑一次（macOS 27.3、Dropbox 284.3.5233，2026-12-16，本機編譯、未簽章、以 `DROPBOX_FIX_TOOL` 指定）：一個約 190 KB 的僅線上檔，先停 180 秒再讀 117 秒，`exit_code=0`，之後 `online_only=0`、內容讀得到，`fileproviderd` 的 pid 沒變，執行目錄清掉了。經 pin 安裝的工具、取消、中斷在真的 Terminal 上未驗證。
- 隨這一版發佈的 `dropbox-run`（arm64 與 x86_64，Developer ID 簽章並經 Apple 公證）附在 GitHub Release `v0.10.0`，`plugin/data/dropbox-run.pin` 指定它的版本與 SHA-256；`tests/test_local.sh` 用這個檔跑過一次，996 項全過。

## 0.9.0 — 2026-12-05

`materialize_policy` 是 `off` 或 `default` 時，由 Claude 經 Terminal.app 下載，不再一律請使用者在 Finder 點（#33）。

### Scripts

- `download-via-terminal PATH`：路徑與空間照 `download` 檢查（結束碼 1、4，沒有僅線上的檔就不開 Terminal），在 `~/.local/state/mac-dropbox/runs/` 建一個以 8 個英數字為名的執行目錄，用 `osascript` 叫 Terminal.app 開新視窗跑同一個 `download`，等 Terminal 接下指令（最多 `DROPBOX_FIX_OSA_WAIT` 秒，預設 60）就返回並印 `run_id=`。AppleScript 是固定文字，路徑只以參數傳入、用 `quoted form of` 引號化；Dropbox 路徑由 runner 從檔案讀，檔名不進 AppleScript、不進視窗裡的指令。`osascript` 失敗時先把這次執行標成取消，成功就結束碼 6、不印 `run_id=`；逾時或狀態不明時結束碼 6 並印 `run_id=`；等待途中被中斷時，還沒開始的執行會被取消，否則印出 `run_id=`。
- 契約：交給 Terminal 的東西與執行寫出的所有檔案（下載清單、進度、結果、停止原因）都只放在它自己建立的執行目錄裡；`runs` 資料夾與執行目錄都必須是使用者自己的、權限剛好 700、沒有任何 ACL（讀不到也算有）；從 `/` 往下逐層檢查，上一層通過才看或建立下一層；擁有者以 UID 比對；ACL 每一行都要讀得懂，只收回權限的 deny 項目放行（維護者 2026-12-06 決定，`runs` 與執行目錄仍不能有任何 ACL）；從家目錄到 `runs` 的每一層都不可以是捷徑；用的是 `cd -P` 解析出的實體路徑，交給 Terminal 的也是它；從 `/` 到 `runs` 的每一層都必須屬於你或 root、group 與 others 不能寫（有 sticky bit 的除外）、沒有允許任何權限的 ACL 項目。只拒絕不允許：macOS 的家目錄常帶 `group:everyone deny delete`（是否帶依設定而定），這種只收回權限的項目不擋。否則結束碼 1，既有資料夾的權限不改。只防別的帳號，同帳號的程序視為可信。交給 runner 的 `path`、`pause`、標記檔，以及 `dropbox-fix.sh` 與 `iopolicy.js` 的複本是唯讀（400），`runner.sh` 是 500；`dropbox-fix.sh` 的複本通不過 `bash -n` 時不開 Terminal（結束碼 1）。
- 一次一個 Terminal 下載：runner 以資料夾 `runs/lock`（記著 pid 與 run id）取得鎖，結束後、公布結果之前移除；另一個在跑時 `download-via-terminal` 結束碼 9（建立執行目錄前與叫 Terminal 前各查一次）、runner 記成 `exit_code=9`。殘留的鎖（runner 已經不在）不自動清除：結束碼 9，stderr 寫出確認與刪除的步驟，由使用者自己清。
- runner：先確認執行目錄符合契約，不符合就什麼都不寫；再建立指向 `runner` 的 `claim` 並讀回確認（`claim` 已存在、或不是符號連結就什麼都不做），取鎖，確認 `path` 剛好一個路徑、`pause` 剛好一個數字，不符合就記成 8。`download` 的工作清單放在執行目錄的 `work`，標準輸出寫進 `output`、進度訊息寫進 `messages`，結束碼寫成功才發布。`runs/last-read` 在開始讀前寫 `pending`、每次讀完寫時間；下一次執行只有在紀錄是不在未來的數字時才照它算，否則等滿停頓秒數；紀錄寫不進去就移除舊紀錄，移除不了就停下（結束碼 1）。
- `terminal-result RUN_ID [SECONDS]`：run id 要是 8 個英數字（否則 64）；找 run 時不建立也不修改任何資料夾；`runs` 或執行目錄不符合契約、沒有標記檔時結束碼 1，不刪任何東西。最多等 SECONDS 秒（給了就要 1 到 5 位數字），等待途中目錄被刪就結束碼 1。還沒跑完印 `started=`、`finished=no`，runner 已經不在時另印 `interrupted=yes`。跑完時先讀完輸出與訊息（不是一般檔或讀不到就結束碼 1），再印 `started=yes`、`finished=yes`、`exit_code=`、`stopped=`（`output` 有這一行時；不是已知原因或空值印 `unknown`）、`--- download output ---` 與輸出、`--- download messages ---` 與進度訊息，寫出成功才刪掉它自己寫的檔再 `rmdir`。
- `terminal-cancel RUN_ID`（新）：建立指向 `cancel` 的 `claim` 並讀回確認，刪掉其他檔、再刪 `claim`、再刪標記檔，印 `cancelled=yes`；有東西刪不掉時保留標記檔與 `claim`。runner 已佔住時印 `cancelled=no`、`started=yes`；`claim` 不是符號連結時不動它，結束碼 1。
- `download`：一次只讀一個檔，檔與檔之間停 `DROPBOX_FIX_PAUSE` 秒（預設 0；經 Terminal 時預設 180；前導零照十進位）。讀檔前記下 `fileproviderd` 的 pid，每讀完一個、每停完一次都比對，變了就停，印 `stopped=fileproviderd_restarted`；讀取停不下來也停，印 `stopped=read_not_stopped`；兩者都是結束碼 2，優先於 `stopped=timeouts`、`stopped=fast_failures`。讀取程序的輸出導到 `/dev/null`，停不掉的讀取不佔用呼叫端的管線。工作清單或結果寫不進去、讀不完整時不印摘要、結束碼 1。`DROPBOX_FIX_PAUSE` 不是 1 到 5 位數字時是用法錯誤。
- `local-status`、`download`、`download-via-terminal`：路徑解析不再經過命令替換，名稱結尾的換行不會被吃掉；相對路徑單獨一個 `-` 當成資料夾，不當成上一個目錄。掃描時列檔失敗（`find` 非零或印出任何訊息，整段算一個錯誤）、排序失敗、清單寫不進去或讀不完整、或檔案的 flags 讀不到（每個檔算一個），`local-status` 多印 `scan_errors=`，`download` 與 `download-via-terminal` 不讀、不開 Terminal，結束碼 7。

### Skill

- `dropbox-use`：`off`／`default` 時先問（另外說明桌面會開一個 Terminal 視窗、檔名寫在輸出檔不顯示在視窗、一次一個檔且檔與檔之間停 180 秒），再用 `download-via-terminal` 與 `terminal-result`。跑完之後照一張有順序的表處理：`stopped=fileproviderd_restarted`、`stopped=read_not_stopped`、`stopped=unknown` 先停下，不跑第二次、不交給 Finder；結束碼 1、4、7、8、9 停下；5 交給 Finder；0 或 2 才重新量，第一次之後仍有僅線上的檔就再跑一次，第二次之後才交給 Finder。`stopped=` 只看 `terminal-result` 印的那一行。結束碼 6 但有印 `run_id=` 時先讀那次執行，不再叫一次。等待的上限是對話裡等多久，之後可用同一個 run id 再讀；等待上限用完時不建議同時在 Finder 下載。交給使用者在 Finder 下載只剩四種情況（封閉列舉）：結束碼 6 且沒有 `run_id=`、等過 2 分鐘仍 `started=no` 而且 `terminal-cancel` 印 `cancelled=yes`、`exit_code=5`、第二次之後完整的 `local-status` 仍有僅線上的檔。
- 每次 `local-status` 都先看 `scan_errors=`：有就不把 `online_only=0` 當成不用下載，不進 Step 4；`download` 結束碼 0 之後也要先量。
- 在 Claude 程序裡的 `download` 也帶 `DROPBOX_FIX_PAUSE=180`；它回 5 改走 Terminal 時，重新說明並徵求同意。
- 〈行為界線〉：`terminal-result`、`terminal-cancel` 進「直接做」，`download-via-terminal` 進「先問」，清除殘留的 Terminal 下載鎖進「只說明步驟，由使用者自己做」。

### Hook

- 執行 `dropbox-fix.sh download-via-terminal`、`terminal-result` 或 `terminal-cancel` 算在用 `dropbox-use`。

### 實測範圍

- 經 Terminal.app 下載實測兩次（macOS 27.3、Dropbox 282.3.8974，2026-12-05），都不是用這一版的子命令：`osascript` 叫 Terminal 開的視窗裡 `materialize_policy=on`，Claude Code 開的 tmux 裡是 `off`。第一次在一個視窗連續讀檔：兩個約 7 MB 的檔讀到 300 秒被停、停在約 4 MB；一個約 0.5 MB 的檔讀了 127 秒失敗，之後變成本機的；沒有一個讀取在上限內讀完；18:40 `fileproviderd` 自己結束（#34）。第二次 18:59 到 19:24，一個視窗只讀一個檔、檔與檔之間停 180 秒：剩下的五個檔全部下載完，`fileproviderd` 的 pid 沒變。停頓是不是讀得完的原因，只有這一次，未驗證。
- 只在測試裡驗過：三個子命令與 `download` 的停頓、跨執行的等待與鎖、停止原因的優先順序（`tests/test_local.sh` 372 項，替身 `osascript`、`pgrep`、`find`、`sort`，不開真的 Terminal）；skill 的表、處理順序與退回條件（`tests/test_skill_use.sh` 116 項）；hook（`tests/test_hooks.sh` 147 項）。AppleScript 編譯過；`osascript -` 對含單引號路徑的引號化實測過。讀取停不下來的情況沒有測試（替身做不出殺不掉的程序）。
- 未驗證：三個子命令在真的 Terminal 與 Dropbox 上跑。

## 0.8.2 — 2026-12-07

出現 Dropbox 時給一次提醒，hook 不再擋任何指令（#37）。

### Hook

- **原本的擋下改成提醒。** Bash 指令寫到 Dropbox 資料夾或在裡面執行時，不再拒絕第一次，改附一則提醒（`additionalContext`，不給權限決定），保留原本「為什麼要先量」的說明。提醒跟著工具結果送到，那個指令已經跑過了。
- 提醒涵蓋所有指令（含 `python3`、`Rscript` 讀檔），不限原本的動詞清單；讀 Dropbox 資料夾裡檔案的 Read 也提醒。Bash 與 Read 共用每個 session 一次（記號 `use`）。
- 訊息沒提 Dropbox、但工作目錄在 Dropbox 資料夾裡時，隨訊息附上 `dropbox-use` 的說明；它出現過就不再出工具呼叫的提醒。
- `hooks.json` 多一個 `PreToolUse`（`Read`）：每次 Read 都會啟動 `skill-hint.sh`。
- 邊界：指令裡寫的捷徑，在指令沒有動詞清單裡的字、整份輸入沒有 `dropbox` 字樣、工作目錄也沒有捷徑時認不出。

### 實測範圍

- 已實測（Claude Code 2.1.337、macOS 27.3、`claude -p --plugin-dir`、模型 claude-haiku-5-5，2026-12-07）：三種情境各一次，提醒送到模型，指令與 Read 照常執行。三次讀小檔的任務裡模型都沒有因為提醒載入 `dropbox-use`。另外兩次要它把整個假資料夾備份出去（工作目錄在裡面、外面各一次），第一個動作都是載入 `dropbox-use`；那時只出現過隨訊息的說明，工具呼叫的提醒還沒觸發。
- 其餘只在測試裡驗過：`tests/test_hooks.sh` 194 項。

## 0.8.1 — 2026-12-02

hook 認得的指令寫法（#11）。

### Hook

- 認得：程式名稱寫成引號包住的絕對路徑（`"/bin/cp"`；只有 `"cat"` 這種引號裡的字不算，通常是參數）或前面加反斜線（`\cp`）、Dropbox 路徑後面直接接萬用字元、Dropbox 路徑的大小寫與實際不同（APFS 預設不分大小寫）、用 `sh -c`／`bash -c`／`zsh -c` 執行的 `dropbox-fix.sh`（算已經在用 skill）。
- `skill-hint.sh` 用絕對路徑執行 `/usr/bin/osascript` 與 `/bin/mkdir`，不經過 `PATH`。
- 不改、寫明為邊界：同一行既執行 `dropbox-fix.sh` 又複製時整行放行；參數或訊息文字裡的動詞也算命令位置（收窄會漏掉 `sudo cp`）。

### 實測範圍

- 只在測試裡驗過：`tests/test_hooks.sh` 144 項。

## 0.8.0 — 2026-12-02

### Scripts

- `download` 連續三個讀取都很快失敗（兩秒內，實際約三秒內）、檔案仍是僅線上時就停下，印 `stopped=fast_failures`，stderr 說明是讀取被拒絕、不是逾時，原因沒有判定（#6）。之前會把每個檔都試一遍。

### Skill

- `dropbox-use` Step 3：`stopped=fast_failures` 時不要重跑，先看 `materialize_policy`，再請使用者看 Dropbox 本身（選單列圖示、暫停、重新登入、重開 Dropbox）（#6）。
- 知識庫 `fileprovider-domain-startup-locked` 的確認指令改成 `/usr/bin/log show`：zsh 的 `log` 是內建指令，原本的寫法讀不到任何紀錄（#7）。測試檢查發布的確認指令都不以 shell 內建指令開頭。

### 實測範圍

- 已實測（2026-11-18、Dropbox 281.3.5375，#8）：`fileprovider-domain-startup-locked` 第二次實際發生；`restart-fileproviderd` 子命令實機執行一次，1 秒後出現新的 `fileproviderd`，約 30 秒後 domain 是 alive。同步是否恢復沒有回報。
- 觀察到一次（#6）：沒有設為離線存取的資料夾，2026-11-14 下載後，2026-11-18 量到 148 個檔裡 143 個回到僅線上。
- 只在測試裡驗過：快速失敗就停（`tests/test_local.sh` 133 項）；未驗證：`on` 的程序上真的被拒絕時的行為。

## 0.7.0 — 2026-12-02

plugin 改名為 `mac-dropbox`（#27）：它涵蓋 Mac 上 Dropbox 的兩件事，不同步時的處理與動檔案之前的確認，原本的 `mac-dropbox-fix` 只說出前一件。

### 要你做的

- 移除舊的 `mac-dropbox-fix@mac-helpdesk`，安裝 `mac-dropbox@mac-helpdesk`。
- 把 `~/.config/mac-dropbox-fix/` 搬到 `~/.config/mac-dropbox/`（新資料夾已經存在時要自己合併，見 README）。沒搬之前，腳本在新資料夾沒有 `problems.local.json` 時仍讀舊的；兩邊都有時只讀新的。

### 改了什麼

- skill 名稱不變，全名變成 `mac-dropbox:dropbox-fix`、`mac-dropbox:dropbox-use`；hook 的說明文字用新的全名。
- hook 認 `/mac-dropbox:` 與舊的 `/mac-dropbox-fix:` 兩種 slash 前綴。
- hook 的記號檔放在 plugin 的資料目錄，改名後重新開始：進行中的 session 可能多被提醒一次。

### 實測範圍

- 只在測試裡驗過：`tests/test_hooks.sh` 133 項、`tests/test_kb.sh` 46 項。
- 未驗證：從 marketplace 以新名稱安裝後的行為。

## 0.6.0 — 2026-12-02

#16 留給維護者決定的事（#18）。

### Scripts

- `download` 遇到 `materialize_policy=default` 也一個檔都不讀，結束碼 5（`default` 跟隨系統預設，`man getiopolicy_np` 寫明是 `off`）。policy 的檢查先於空間檢查。

### Skill

- `dropbox-use`：`default` 與 `off` 一樣交給使用者下載；〈只說明步驟，由使用者自己做〉多一列：使用者自己用 App 打開檔案（`open`），Claude 不替使用者跑；Step 0 第 3 個 task 在使用者下載完、量到 `online_only=0` 才標 completed。

### 實測範圍

- 已實測一次（macOS 27.3，2026-12-02）：Terminal.app 新開的視窗裡的 shell，`materialize_policy` 是 `on`。Claude Code 的 shell、launchd 起的程序、一個第三方終端機 App 都是 `off`（2026-12-01）。
- 只在測試裡驗過：`default` 擋下、`off` 而且空間不夠時結束碼 5（`tests/test_local.sh`）。
- 未驗證：`default` 的程序實際讀取的結果；`on` 的程序讀取能不能下載完。

## 0.5.1 — 2026-12-02

hook 的邊角（#21，#17 三輪 verify 留下的項目）。

### Hook

- 提前結束的例外只認 JSON 字串值開頭的 slash 指令（`"/mac-dropbox-fix:`、`"/dropbox-fix`、`"/dropbox-use`）與 `dropbox-fix.sh`（引號與斜線之間可以有空白或 `\n` 這類跳脫，與 `hint.js` 一致）；工作目錄在 `…/skills/dropbox-use` 這類路徑時不再多跑一次 `osascript`。
- 原始 JSON 的 `\f` 也算字邊界。
- 解開捷徑時，`~/Library/CloudStorage` 底下的路徑（不分大小寫）一律不讀捷徑：進了 Dropbox 資料夾之後只做字串上的處理（`..` 往上一層，結果要仍在家目錄底下、在 Dropbox 資料夾裡才算），其他雲端服務的資料夾直接不算。捷徑目標走進 Dropbox 資料夾後又離開家目錄的，不再算數。

### Spec

- requirement「input without the word dropbox starts no second process」改名為「input without a word the mode looks for starts no second process」（bash 模式看的是動詞）。

### 實測範圍

- 只在測試裡驗過：`tests/test_hooks.sh` 131 項。
- 未驗證：說明文字會不會讓模型載入 skill（#23）。

## 0.5.0 — 2026-12-02

在 Claude Code 裡讀不到 Dropbox 的僅線上檔時，量得出原因，也知道接下來怎麼做（#16）。從 Claude Code 的 Bash 工具讀僅線上的檔，會立刻回 `Resource deadlock avoided`，`download` 每個檔約 1 秒就失敗（量過一次）。發出讀取的程序，macOS 的 I/O policy `IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES` 是 `OFF`：讀僅線上的檔不會讓 Dropbox 下載。`OFF` 是系統預設（`man getiopolicy_np`），會從上層程序繼承；Claude Code 的 Bash 工具與 launchd 起的一般程序量到的都是它。哪些程序會是 `ON`、由什麼決定，沒有量到。

### Scripts

- `dropbox-use` 的描述加上「讀 Dropbox 資料夾裡的檔案遇到 Resource deadlock avoided 時也用」。
- 新增 `plugin/scripts/iopolicy.js`：印出這個程序的 policy，`default`、`off`、`on` 或 `unknown`。只讀，不改 policy。
- `local-status` 多印最後一行 `materialize_policy=<值>`。
- `download` 遇到 `materialize_policy=off` 時一個檔都不讀，印出 `materialize_policy=off`，結束碼 5。其他值照原本的流程。

### Skill

- `dropbox-use`：「只讀一兩個檔案時，一般的讀取本來就會讓檔案下載」改成依 `materialize_policy` 分開說：`off` 時讀取立刻失敗（已實測），不是 `off` 時，`man getiopolicy_np` 只寫 ON 會讓這個程序能 materialize dataless 檔（讀取會不會下載完沒有實測）。量到 `off` 時不跑 `download`，請使用者在 Finder「設為離線存取」，下載完再量一次。結束碼表加上 5。

### 試過、沒有採用的做法

- 程序自己把 policy 改成 `on` 再讀：改得成，但讀取卡住約 4 分鐘仍沒下載完，原因沒查出；當天由 App 開檔也慢，可能只是 Dropbox 慢（試過一次）。
- 用 `launchctl submit` 從 launchd 另起一個程序讀：回 `Operation not permitted`（試過一次）。
- 交給 `open`（LaunchServices）由 App 開檔（試過一次）：第一個僅線上檔約 2 分鐘內可讀；第二個在 10 分鐘以上之後那次量測時已下載，中間沒量，是不是 App 開檔觸發的沒有確定。會在使用者的桌面開 App，這一版不用；要不要提供由維護者決定（#18）。

### 實測範圍

macOS 27.3、Dropbox 281.3.5423，2026-12-01。

- 已實測：從 Claude Code 讀僅線上的檔立刻回 `Resource deadlock avoided`，直接讀取在兩個 session 各一次，`download` 每個檔約 1 秒失敗只在第一個 session 量過。更早一次（2026-11-18、Dropbox 281.3.5375）看到的是讀取逾時與讀取錯誤，沒有這個錯誤，也沒量 policy。
- 已實測：Claude Code 的 shell（兩個 session）、launchd 起的程序、由 App 啟動的終端機裡的 shell，policy 都是 `off`。已實測一次：`local-status` 印出 `materialize_policy=off`，`download` 以結束碼 5 結束，檔案仍是僅線上。
- 未驗證：`off` 時在 Finder「設為離線存取」能把檔案下載下來；`on` 時讀取能不能下載完；哪些程序會是 `on`。
- 只在測試裡驗過：`tests/test_local.sh` 119 項、`tests/test_skill_use.sh` 43 項。

## 0.4.0 — 2026-12-02

對話一提到 Dropbox 就讓 Claude 知道這個 plugin 的兩個 skill；讀取類指令與經由捷徑進到 Dropbox 資料夾的路徑也會被認出（#17）。2026-12-01 的實例：Claude 經由一個指向 Dropbox 資料夾的捷徑，用 `cat` 與 `pdftotext` 讀檔，指令裡沒有 `dropbox` 字樣，hook 沒有出聲。

### Hook

- `UserPromptSubmit`：訊息提到 Dropbox、但沒有「卡住、不同步」這一類的詞時，附上一段說明，列出 `dropbox-fix` 與 `dropbox-use` 各自什麼時候用。每個 session 最多一次；使用者已經用 `/mac-dropbox-fix:…` 叫出 skill 時不附。
- `PreToolUse`（Bash）：動詞清單加上讀取的 `cat`、`head`、`tail`、`less`、`more`、`pdftotext`、`pdfinfo`、`textutil`、`unzip`、`shasum`、`md5`；擋下時的說明涵蓋讀取。
- 指令裡的路徑與工作目錄，解開捷徑後落在 Dropbox 資料夾裡也算。只查家目錄底下、指令裡沒寫 `..` 的路徑，最多 32 個，超過 8192 個字元的指令不查；逐段讀捷徑、不查捷徑指向的目標，捷徑目標裡的 `..` 照路徑往上一層（相對捷徑 `../Library/CloudStorage/Dropbox/…` 會被認出），結果離開家目錄、或要經過超過 16 個捷徑就不算：指令還沒被核准，查其他路徑可能掛載網路磁碟、叫醒外接硬碟，或卡在出問題的 File Provider 上。

### Scripts

- `skill-hint.sh` 的粗篩：Bash 那一半改成以整個字比對動詞（bash 內建的 `[[ =~ ]]`），不再要求輸入含 `dropbox`；記號檔的提前結束改成依模式。
- 記號檔多一種 `prime`。

### 實測範圍

macOS 27.3，2026-12-02。

- 已實測：成本。第一步就結束約 5.5 ms；要用 `osascript` 時約 51 ms；被擋過之後約 5.8 ms（各 10 次平均）。
- 只在測試裡驗過：判斷規則與記號檔（`tests/test_hooks.sh`）。
- 未驗證：新的說明文字會不會讓模型載入 skill（沒有用 `claude -p --plugin-dir plugin` 重跑）；從 marketplace 安裝後的行為。

## 0.3.0 — 2026-11-18

plugin 帶兩個 hook，在用得上 skill 的時候告訴 Claude（#9）。裝了很多 skill 的機器上，skill 清單只剩名稱，兩個 skill 幾乎不會自己被載入。

### Hook

- `UserPromptSubmit`：訊息提到 Dropbox，而且有「卡住、不同步」這一類的詞時，隨訊息附上 `mac-dropbox-fix:dropbox-fix` 的說明。
- `PreToolUse`（Bash）：指令用到 `cp`、`mv`、`rsync`、`ditto`、`tar`、`zip`，而且指令或工作目錄指向 Dropbox 資料夾時，這個指令這一次不執行，改把 `mac-dropbox-fix:dropbox-use` 的說明回給 Claude。
- 兩者在每個 session 最多各動作一次；指令重送就照常執行。
- 任何失敗都放行：結束碼一律是 0，每個 hook 的 `timeout` 是 10 秒。
- 指令在執行 plugin 自己的 `dropbox-fix.sh`（直接執行、透過 shell、或先把路徑存進變數再執行），或訊息是 `/mac-dropbox-fix:…` 開頭時，不擋、不附說明。
- 成本：每則訊息與每個 Bash 指令啟動一次腳本，交給 hook 的資料裡沒有 `dropbox` 字樣時約 6 ms 就結束（macOS 27.3 實測）。在 Dropbox 資料夾裡開的 session，每則訊息都會多走 `osascript` 那一步，約 52 ms。
- 記號檔放在 Claude Code 給 plugin 的資料目錄底下的 `hints/`，hook 不會刪它；沒有那個目錄時 hook 什麼都不做。
- 認得的寫法：動詞在命令位置（開頭，或空白、`;`、`&`、`|`、`(`、反引號、引號之後，前面可以有絕對路徑）；Dropbox 路徑後面接 `/`、空白、引號、`;`、`)`、`|`、`&`、`<`、`>`、反引號或結尾。

### Scripts

- 新增 `plugin/scripts/skill-hint.sh`（hook 的入口）與 `plugin/scripts/hint.js`（解讀輸入並判斷）。只比對解碼後的 `prompt`、`tool_input.command`、`cwd`。
- 新增 `plugin/hooks/hooks.json`。
- `dropbox-fix.sh`、`kb.js`、知識庫不變。

### 實測範圍

Claude Code 2.1.327、macOS 27.3，`claude -p --plugin-dir plugin`，模型是 Sonnet（2026-11-18）。

- 已實測：`UserPromptSubmit` 的說明送到模型（2 次）。`PreToolUse` 在指令執行前擋下，同一個 session 重送照常執行（5 次）。兩個情境在最後的程式上各重跑過一次。
- 已實測，次數很少：擋下時的說明文字試過兩種寫法。第一種寫明「再送一次就會照常執行」，2 次中模型都直接重送、沒有載入 skill；現在的寫法寫明「動一批檔案之前先載入它」，3 次中 3 次先載入 `dropbox-use` 再跑 `local-status`（備份整個資料夾 1 次、複製單一路徑 2 次）。hook 不保證模型一定載入。
- 只在測試裡驗過：判斷規則（`tests/test_hooks.sh` 82 項）。
- 未驗證：從 marketplace 安裝後的 hook、subagent 裡的 hook、工作目錄在 Dropbox 資料夾裡的實際 session、其他模型。

## 0.2.0 — 2026-11-14

在 Dropbox 資料夾裡動檔案之前，先確認檔案在不在這台 Mac 上（#2）。

### Skill

- 新增 `dropbox-use`：整理、複製、搬移 Dropbox 資料夾裡的一批檔案之前，先用 `local-status` 量；有僅線上的檔案時，說明檔數、大小、剩餘空間與「下載後仍可能被回收」，使用者同意才 `download`。行為界線是四張封閉列舉的表；複製方法逐項標驗證狀態。
- `dropbox-fix` 不變。

### Scripts

- `dropbox-fix.sh local-status PATH`：只讀。印出 `files`、`online_only`、`online_only_bytes`、`free_bytes`；以 `dataless` flag 判斷僅線上，不看大小。
- `dropbox-fix.sh download PATH`：逐檔讀取，讓 File Provider 下載。剩餘空間不夠時一個檔都不讀（結束碼 4）；每檔讀取上限 `DROPBOX_FIX_READ_WAIT` 秒（預設 300），逾時先 TERM、有上限地等，再 KILL；上一輪有檔案下載成功才重試，最多三輪；連續三次逾時就停（`stopped=timeouts`）；仍僅線上的檔逐一列出（結束碼 2）；每讀一個檔在 stderr 印進度。
- 兩個子命令都只接受 `~/Library/CloudStorage` 底下 Dropbox 資料夾裡的路徑。
- 印出的路徑裡，控制字元換成 `?`，檔名不能在輸出裡多造一行（提交後的安全審查抓到的）。
- 用法說明改成印到檔頭清單結束為止，不再寫死行號。

### 實測範圍

macOS 27.3、Dropbox 280.3.5020，維護者 Dropbox 裡的測試資料夾（2026-11-14）。

- 已實測：`local-status` 在設為僅供線上存取的 5 個檔上量到 `online_only=5`；`download` 下載 5 個檔、200 MB，712 秒，結束碼 0，沒有留下讀取程序。200 MB 的檔第一輪讀到 300 秒被停掉，第二輪 1 秒就讀完；同一輪裡四個小檔各花 78 到 123 秒。連線狀態下停掉真的讀取，看過兩次（之後沒有殘留的讀取程序）。
- 已實測：`cp -p` 的副本一開始帶著原檔的 `com.dropbox.attrs`，90 秒內 Dropbox 換上它自己的，沒有出現衝突的複本；`cp -pX` 的副本同樣拿到自己的屬性。副本有沒有出現在 dropbox.com 沒在網頁上核對。
- 已觀察：檔案「設為僅供線上存取」再下載之後，Finder 顏色標記消失（一次）。Finder 右鍵選單的文字是「設為離線存取」「設為僅供線上存取」（繁體中文介面）。
- 只在測試裡驗過：`local-status` 與 `download` 的輸出、結束碼、空間檢查、逾時、重試與停止規則（`tests/test_local.sh` 92 項）；skill 的四張表與複製標籤（`tests/test_skill_use.sh` 27 項）。
- 未驗證：離線時 `download` 停得下來、真的讀取停得掉；「設為離線存取」之後檔案還會不會被回收；英文介面的選單文字；其他 macOS 與 Dropbox 版本。

## 0.1.0 — 2026-11-13

第一版。

### Skill

- `dropbox-fix`：Dropbox 不同步時，量測 Dropbox 與 File Provider 的狀態，對照知識庫，向使用者說明後依界線處理，再量一次並記錄。

### 知識庫

`plugin/data/problems.json`，六筆：

- `fileprovider-domain-startup-locked`（verified）
- `spotlight-reindex-after-unclean-shutdown`（verified；說明 fileproviderd 為什麼忙，不是同步狀態的判斷）
- `stray-sqlite3-on-nucleus`（reported）
- `fileprovider-xpc-deadlock`、`sync-anchor-dropped`（reported；兩筆都是線索，要另外確認）
- `dropbox-app-not-running`（unverified）

使用者自己的條目放 `~/.config/mac-dropbox-fix/problems.local.json`。

### Scripts

- `dropbox-fix.sh`：`probe`、`match`、`list`、`show`、`validate` 只讀；`restart-fileproviderd` 對目前使用者的 `fileproviderd` 送結束訊號。
- `kb.js`：用 macOS 內建的 JavaScript 讀知識庫、檢查封閉列舉、比對訊號。

### 實測範圍

macOS 27.3、Dropbox 280.3.5012，一次 kernel panic 重開後的事故（2026-11-13）。

- 已實測：`probe` 對啟動失敗與正常兩種狀態的判讀；dump 有上百萬行時提早結束；對 `fileproviderd` 送結束訊號後同步恢復（手動送訊號，一次）；`launchctl kickstart -k` 被 SIP 擋下；待索引數隨時間下降。
- 已實測：以 `claude --plugin-dir plugin` 載入時 skill 以 `mac-dropbox-fix:dropbox-fix` 出現。
- 只在測試裡驗過：`restart-fileproviderd` 子命令、其餘訊號的判讀、知識庫與個人條目的檢查（`tests/test_probe.sh` 84 項、`tests/test_kb.sh` 43 項）。
- 來自更早的事故紀錄、沒有重新做過：結束殘留的 sqlite3、解除帳號連結重新登入。
- 已實測（發布當天，2026-11-13，#1）：GitHub 的 macOS 執行機上的 `osascript -l JavaScript`（`main` 的第一次 CI 通過，測試與 `validate` 都靠它讀知識庫）；透過 marketplace 安裝 0.1.0 後，從安裝目錄執行 `dropbox-fix.sh validate` 與 `match` 都正常。
- 未驗證：`open -a Dropbox`；其他 macOS 與 Dropbox 版本。
- 不支援：連結兩個 Dropbox 帳號的 Mac（`probe` 只回報有幾個 domain）。

### 發布前的獨立審查

一位沒有參與撰寫的審查者對照腳本、知識庫與文件，回報 2 個阻擋級、5 個該修，以及若干小問題、文件與程式不符、測試缺口。這一版都改了：

- dump 印出 provider 標頭後卡住，原本被回報成「沒有 domain」。那正是延伸卡死時的樣子。現在沒有讀到欄位一律是 `timeout`；dump 指令出錯是新的 `failed`。
- 個人條目在輸出裡與內建條目沒有分別，agent 無從套用「個人條目的指令先問」。現在 `match`、`list`、`show` 都標來源，skill 的規則也涵蓋確認用的指令。
- `probe` 被打斷時會留下還在跑的 dump 與暫存檔。現在 dump 的程序編號留在主 shell，暫存檔都在同一個資料夾。
- `not_equals` 會比對到值是 `unknown` 的訊號。現在不會。
- 連結兩個帳號時只讀第一個 domain。現在回報 `domain_count`，超過一個就不讀狀態。
- `sync-anchor-dropped` 只看一段會一直留著的歷史文字就建議解除帳號連結。現在還要求索引目前是丟棄狀態，並標成線索。
- 一個解法裡夾了行為界線沒有涵蓋的動作（刪除暫存資料夾裡的資料庫副本），已刪掉。
- 幾處措辭說得比證據多：兩次啟動相撞的過程、「沒有卡住」、解除連結「不會刪除檔案」、殘留程序「握著鎖」，都改成看到什麼寫什麼。

修正後在實機重跑時又抓到一個測試沒涵蓋的錯：`Domains.plist` 把隱藏的預設 domain 也列為一個鍵，只連結一個帳號的 Mac 被數成兩個 domain。已修正，測試用的 plist 也補上這個鍵。

測試從 65 項增加到 127 項，補上審查者用改壞程式的方式找出的缺口（色碼、只查目前使用者的程序、新舊程序編號相同、清理、運算子、沒回報的訊號）。修正之後沒有再送第二次審查。
