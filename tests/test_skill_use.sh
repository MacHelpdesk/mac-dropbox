#!/bin/bash
# Tests for plugin/skills/dropbox-use/SKILL.md: the four closed action lists and what
# they hold, and the evidence labels in the copying section. The skill is prose that
# Claude follows; these tests check the text it is given, not a run.
# Every test is tagged with the spec Example it checks: `spec-example: <capability> / <title>`.
#
# Usage: bash tests/test_skill_use.sh   (from the repo root)

set -u

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKILL="$REPO_ROOT/plugin/skills/dropbox-use/SKILL.md"

pass=0
fail=0

ok()  { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s\n     %s\n' "$1" "$2"; }

assert_eq() { # name expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2] got [$3]"; fi
}

assert_has() { # name needle haystack
  case "$3" in
    *"$2"*) ok "$1" ;;
    *)      bad "$1" "[$2] not found" ;;
  esac
}

assert_lacks() { # name needle haystack
  case "$3" in
    *"$2"*) bad "$1" "[$2] found where it must not be" ;;
    *)      ok "$1" ;;
  esac
}

# The lines under the first heading that starts with the given text, up to the next
# heading of level 2 or 3.
section() { # heading prefix
  awk -v h="$1" '
    index($0, h) == 1 { on = 1; next }
    on && /^##+ / { exit }
    on { print }
  ' "$SKILL"
}

# The data rows of the markdown tables in a block of text: table lines without the
# header row and the separator row.
rows() { # text
  printf '%s\n' "$1" | awk '/^\|/ { n++; if (n > 2) print } !/^\|/ { n = 0 }'
}

# Like section, but runs to the next level-2 heading, so a step's subsections are included.
chapter() { # heading prefix
  awk -v h="$1" '
    index($0, h) == 1 { on = 1; next }
    on && /^## / { exit }
    on { print }
  ' "$SKILL"
}

line_of() { # heading prefix: its line number, or 0
  awk -v h="$1" 'index($0, h) == 1 { print NR; found = 1; exit } END { if (!found) print 0 }' "$SKILL"
}

DIRECT="### 直接做"
ASK="### 先問"
USER_ONLY="### 只說明步驟，由使用者自己做"
NEVER="### 不做"

if [ ! -f "$SKILL" ]; then
  bad "skill file exists" "$SKILL not found"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"
  exit 1
fi

# spec-example: dropbox-use-skill / list membership
d="$(line_of "$DIRECT")"; a="$(line_of "$ASK")"; u="$(line_of "$USER_ONLY")"; n="$(line_of "$NEVER")"
if [ "$d" -gt 0 ] && [ "$a" -gt "$d" ] && [ "$u" -gt "$a" ] && [ "$n" -gt "$u" ]; then
  ok "lists: four lists in order direct, ask first, user only, never"
else
  bad "lists: four lists in order direct, ask first, user only, never" "lines $d $a $u $n"
fi
for h in "$DIRECT" "$ASK" "$USER_ONLY" "$NEVER"; do
  assert_has "lists: '$h' says it is closed" "只有這" "$(grep -m1 "^$h" "$SKILL")"
done
assert_has "lists: closed lists are not extended by analogy" "不得依性質相似類推" "$(section "## 行為界線")"
assert_has   "lists: local-status done directly"     "dropbox-fix.sh local-status" "$(section "$DIRECT")"
assert_has   "lists: terminal-result done directly"  "dropbox-fix.sh terminal-result" "$(section "$DIRECT")"
assert_has   "lists: terminal-cancel done directly"  "dropbox-fix.sh terminal-cancel" "$(section "$DIRECT")"
assert_has   "lists: probe done directly"            "dropbox-fix.sh probe" "$(section "$DIRECT")"
assert_eq    "lists: done directly has exactly four rows" 4 "$(rows "$(section "$DIRECT")" | grep -c .)"
assert_lacks "lists: probe not asked first"          "probe" "$(section "$ASK")"
assert_lacks "lists: probe not in the user list"      "probe" "$(section "$USER_ONLY")"
assert_lacks "lists: probe not in the never list"     "probe" "$(section "$NEVER")"
assert_lacks "lists: terminal-cancel not asked first" "dropbox-fix.sh terminal-cancel" "$(section "$ASK")"
assert_lacks "lists: terminal-result not asked first" "dropbox-fix.sh terminal-result" "$(section "$ASK")"
assert_has   "lists: download-via-terminal asked first" "dropbox-fix.sh download-via-terminal" "$(section "$ASK")"
assert_lacks "lists: download-via-terminal not done directly" "download-via-terminal" "$(section "$DIRECT")"
assert_lacks "lists: download not done directly"     "dropbox-fix.sh download PATH" "$(section "$DIRECT")"
assert_has   "lists: download asked first"           "dropbox-fix.sh download PATH" "$(section "$ASK")"
assert_lacks "lists: local-status not asked first"   "dropbox-fix.sh local-status" "$(section "$ASK")"
assert_has   "lists: install-tool asked first"       "dropbox-fix.sh install-tool" "$(section "$ASK")"
assert_lacks "lists: install-tool not done directly" "install-tool" "$(section "$DIRECT")"
assert_has   "lists: Make Available Offline by the user" "設為離線存取"            "$(section "$USER_ONLY")"
assert_lacks "lists: no subcommand in the user list" "dropbox-fix.sh"              "$(section "$USER_ONLY")"
# spec-example: dropbox-use-skill / Claude does not run open
assert_has   "lists: the open row says Claude does not run it" 'Claude 不替使用者跑 `open`' "$(rows "$(section "$USER_ONLY")" | grep '`open`')"
assert_has   "lists: opening with open by the user" '`open`'                     "$(rows "$(section "$USER_ONLY")")"
# spec-example: dropbox-use-skill / no lock to clear by hand
assert_eq    "lists: the user list has two rows" 2 "$(rows "$(section "$USER_ONLY")" | grep -c .)"
assert_lacks "lists: no lock to clear" "殘留的 Terminal 下載鎖" "$(cat "$SKILL")"
assert_lacks "lists: no rm -r advice" "rm -r" "$(cat "$SKILL")"
assert_has   "lists: nucleus.sqlite3 never touched"  "nucleus.sqlite3"             "$(section "$NEVER")"
assert_lacks "lists: no subcommand in the never list" "dropbox-fix.sh"             "$(section "$NEVER")"

# spec-example: dropbox-use-skill / required mentions in the download entry
entry="$(rows "$(section "$ASK")" | grep 'dropbox-fix.sh download' | grep -v 'download-via-terminal')"
for k in online_only online_only_bytes free_bytes; do
  assert_has "download entry: names $k" "\`$k\`" "$entry"
done
assert_has "download entry: says files can be evicted again" "回收" "$entry"

# spec-example: dropbox-use-skill / required mentions in the download-via-terminal entry
ventry="$(rows "$(section "$ASK")" | grep 'dropbox-fix.sh download-via-terminal')"
for k in online_only online_only_bytes free_bytes; do
  assert_has "download-via-terminal entry: names $k" "\`$k\`" "$ventry"
done
for k in "回收" "Terminal" "檔名"; do
  assert_has "download-via-terminal entry: mentions $k" "$k" "$ventry"
done

# spec-example: dropbox-use-skill / four never items
never="$(rows "$(section "$NEVER")")"
assert_eq  "never: exactly four entries" 4 "$(printf '%s\n' "$never" | grep -c .)"
assert_has "never: making files online-only" "僅線上"          "$never"
assert_has "never: Dropbox settings"         "設定"            "$never"
assert_has "never: nucleus.sqlite3"          "nucleus.sqlite3" "$never"
assert_has "never: paths outside the Dropbox folder" "CloudStorage" "$never"

# spec-example: dropbox-use-skill / copying section labels
copying="$(rows "$(section "## 複製或備份")")"
n_methods="$(printf '%s\n' "$copying" | grep -c .)"
if [ "$n_methods" -ge 2 ]; then ok "copying: at least two methods described"
else bad "copying: at least two methods described" "found $n_methods"; fi
unlabelled="$(printf '%s\n' "$copying" | grep . | grep -vE 'verified|reported')"
assert_eq "copying: every method carries an evidence label" "" "$unlabelled"
internal="$(printf '%s\n' "$copying" | grep 'com.dropbox.internal')"
assert_has "copying: a method mentions com.dropbox.internal" "com.dropbox.internal" "$internal"
verified="$(printf '%s\n' "$copying" | grep -E '\| verified')"
assert_eq "copying: verified lines name the macOS and Dropbox versions" "" \
  "$(printf '%s\n' "$verified" | grep . | grep -vE 'macOS [0-9][0-9.]*.*Dropbox [0-9][0-9.]*')"

whole="$(cat "$SKILL")"
step2="$(section "## Step 2")"
# spec-example: dropbox-use-skill / fast-failure guidance
step3="$(chapter "## Step 3")"
ff="$(printf '%s\n' "$step3" | grep 'stopped=fast_failures')"
for k in "stopped=fast_failures" "materialize_policy" "選單列"; do assert_has "step 3: the fast-failure guidance names $k" "$k" "$ff"; done
ffd="$(printf '%s\n' "$step3" | grep '^輸出有 `stopped=fast_failures`')"
for k in "probe" "startup_failed" "materialize_policy"; do assert_has "step 3: the download paragraph on fast failures names $k" "$k" "$ffd"; done
# spec-example: dropbox-use-skill / Step 0 completes after the download
step0="$(section "## Step 0")"
for k in "materialize_policy" "\`default\`" "online_only=0" "scan_errors=" "經 Terminal.app 下載" "由使用者下載"; do assert_has "step 0: names $k" "$k" "$step0"; done
# spec-example: dropbox-use-skill / off routes to Terminal
offline="$(printf '%s\n' "$step2" | grep 'materialize_policy=off')"
for k in "materialize_policy=default" "download-via-terminal" "terminal-result"; do
  assert_has "off: the off line of Step 2 names $k" "$k" "$offline"
done
assert_has   "off: the skill names materialize_policy=off" "materialize_policy=off" "$whole"
assert_eq    "off: the download exit-code table has a row for 5" 1 \
  "$(rows "$(section "### 在 Claude 的程序裡下載")" | grep -c '^| 5 |')"
assert_lacks "off: no unconditional claim that a plain read downloads" \
  "一般的讀取本來就會讓那個檔案下載" "$whole"
# spec-example: dropbox-use-skill / the five fall-back cases
FALLBACK="### 交給使用者在 Finder 下載"
fb="$(section "$FALLBACK")"
assert_has "fall-back: the heading says it is closed" "只有這五種" "$(grep -m1 "^$FALLBACK" "$SKILL")"
assert_has "fall-back: not extended by analogy" "不得依性質相似類推" "$fb"
fbrows="$(rows "$fb")"
assert_eq  "fall-back: exactly five rows" 5 "$(printf '%s\n' "$fbrows" | grep -c .)"
assert_has "fall-back: row 1 is exit 6"         "結束碼 6"    "$(printf '%s\n' "$fbrows" | sed -n 1p)"
assert_has "fall-back: row 1 is without run_id" "run_id"     "$(printf '%s\n' "$fbrows" | sed -n 1p)"
assert_has "fall-back: row 2 cancels first" "terminal-cancel" "$(printf '%s\n' "$fbrows" | sed -n 2p)"
assert_has "fall-back: row 2 is started=no"     "started=no"  "$(printf '%s\n' "$fbrows" | sed -n 2p)"
assert_has "fall-back: row 3 is exit_code=5"    "exit_code=5" "$(printf '%s\n' "$fbrows" | sed -n 3p)"
row4="$(printf '%s\n' "$fbrows" | sed -n 4p)"
assert_has   "fall-back: row 4 is after the second run" "第二次" "$row4"
assert_has   "fall-back: row 4 needs a complete local-status" "local-status" "$row4"
assert_has   "fall-back: row 4 needs no scan_errors" "scan_errors=" "$row4"
assert_lacks "fall-back: row 4 is not an exit code alone" "exit_code=2" "$row4"
row5="$(printf '%s\n' "$fbrows" | sed -n 5p)"
assert_has   "fall-back: row 5 is exit 10" "10" "$row5"
assert_has   "fall-back: row 5 names install-tool" "install-tool" "$row5"
assert_has   "fall-back: row 5 covers a version without a pinned tool" "沒有指定工具" "$row5"
# spec-example: dropbox-use-skill / the trust row
trustrow="$(rows "$(section "## 驗證到哪裡")" | grep '裝好的 `dropbox-run`')"
assert_has   "verification: the installed tool is trusted as the plugin is" "等同 plugin" "$trustrow"
assert_has   "verification: the trust row records the decision" "2026-12-06" "$trustrow"
# spec-example: dropbox-use-skill / the lock and the contract
termsec0="$(section "### 在 Terminal.app 的視窗裡下載")"
assert_has "contract: names the runs folder" "~/.local/state/mac-dropbox/runs" "$termsec0"
assert_has "contract: any ACL" "沒有任何 ACL" "$termsec0"
assert_has "contract: other accounts only" "只防別的帳號" "$termsec0"
assert_has "lock: exit 9 row" "| 9 |" "$termsec0"
assert_has   "contract: names dropbox-run" "dropbox-run" "$termsec0"
assert_has   "lock: exit 9 row says the system releases it" "系統" "$(printf '%s\n' "$termsec0" | grep '^| 9 |')"
assert_lacks "lock: exit 9 row has no lock left behind" "殘留" "$(printf '%s\n' "$termsec0" | grep '^| 9 |')"
assert_has   "launcher: the exit 1 row after run_id= names it" "run_id=" "$(printf '%s\n' "$termsec0" | grep '^| 1，有印')"
assert_has "pause: no trustworthy record waits the full pause" "沒有可信的紀錄" "$termsec0"
assert_has "step 0: a launcher that opened nothing" "不需要下載" "$step0"
# spec-example: dropbox-use-skill / an installed tool that cannot be prepared stops the flow
prep="$(printf '%s\n' "$termsec0" | grep '^| 1，' | grep '準備不了')"
assert_eq  "tool not prepared: exactly one exit 1 row names it" 1 "$(printf '%s\n' "$prep" | grep -c .)"
assert_eq  "tool not prepared: three exit 1 rows in the launcher table" 3 "$(printf '%s\n' "$termsec0" | sed -n '/結束碼：$/,/^讀結果/p' | grep -c '^| 1，')"
for k in "停下" "不問 \`install-tool\`" "不走 Finder" "沒開 Terminal" "只有這六種"; do assert_has "tool not prepared: the row says $k" "$k" "$prep"; done
assert_lacks "tool not prepared: the row does not send it to the fall-back list" "第 5 種" "$prep"
assert_lacks "tool not prepared: fall-back row 5 is exit 10 only" "準備不了" "$fbrows"
assert_has   "tool not prepared: terminal-result and terminal-cancel are covered" "terminal-cancel\` 遇到也一樣" "$termsec0"
# spec-example: dropbox-use-skill / every exit code of the three Terminal subcommands has a next step
ltab="$(rows "$(printf '%s\n' "$termsec0" | sed -n '/結束碼：$/,/^讀結果/p')")"
rtab="$(rows "$(printf '%s\n' "$termsec0" | sed -n '/^`terminal-result` 的結束碼/,/^`terminal-cancel` 的結束碼/p')")"
ctab="$(rows "$(printf '%s\n' "$termsec0" | sed -n '/^`terminal-cancel` 的結束碼/,/^還沒跑完就再呼叫一次/p')")"
for t in "$ltab" "$rtab" "$ctab"; do
  empty="$(printf '%s\n' "$t" | awk -F'|' 'NF < 5 || $4 ~ /^ *$/ { print }')"
  assert_eq "exit codes: every row of a table has a next step" "" "$empty"
done
assert_eq  "exit codes: the launcher table has a row for an interrupted launch" 1 "$(printf '%s\n' "$ltab" | grep -c '^| 129、130 或 143 |')"
l10="$(printf '%s\n' "$ltab" | grep '^| 10 |')"
for k in "DROPBOX_FIX_TOOL" "沒有指定工具" "install-tool" "第 5 種"; do assert_has "exit codes: the launcher's exit 10 row names $k" "$k" "$l10"; done
assert_has "exit codes: fall-back row 5 covers an unusable DROPBOX_FIX_TOOL" "DROPBOX_FIX_TOOL" "$row5"
assert_has "exit codes: fall-back row 5 leaves the other two subcommands out" "不算在內" "$row5"
assert_has "exit codes: both tables say they are closed" "封閉列舉" "$(printf '%s\n' "$termsec0" | grep '^`terminal-result` 的結束碼')"
assert_has "exit codes: both tables say they are closed" "封閉列舉" "$(printf '%s\n' "$termsec0" | grep '^`terminal-cancel` 的結束碼')"
for code in "0 " "1 " "10 " "64 " "129、130 或 143 "; do
  assert_eq "exit codes: terminal-result has a row for $code" 1 "$(printf '%s\n' "$rtab" | grep -c "^| $code|")"
done
assert_eq "exit codes: terminal-cancel has two rows for 0" 2 "$(printf '%s\n' "$ctab" | grep -c '^| 0，')"
for code in "1 " "10 " "64 "; do
  assert_eq "exit codes: terminal-cancel has a row for $code" 1 "$(printf '%s\n' "$ctab" | grep -c "^| $code|")"
done
assert_eq "exit codes: terminal-cancel has two rows for an interruption" 2 "$(printf '%s\n' "$ctab" | grep -c '^| 129、130 或 143，')"
assert_eq "exit codes: terminal-cancel has no interruption row without a condition" 0 "$(printf '%s\n' "$ctab" | grep -c '^| 129、130 或 143 |')"
r10="$(printf '%s\n' "$rtab" | grep '^| 10 |')"
for k in "不是 Finder 的情況" "不要同時在 Finder 下載" "install-tool" "同一個 run id" "Run install-tool, then ask again" "Report this message" "結尾只有兩種"; do assert_has "exit codes: terminal-result's exit 10 row names $k" "$k" "$r10"; done
c10="$(printf '%s\n' "$ctab" | grep '^| 10 |')"
for k in "不是 Finder 的情況" "install-tool" "Run install-tool, then ask again" "Report this message"; do assert_has "exit codes: terminal-cancel's exit 10 row names $k" "$k" "$c10"; done
assert_lacks "exit codes: no result is said to report a run being removed as unfinished" "可能印一次" "$whole"
assert_has "exit codes: a failed terminal-cancel does not go to Finder" "不走 Finder" "$(printf '%s\n' "$ctab" | grep '^| 1 |')"
assert_has "exit codes: install-tool may be asked after any of the three" "terminal-cancel\` 結束碼 10" "$(rows "$(section "$ASK")" | grep 'dropbox-fix.sh install-tool')"
# spec-example: dropbox-use-skill / outcomes of round 4 have a next step
dtab="$(rows "$(section "### 在 Claude 的程序裡下載")")"
empty="$(printf '%s\n' "$dtab" | awk -F'|' 'NF < 5 || $4 ~ /^ *$/ { print }')"
assert_eq  "round 4: every row of the download table has a next step" "" "$empty"
cut_row="$(printf '%s\n' "$dtab" | grep '^| 1，stderr 有 `the pause was cut short`')"
for k in "HUP" "local-status" "scan_errors=" "不自己重跑"; do assert_has "round 4: the pause-cut-short row of download names $k" "$k" "$cut_row"; done
assert_eq  "round 4: download has a row for an interrupted read" 1 "$(printf '%s\n' "$dtab" | grep -c '^| 129、130 或 143 |')"
assert_eq  "round 4: download has a row for a usage error" 1 "$(printf '%s\n' "$dtab" | grep -c '^| 64 |')"
assert_eq  "round 4: download has a default row" 1 "$(printf '%s\n' "$dtab" | grep -c '^| 其他 |')"
assert_has "round 4: local-status names its usage error" "結束碼 64" "$(section "## Step 1")"
lother="$(printf '%s\n' "$ltab" | grep '^| 其他 |')"
for k in "137" "停下" "local-status" "不是 Finder 的情況"; do assert_has "round 4: the launcher's default row names $k" "$k" "$lother"; done
assert_has "round 4: an interrupted launch may leave the run folder" "the run folder could not be removed" "$(printf '%s\n' "$ltab" | grep '^| 129、130 或 143 |')"
wait_line="$(printf '%s\n' "$termsec0" | grep '^- `started=yes`、`finished=no`')"
assert_has "round 4: interrupted=yes comes before waiting on" "沒有 \`interrupted=yes\`" "$wait_line"
for t in "$rtab" "$ctab"; do
  assert_eq  "round 4: a table has a row for a busy run lock" 1 "$(printf '%s\n' "$t" | grep -c '^| 1，stderr 結尾是 `ask again` |')"
done
left_r="$(printf '%s\n' "$rtab" | grep '^| 1，stderr 有 `nothing is running it` |')"
for k in "不繼續等" "terminal-cancel RUN_ID" "local-status" "scan_errors=" "was removed" "could not be removed"; do assert_has "round 4: terminal-result's leftover row names $k" "$k" "$left_r"; done
left_c="$(printf '%s\n' "$ctab" | grep '^| 1，stderr 有 `nothing was running it`')"
for k in "was removed" "could not be removed" "local-status" "不印 \`cancelled=\`"; do assert_has "round 4: terminal-cancel's leftover row names $k" "$k" "$left_c"; done
assert_has "round 4: an interrupted cancel changes nothing" "interrupted; nothing was changed" "$(printf '%s\n' "$ctab" | grep '^| 129、130 或 143，stderr 有 `interrupted; nothing was changed`')"
irow="$(rows "$(section "$ASK")" | grep 'dropbox-fix.sh install-tool')"
for k in "300 秒" "換行"; do assert_has "round 4: the install-tool entry names $k" "$k" "$irow"; done
assert_has "round 4: exit_code=8 covers a pid that cannot be recorded" "程序編號記不下來" "$termsec0"
# spec-example: dropbox-use-skill / outcomes of round 5 have a next step
for t in "$rtab" "$ctab"; do
  other="$(printf '%s\n' "$t" | grep '^| 其他 |')"
  assert_eq "round 5: a default row" 1 "$(printf '%s\n' "$other" | grep -c .)"
  for k in "結果不明" "137" "不走 Finder" "terminal-result"; do assert_has "round 5: the default row names $k" "$k" "$other"; done
done
unk="$(printf '%s\n' "$ctab" | grep '^| 129、130 或 143，stderr 沒有那一句')"
assert_has "round 5: an interruption without the sentence is unknown" "不明" "$unk"
assert_has "round 5: a declined install after terminal-cancel's exit 10 stops" "不走 Finder" "$(printf '%s\n' "$c10" | sed 's/.*Run install-tool, then ask again//')"
assert_has "round 5: a declined install after terminal-result's exit 10 stops" "不走 Finder" "$(printf '%s\n' "$r10" | sed 's/.*Run install-tool, then ask again//')"
assert_has "round 5: an interruption after the result was printed is exit 0" "結束碼是 0" "$(printf '%s\n' "$rtab" | grep '^| 129、130 或 143 |')"
sec_line="$(printf '%s\n' "$termsec0" | grep '^讀結果，')"
for k in "SECONDS" "10 秒" "不算在 SECONDS 裡"; do assert_has "round 5: how the two limits add up names $k" "$k" "$sec_line"; done
# spec-example: dropbox-use-skill / outcomes of round 6 have a next step
d0="$(printf '%s\n' "$dtab" | grep '^| 0 |')"
assert_has "round 6: download exit 0, online-only again, goes back to Step 2" "回 Step 2" "$d0"
dw="$(printf '%s\n' "$dtab" | grep '^| 1，stderr 有 `could not write the result`')"
assert_eq  "round 6: download has a row for a summary that could not be written" 1 "$(printf '%s\n' "$dw" | grep -c .)"
for k in "local-status" "scan_errors=" "Step 4" "回 Step 2"; do assert_has "round 6: that row names $k" "$k" "$dw"; done
l1="$(printf '%s\n' "$ltab" | grep '^| 1，沒有印 `run_id=` | 路徑錯誤')"
for k in "反斜線" "停下回報"; do assert_has "round 6: the launcher's exit 1 row names $k" "$k" "$l1"; done
for k in "最多取四次鎖" "40 秒" "每次查看各取一次鎖" "; ask again"; do assert_has "round 6: how the limits add up names $k" "$k" "$sec_line"; done
assert_lacks "round 6: no advice to leave ten-odd seconds" "十幾秒" "$whole"
left_step="$(printf '%s\n' "$left_r" | sed 's/.*見下表）。//; s/ |$//')"
assert_eq  "round 6: the leftover run has the same next step in both tables" "$left_step" "$(printf '%s\n' "$left_c" | awk -F' [|] ' '{ print $3 }' | sed 's/ |$//')"
for k in "was removed" "could not be removed" "回 Step 2" "重新徵求同意"; do assert_has "round 6: the leftover step names $k" "$k" "$left_step"; done
for r in "$left_r" "$left_c"; do
  for k in "移除沒做完" "記不下自己的程序編號"; do assert_has "round 6: both causes of a leftover run are named ($k)" "$k" "$r"; done
done
ro="$(printf '%s\n' "$rtab" | grep '^| 其他 |')"
for k in "只再讀這一次" "兩次的結束碼" "不走 Finder"; do assert_has "round 6: terminal-result's default row ends ($k)" "$k" "$ro"; done
co="$(printf '%s\n' "$ctab" | grep '^| 其他 |')"
for k in "視為已取消" "local-status" "回 Step 2"; do assert_has "round 6: terminal-cancel's default row ends ($k)" "$k" "$co"; done
vrow6="$(rows "$(section "## 驗證到哪裡")" | grep '#36' | grep '第 2 到 8 輪')"
for k in "準備複本失敗" "不在此限" "捷徑" "結尾有斜線" "xpg_echo" "\`pace\` 子命令不擋訊號" "反斜線" "分不出"; do assert_has "round 6: the verification row names $k" "$k" "$vrow6"; done
# spec-example: dropbox-use-skill / outcomes of round 7 have a next step
stuck="$(printf '%s\n' "$dtab" | grep -n '^| 1，stderr 有 `a read could not be stopped`')"
assert_eq  "round 7: download has a row for a read that could not be stopped" 1 "$(printf '%s\n' "$stuck" | grep -c .)"
for k in "fileproviderd changed" "停下" "也不回 Step 2"; do assert_has "round 7: that row names $k" "$k" "$stuck"; done
wr="$(printf '%s\n' "$dtab" | grep -n '^| 1，stderr 有 `could not write the result`')"
[ "${stuck%%:*}" -lt "${wr%%:*}" ] && ok "round 7: it comes before the row for an unwritten summary" || bad "round 7: it comes before the row for an unwritten summary" "${stuck%%:*} ${wr%%:*}"
part="$(printf '%s\n' "$rtab" | grep '^| 1，stderr 有 `could not write the result of run`')"
for k in "不完整" "再讀一次"; do assert_has "round 7: a partly printed result is not used ($k)" "$k" "$part"; done
assert_has "round 7: an interrupted printing is not used" "不照已經印出來的部分做事" "$(printf '%s\n' "$rtab" | grep '^| 129、130 或 143 |')"
# spec-example: dropbox-use-skill / what can be read again after an incomplete removal
keepline="$(printf '%s\n' "$termsec0" | grep '結果的三個檔最後刪')"
for k in "可以再讀一次" "不保證能再讀"; do assert_has "read again: the paragraph says $k" "$k" "$keepline"; done
# spec-example: dropbox-use-skill / an interrupted run is measured with the scan check
intr="$(printf '%s\n' "$termsec0" | grep '^- `interrupted=yes`')"
assert_eq "interrupted: one line handles it" 1 "$(printf '%s\n' "$intr" | grep -c .)"
for k in "local-status" "scan_errors=" "Step 2"; do assert_has "interrupted: the line names $k" "$k" "$intr"; done
# spec-example: dropbox-use-skill / the order after a Terminal run
termsec="$(section "### 在 Terminal.app 的視窗裡下載")"
order="$(rows "$(printf '%s\n' "$termsec" | sed -n '/^跑完之後照下表處理/,/^### /p')")"
assert_eq  "order: five rows" 5 "$(printf '%s\n' "$order" | grep -c .)"
assert_has "order: row 1 is a restart" "stopped=fileproviderd_restarted" "$(printf '%s\n' "$order" | sed -n 1p)"
assert_has "order: row 1 is a read that did not stop" "stopped=read_not_stopped" "$(printf '%s\n' "$order" | sed -n 1p)"
assert_has "order: row 1 does not go to Finder" "不交給 Finder" "$(printf '%s\n' "$order" | sed -n 1p)"
assert_has "order: row 2 is exit 8" "8" "$(printf '%s\n' "$order" | sed -n 2p)"
assert_has "order: row 4 measures again" "local-status" "$(printf '%s\n' "$order" | sed -n 4p)"
assert_has "order: the list is closed" "不得依性質相似類推" "$termsec"
assert_has "fall-back: names the Finder offline step" "設為離線存取" "$fb"
# spec-example: dropbox-use-skill / attempts are counted
term="$(section "### 在 Terminal.app 的視窗裡下載")"
for k in "第一次" "第二次"; do assert_has "attempts: the Terminal section names $k" "$k" "$term"; done
for k in "DROPBOX_FIX_READ_WAIT" "常常" '不要再跑 `download-via-terminal`'; do assert_lacks "attempts: the Terminal section has no $k" "$k" "$term"; done
assert_eq "attempts: the download exit-code table has a row for 7" 1 \
  "$(rows "$(section "### 在 Claude 的程序裡下載")" | grep -c '^| 7 |')"
# spec-example: dropbox-use-skill / pacing and a restart of fileproviderd
for k in "180" "fileproviderd" "stopped=fileproviderd_restarted"; do assert_has "pacing: the Terminal section names $k" "$k" "$term"; done
assert_has "pacing: the restart line names #34" "#34" "$(printf '%s\n' "$term" | grep 'stopped=fileproviderd_restarted' | head -1)"
# spec-example: dropbox-use-skill / a check that did not run is passed on
for h in "### 在 Claude 的程序裡下載" "### 在 Terminal.app 的視窗裡下載"; do
  l="$(section "$h" | grep 'fileproviderd could not be looked up')"
  assert_eq "restart not checked: one line in ${h#* }" 1 "$(printf '%s\n' "$l" | grep -c .)"
  for k in "告訴使用者" "去掉開頭的空格之後" "will not be noticed" "was not checked this time"; do assert_has "restart not checked: ${h#* } names $k" "$k" "$l"; done
done
# spec-example: dropbox-use-skill / scan errors are checked before online_only
assert_has "scan errors: Step 2 says not to go on to Step 4" "Step 4" "$(printf '%s\n' "$step2" | grep 'scan_errors=')"
# spec-example: dropbox-use-skill / Terminal row wording
assert_eq "verification: exactly one row holds the Terminal measurement" 1 \
  "$(rows "$(section "## 驗證到哪裡")" | grep 'download-via-terminal' | grep -c '282.3.8974')"
trow="$(rows "$(section "## 驗證到哪裡")" | grep 'download-via-terminal' | grep '282.3.8974')"
for k in "2026-12-05" "tmux" "18:59" "五個" "#34" "2026-12-06" "154" "dropbox-run" "2026-12-16" "install-tool" "47 KB" "cancelled=yes" "未驗證"; do assert_has "verification: the Terminal row names $k" "$k" "$trow"; done

# spec-example: dropbox-use-skill / the round 2 row
r2="$(rows "$(section "## 驗證到哪裡")" | grep '#36' | grep '第 2 到 8 輪')"
assert_eq "verification: exactly one row for rounds 2 to 6 of #36" 1 "$(printf '%s\n' "$r2" | grep -c .)"
for k in "只在測試裡用替身" "exec" "tool.XXXXXX" "DEBUG trap" "sandbox" "沒有在真的 Terminal 與 Dropbox 上跑過" "長度不限" "最多 10 秒" "超過一天" "載入完成之前" "通過核對的執行" "DROPBOX_FIX_TOOL" "bash 的限制"; do assert_has "verification: the round 2 row names $k" "$k" "$r2"; done
assert_lacks "verification: the round 2 row is not the Terminal measurement" "282.3.8974" "$r2"
assert_lacks "verification: nothing says a signal is not passed on" "不轉送" "$whole"
assert_has   "verification: the trust row leaves a writable install folder out" "不在防護範圍" "$trustrow"
assert_has   "verification: the trust row says where the copy is made" "安裝檔旁邊" "$trustrow"

# spec-example: dropbox-use-skill / measured wording only
README="$REPO_ROOT/README.md"
readme="$(cat "$README")"
for f in "$SKILL" "$README"; do
  for bad in "從 Claude Code 繼承" "關掉了僅線上檔的自動下載"; do
    assert_lacks "measured: ${f##*/} does not attribute the policy to Claude Code ($bad)" "$bad" "$(cat "$f")"
  done
done
# spec-example: dropbox-use-skill / the description names the error and attribution is checked by pattern
assert_has "description: names Resource deadlock avoided" "Resource deadlock avoided" "$(grep -m1 '^description:' "$SKILL")"
for f in "$SKILL" "$README"; do
  hit="$(grep -nE 'Claude Code[^。]{0,20}(繼承|關掉|關閉|沿用)' "$f" | head -1)"
  assert_eq "measured: ${f##*/} has no Claude Code attribution pattern" "" "$hit"
done
open_row="$(rows "$(section "## 驗證到哪裡")" | grep '`open`')"
assert_has   "measured: the open row says it was tried" "試過一次" "$open_row"
assert_lacks "measured: the open row does not say untried" "未試" "$open_row"
assert_lacks "measured: the skill has no unconditional read-downloads sentence" "讀它會觸發下載" "$whole"
assert_lacks "measured: the README has no unconditional read-downloads sentence" "讀它才會下載" "$readme"

# spec-example: dropbox-use-skill / domain table rows
step2="$(chapter "## Step 2")"
dom="$(printf '%s\n' "$step2" | awk '/^### 先看 Dropbox 的 domain/ { on = 1; next } on')"
domrows="$(rows "$dom")"
assert_has "domain: Step 2 has the domain section" "dropbox-fix.sh probe" "$dom"
assert_has "domain: Step 2 sends an online-only result to it" "〈先看 Dropbox 的 domain〉" "$(printf '%s\n' "$step2" | grep '^- `online_only` 大於 0（而且沒有')"
for k in "封閉列舉" "只有這三列" "不看結束碼" "只有這三個" "其他時候不必量"; do assert_has "domain: the section names $k" "$k" "$dom"; done
assert_eq "domain: exactly three moments" 3 "$(printf '%s\n' "$dom" | grep -c '^[0-9]\. ')"
for k in '^1\. .*`download` 或 `download-via-terminal` 之前' '^2\. .*Finder' '^3\. .*stopped=fast_failures'; do assert_eq "domain: a moment matches $k" 1 "$(printf '%s\n' "$dom" | grep -c "$k")"; done
assert_eq  "domain: exactly three rows" 3 "$(printf '%s\n' "$domrows" | grep -c .)"
assert_eq  "domain: one row for alive" 1 "$(printf '%s\n' "$domrows" | grep -c '^| `alive` |')"
stoprow="$(printf '%s\n' "$domrows" | grep '^| `startup_failed` |')"
for k in "停下" "不問下載" "不開 Terminal" "Finder" "dropbox-fix" "Step 1" "domain_startup_error" "次數照算" "不跑第三次" "照原本那一種情況"; do assert_has "domain: the stop row names $k" "$k" "$stoprow"; done
assert_lacks "domain: the stop row does not state a cause as fact" "不是這些檔案或下載方式的問題" "$stoprow"
for k in "回報" "這裡沒有量" "預期" "未驗證"; do assert_has "domain: the section marks what was not measured: $k" "$k" "$(printf '%s\n' "$dom" | awk '/^1\. / { exit } { print }')"; done
assert_lacks "domain: no claim that another way of reading fails the same" "換一種讀法也一樣" "$dom"
assert_lacks "domain: no claim that the read failure was measured" "實測過會讓讀取失敗" "$dom"
other="$(printf '%s\n' "$domrows" | grep '^| 其他：')"
for k in "no_process" "absent" "unknown" "沒有印" "不停下" "dump_result" "未驗證"; do assert_has "domain: the other row names $k" "$k" "$other"; done
assert_lacks "domain: the other row does not stop" "| 停下" "$other"
assert_lacks "domain: the other row states no contradiction" "互相矛盾" "$other"
for r in '^| `alive` |' '^| 其他：'; do assert_has "domain: row $r goes on with the step in hand" "繼續原本要做的那一步" "$(printf '%s\n' "$domrows" | grep "$r")"; done
m1="$(printf '%s\n' "$dom" | grep '^1\. ')"; m3="$(printf '%s\n' "$dom" | grep '^3\. ')"
for k in '在問之前量' '在跑之前量' '例如'; do assert_has "domain: the first moment names $k" "$k" "$m1"; done
assert_has "domain: the third moment leaves the Terminal result out" '不含 Terminal' "$m3"
assert_has "domain: the Step 2 pointer measures before asking" '要問下載' "$(printf '%s\n' "$step2" | grep '^- `online_only` 大於 0（而且沒有')"

# spec-example: dropbox-use-skill / a result with files still online-only looks at the domain first
row4="$(printf '%s\n' "$step3" | grep '^| 4 | `exit_code` 是 0 或 2')"
for k in "probe" "startup_failed" "不跑第二次" "Finder" "不論結果有沒有"; do assert_has "domain: the Terminal result row names $k" "$k" "$row4"; done
assert_lacks "domain: the Terminal result row no longer calls stop reasons diagnosis only" "只當作" "$row4"
fb="$(section "### 交給使用者在 Finder 下載")"
for k in "startup_failed" "都不適用" "未驗證" '跑 `probe`' "繼續交接"; do assert_has "domain: the Finder section names $k" "$k" "$fb"; done
x2="$(printf '%s\n' "$step3" | grep '^| 2 | 還有檔案是僅線上')"
assert_eq "domain: the download table has one row for exit 2" 1 "$(printf '%s\n' "$x2" | grep -c .)"
assert_has "domain: that row is the exit 2 row" 'online_only_file=' "$x2"
assert_lacks "domain: the download row for exit 2 has no measurement of its own" "probe" "$x2"
assert_lacks "domain: the fast-failure paragraph has no exemption" "不必再跑" "$ffd"
outside="$( { printf '%s\n' "$step2" | awk '/^### 先看 Dropbox 的 domain/ { exit } { print }'; printf '%s\n' "$step3"; } )"
assert_eq "domain: the section is named four times outside it" 4 "$(printf '%s\n' "$outside" | grep -o '〈先看 Dropbox 的 domain〉' | grep -c .)"
assert_has "domain: the Step 2 pointer names it" '〈先看 Dropbox 的 domain〉' "$(printf '%s\n' "$step2" | grep '^- `online_only` 大於 0（而且沒有')"
assert_has "domain: the fast-failure paragraph names it" '〈先看 Dropbox 的 domain〉' "$ffd"
assert_has "domain: the Terminal result row names it" '〈先看 Dropbox 的 domain〉' "$row4"
assert_has "domain: the Finder section names it" '〈先看 Dropbox 的 domain〉' "$fb"

# spec-example: dropbox-use-skill / the domain row of the verification table
drow="$(rows "$(chapter "## 驗證到哪裡")" | grep 'domain_state=startup_failed')"
assert_eq "domain: exactly one verification row" 1 "$(printf '%s\n' "$drow" | grep -c .)"
for k in "2026-12-17" "27.4" "sqlite_locked" "alive" "沒有實際跑過" "Finder" "未驗證"; do assert_has "domain: the verification row names $k" "$k" "$drow"; done

# spec-example: dropbox-use-skill / the paragraph for a run without a stop reason
nostop="$(printf '%s\n' "$step3" | grep '^輸出沒有 `stopped=`')"
assert_eq "no stop reason: exactly one paragraph" 1 "$(printf '%s\n' "$nostop" | grep -c .)"
for k in "still_online_only_allocated_bytes" "DROPBOX_FIX_READ_MAX" "先問"; do assert_has "no stop reason: the paragraph names $k" "$k" "$nostop"; done
for k in "download-via-terminal" "terminal-result" "terminal-cancel"; do assert_lacks "no stop reason: the paragraph does not name $k" "$k" "$nostop"; done

# spec-example: dropbox-use-skill / the verification table marks read progress as not verified
prow="$(rows "$(chapter "## 驗證到哪裡")" | grep 'st_blocks')"
assert_eq "read progress: one verification row names st_blocks" 1 "$(printf '%s\n' "$prow" | grep -c .)"
assert_has "read progress: the row says it is not verified" "未驗證" "$prow"

# spec-example: dropbox-use-skill / the timeouts paragraph asks before a larger limit
timeouts="$(printf '%s\n' "$step3" | grep '^輸出有 `stopped=timeouts`')"
assert_eq "timeouts: exactly one paragraph" 1 "$(printf '%s\n' "$timeouts" | grep -c .)"
for k in "DROPBOX_FIX_READ_MAX" "先問"; do assert_has "timeouts: the paragraph names $k" "$k" "$timeouts"; done

# spec-example: dropbox-use-skill / the verification table records the measured allocated bytes
arow="$(rows "$(chapter "## 驗證到哪裡")" | grep 'online_only_allocated_bytes')"
assert_eq "allocated bytes: one verification row names online_only_allocated_bytes" 1 "$(printf '%s\n' "$arow" | grep -c .)"
assert_has "allocated bytes: the row says it was measured once" "已實測一次" "$arow"

# spec-example: dropbox-use-skill / the Terminal waiting rule names the longest read
waitline="$(grep '^- `started=yes`、`finished=no`' "$SKILL")"
assert_eq "terminal wait: exactly one line" 1 "$(printf '%s\n' "$waitline" | grep -c .)"
for k in "300 + 180" "3600" "可能會比下載先結束" "通常" "改不了" "shell 設定檔" "匯出" "沒有在真的 Terminal 量過"; do assert_has "terminal wait: the line names $k" "$k" "$waitline"; done
for k in "一律" "DROPBOX_FIX_READ_WAIT" "DROPBOX_FIX_READ_MAX"; do assert_lacks "terminal wait: the line does not name $k" "$k" "$waitline"; done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
