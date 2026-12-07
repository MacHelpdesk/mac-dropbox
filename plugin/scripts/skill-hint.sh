#!/bin/bash
# skill-hint — the plugin's hook script. Tells the model about the dropbox-fix and
# dropbox-use skills at the moment they apply, because the skill listing can omit their
# descriptions.
#
# Usage (hook input JSON on stdin):
#   skill-hint.sh prompt    UserPromptSubmit: a prompt that reports Dropbox stuck or not
#                           syncing gets added context naming mac-dropbox:dropbox-fix;
#                           a prompt that only names Dropbox gets context listing both skills;
#                           any other prompt sent from a Dropbox folder gets context naming
#                           mac-dropbox:dropbox-use
#   skill-hint.sh bash      PreToolUse on Bash: the first command of a session that reads,
#                           copies, moves or archives in a Dropbox folder (also through a
#                           symbolic link into one) is refused once, with a reason naming
#                           mac-dropbox:dropbox-use. A command without a listed verb that
#                           names a Dropbox folder, or runs in one, gets added context and
#                           no permission decision
#   skill-hint.sh read      PreToolUse on Read: a file in a Dropbox folder gets that same
#                           added context, with no permission decision
#
# Prints nothing or exactly one JSON object, and always exits 0: a prompt or a command is
# never blocked because this script failed. Each reminder is given at most once per
# session; a marker file is created before anything is printed, and nothing is printed
# unless that creation succeeded.
#
# Stage one is this file: it exits without starting another process when the raw input
# neither mentions dropbox nor (bash mode) carries a listed verb as a whole word, and the
# path of its mode (cwd for prompt and bash, file_path for read) has no symbolic link
# among its components. It also exits early when the session already has every marker its
# mode could create, unless the input starts a plugin slash command or runs dropbox-fix.sh
# (those have to record their marker). Input that carries \u00 and two hexadecimal digits
# always goes on, because such an escape can hide a letter of those words. Stage two is
# hint.js, which parses the JSON and matches decoded fields only.
#
# Markers: $DROPBOX_FIX_HINT_DIR (the tests set it), else $CLAUDE_PLUGIN_DATA/hints. With
# neither, nothing is printed. One empty file per session and skill. This script never
# deletes a marker: the marker is what keeps a session from being told twice, however
# long the session lives.

set -u

MODE="${1:-}"
case "$MODE" in
  prompt|bash|read) ;;
  *) exit 0 ;;
esac

# Builtins only up to the prefilter: an input that fails it starts no other program.
HERE="${0%/*}"
[ "$HERE" = "$0" ] && HERE=.
INPUT=""
IFS= read -r -d '' INPUT

VERB_RE='(^|[^A-Za-z0-9_]|\\[ntrf])(cp|mv|rsync|ditto|tar|zip|cat|head|tail|less|more|pdftotext|pdfinfo|textutil|unzip|shasum|md5)([^A-Za-z0-9_]|$)'
# Whether the JSON string field $1 holds a path under the home directory with a symbolic
# link among its components, so that a path without the word dropbox can still lead into a
# Dropbox folder. Built-ins only. A link is not followed, nothing outside the home directory
# or under Library/CloudStorage is looked at, and a value written with escapes is skipped.
has_link() { # field
  local re="\"$1\"[[:space:]]*:[[:space:]]*\"([^\"\\\\]*)\"" path rest cur comp
  [ -n "${HOME:-}" ] || return 1
  [[ $INPUT =~ $re ]] || return 1
  path="${BASH_REMATCH[1]}"
  case "$path" in "$HOME"/*) ;; *) return 1 ;; esac
  case "$path/" in */../*) return 1 ;; esac
  rest="${path#"$HOME"/}"
  cur="$HOME"
  while [ -n "$rest" ]; do
    comp="${rest%%/*}"
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
    cur="$cur/$comp"
    case "$cur" in "$HOME"/[Ll]ibrary/[Cc]loud[Ss]torage/*) return 1 ;; esac
    [ -L "$cur" ] && return 0
  done
  return 1
}

NAMED=no
case "$INPUT" in *[Dd][Rr][Oo][Pp][Bb][Oo][Xx]*) NAMED=yes ;; esac
# A path through a symbolic link need not contain the word dropbox, so bash mode also goes
# on for a listed verb as a whole word (a bash built-in, no new process).
VERB=no
[ "$MODE" = bash ] && [[ $INPUT =~ $VERB_RE ]] && VERB=yes

case "$INPUT" in
  *'\u00'[0-9A-Fa-f][0-9A-Fa-f]*) VERB=yes ;;
  *)
    if [ "$NAMED" = no ] && [ "$VERB" = no ]; then
      if [ "$MODE" = read ]; then
        has_link file_path || exit 0
      else
        has_link cwd || exit 0
      fi
    fi
    ;;
esac

if [ -n "${DROPBOX_FIX_HINT_DIR:-}" ]; then
  MARK_DIR="$DROPBOX_FIX_HINT_DIR"
elif [ -n "${CLAUDE_PLUGIN_DATA:-}" ]; then
  MARK_DIR="$CLAUDE_PLUGIN_DATA/hints"
else
  exit 0
fi

# A quick look at the session id, only to skip stage two when there is nothing left to
# say in this session. hint.js reads the real value.
SID_RE='"session_id"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]+)"'
if [[ $INPUT =~ $SID_RE ]]; then
  QUICK="${BASH_REMATCH[1]}"
  # A plugin slash command (at the start of a JSON string value, after any spaces or
  # \n \r \t \f escapes, so a path such as skills/dropbox-use does not match) or a run of dropbox-fix.sh has to reach hint.js to
  # record its marker, so it never takes the quick exit.
  SLASH_RE='"( |\\[nrtf])*/(mac-dropbox:|mac-dropbox-fix:|dropbox-fix|dropbox-use)'
  EXEMPT=no
  [[ $INPUT =~ $SLASH_RE ]] && EXEMPT=yes
  case "$INPUT" in *'dropbox-fix.sh'*) EXEMPT=yes ;; esac
  if [ "$EXEMPT" = no ]; then
    case "$MODE" in
      bash)
        # Without a listed verb only the soft reminder is possible.
        if [ -e "$MARK_DIR/$QUICK.soft" ]; then
          [ "$VERB" = no ] && exit 0
          [ -e "$MARK_DIR/$QUICK.use" ] && exit 0
        fi
        ;;
      read) [ -e "$MARK_DIR/$QUICK.soft" ] && exit 0 ;;
      prompt) [ -e "$MARK_DIR/$QUICK.fix" ] && [ -e "$MARK_DIR/$QUICK.prime" ] && exit 0 ;;
    esac
  fi
fi

# Absolute paths, not PATH: a project-writable PATH entry could stand in for them and read
# the hook input (#11). DROPBOX_FIX_OSASCRIPT exists for the tests.
OSASCRIPT="${DROPBOX_FIX_OSASCRIPT:-/usr/bin/osascript}"
VERDICT_LINE="$(printf '%s' "$INPUT" | "$OSASCRIPT" -l JavaScript "$HERE/hint.js" "$MODE" "${HOME:-}" 2>/dev/null)" || exit 0
VERDICT="${VERDICT_LINE%% *}"
SESSION="${VERDICT_LINE#* }"

case "$SESSION" in
  ''|-|*[!A-Za-z0-9_-]*) exit 0 ;;
esac

# Creates the marker for one skill. Succeeds only when this call created it.
mark() { # fix|use|prime|soft
  /bin/mkdir -p "$MARK_DIR" 2>/dev/null || return 1
  [ -d "$MARK_DIR" ] || return 1
  # noclobber refuses only an existing regular file; a symbolic link or a pipe at the
  # marker path would otherwise count as newly created.
  if [ -e "$MARK_DIR/$SESSION.$1" ] || [ -L "$MARK_DIR/$SESSION.$1" ]; then return 1; fi
  ( set -C; : > "$MARK_DIR/$SESSION.$1" ) 2>/dev/null || return 1
  return 0
}

case "$VERDICT" in
  using-fix) mark fix; [ "$MODE" = prompt ] && mark prime ;;
  using-use) mark use; mark soft; [ "$MODE" = prompt ] && mark prime ;;
  hint-fix)
    [ "$MODE" = prompt ] || exit 0
    mark fix || exit 0
    /bin/cat <<'JSON'
{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"mac-dropbox：這則訊息提到 Dropbox 卡住或不同步。這個 plugin 的 skill `mac-dropbox:dropbox-fix` 會先量測 Dropbox 與 macOS File Provider 的狀態，再對照已知問題的知識庫找出原因；skill 清單裡它的描述可能沒有列出。這則說明每個 session 只出現一次。"}}
JSON
    ;;
  hint-prime)
    [ "$MODE" = prompt ] || exit 0
    mark prime || exit 0
    /bin/cat <<'JSON'
{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"mac-dropbox：這則訊息提到 Dropbox。這個 plugin 有兩個 skill（用 Skill 工具載入；skill 清單裡它們的描述可能沒有列出）：`mac-dropbox:dropbox-fix` 在 Dropbox 卡住、不同步時，量測 Dropbox 與 macOS File Provider 的狀態並找出原因；`mac-dropbox:dropbox-use` 在讀取、複製、搬移或打包 Dropbox 資料夾裡的檔案之前，先量哪些檔案已經在這台 Mac 上。這則說明每個 session 只出現一次。"}}
JSON
    ;;
  hint-cwd)
    [ "$MODE" = prompt ] || exit 0
    mark prime || exit 0
    /bin/cat <<'JSON'
{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"mac-dropbox：目前的工作目錄在 Dropbox 資料夾裡，裡面的檔案可能是僅線上的佔位檔（ls 顯示完整大小，內容還在雲端）。讀取、複製、搬移或打包這些檔案之前，用 Skill 工具載入 `mac-dropbox:dropbox-use`：它先量哪些檔案是僅線上，僅線上的檔可以觸發下載（先問使用者；量到 `materialize_policy` 是 `off` 或 `default` 時這個程序下載不了，照 skill 請使用者下載）。Dropbox 卡住或不同步用 `mac-dropbox:dropbox-fix`。這則說明每個 session 只出現一次。"}}
JSON
    ;;
  hint-soft)
    [ "$MODE" = bash ] || [ "$MODE" = read ] || exit 0
    mark soft || exit 0
    /bin/cat <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","additionalContext":"mac-dropbox：這個工具呼叫碰到 Dropbox 資料夾（指令、工作目錄或要讀的檔案在裡面），沒有被擋下。裡面的檔案可能是僅線上的佔位檔：讀它可能要等下載，也可能失敗（Resource deadlock avoided）。要讀取或處理這些檔案時，用 Skill 工具載入 `mac-dropbox:dropbox-use`：它先量哪些檔案是僅線上，僅線上的檔可以觸發下載（先問使用者；量到 `materialize_policy` 是 `off` 或 `default` 時這個程序下載不了，照 skill 請使用者下載）。這則提醒每個 session 只出現一次。"}}
JSON
    ;;
  hint-use)
    [ "$MODE" = bash ] || exit 0
    mark use || exit 0
    /bin/cat <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"mac-dropbox：這個指令要讀取、複製、搬移或打包 Dropbox 資料夾裡的檔案（也包括經由捷徑進到 Dropbox 資料夾的路徑），這一次沒有執行。Dropbox 資料夾裡的檔案可能是僅線上的佔位檔：ls 顯示完整大小，內容還在雲端；讀它可能要等下載，也可能立刻失敗（Resource deadlock avoided）；拿一批佔位檔去複製或打包，中途斷線就只做了一半。這個 plugin 的 skill `mac-dropbox:dropbox-use`（用 Skill 工具載入）第一步是唯讀的 local-status，量出哪些檔案已經在這台 Mac 上；讀取或動這些檔案之前先載入它。這個擋下每個 session 只發生一次，之後的指令不會再被擋。"}}
JSON
    ;;
esac
exit 0
