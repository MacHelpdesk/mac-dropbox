#!/bin/bash
# Tests for the plugin's hooks: plugin/scripts/skill-hint.sh with plugin/scripts/hint.js,
# and plugin/hooks/hooks.json. Hook input is synthetic JSON built here; the home directory
# is a made-up fixed string that is never created, so no real path appears in this file and
# the input never depends on where the temporary directory is. Markers go to a temporary
# directory per case.
# Every test is tagged with the spec Example it checks: `spec-example: <capability> / <title>`.
#
# Usage: bash tests/test_hooks.sh   (from the repo root)

set -u

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$REPO_ROOT/plugin/scripts/skill-hint.sh"
HOOKS="$REPO_ROOT/plugin/hooks/hooks.json"

TMPD="$(mktemp -d "${TMPDIR:-/tmp}/hooks-test.XXXXXX")" || exit 2
trap 'rm -rf "$TMPD"' EXIT
# The home string goes into the cwd and transcript_path fields of the synthetic input, so
# it must contain neither the word the prefilter looks for nor a listed verb.
THOME="/hooktest/h"
DBX="$THOME/Library/CloudStorage/Dropbox"
TRANSCRIPT="$THOME/.claude/projects/-tmp-x/t.jsonl"

pass=0
fail=0
n=0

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

# The markers session s1 has, space separated.
markers() { (cd "$MARK" && ls -1 | sed -n 's/^s1\.//p' | sort | tr '\n' ' ' | sed 's/ $//'); }

# A new, empty marker directory.
fresh() { n=$((n + 1)); MARK="$TMPD/mark.$n"; mkdir -p "$MARK"; }

# Escapes backslash, double quote and line break for a JSON string.
LINE_BREAK='
'
jesc() {
  local s
  s="$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"
  s="${s//$LINE_BREAK/\\n}"
  s="${s//$(printf '\t')/\\t}"
  printf '%s' "${s//$(printf '\f')/\\f}"
}

prompt_json() { # session prompt cwd [transcript]
  printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"%s"}' \
    "$(jesc "$1")" "$(jesc "${4:-$TRANSCRIPT}")" "$(jesc "$3")" "$(jesc "$2")"
}

bash_json() { # session command cwd [description] [transcript]
  printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"%s","description":"%s"}}' \
    "$(jesc "$1")" "$(jesc "${5:-$TRANSCRIPT}")" "$(jesc "$3")" "$(jesc "$2")" "$(jesc "${4:-run a command}")"
}

# Runs the hook script. Sets OUT (stdout) and RC.
run() { # mode json
  OUT="$(printf '%s' "$2" | HOME="$THOME" DROPBOX_FIX_HINT_DIR="$MARK" /bin/bash "$SCRIPT" "$1" 2>/dev/null)"
  RC=$?
}

# What the output is: hint, prime, cwd, soft, nothing, or other (deny: must never appear).
kind() {
  if [ -z "$OUT" ]; then echo nothing; return; fi
  case "$OUT" in
    *'"hookEventName":"UserPromptSubmit"'*'工作目錄'*'mac-dropbox:dropbox-use'*) echo cwd ;;
    *'"hookEventName":"UserPromptSubmit"'*'mac-dropbox:dropbox-use'*) echo prime ;;
    *'"hookEventName":"UserPromptSubmit"'*'mac-dropbox:dropbox-fix'*) echo hint ;;
    *'"permissionDecision":"deny"'*'mac-dropbox:dropbox-use'*)        echo deny ;;
    *permissionDecision*) echo other ;;
    *'"hookEventName":"PreToolUse"'*'"additionalContext"'*'mac-dropbox:dropbox-use'*) echo soft ;;
    *) echo other ;;
  esac
}

# One JSON object, readable by the engine that ships with macOS.
is_json_object() {
  printf '%s' "$OUT" | osascript -l JavaScript -e '
    ObjC.import("Foundation");
    var d = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
    var s = ObjC.unwrap($.NSString.alloc.initWithDataEncoding(d, $.NSUTF8StringEncoding));
    var o = JSON.parse(s);
    (o !== null && typeof o === "object" && !(o instanceof Array)) ? "yes" : "no";' 2>/dev/null
}

prompt_case() { # expected prompt
  fresh
  run prompt "$(prompt_json s1 "$2" "$THOME")"
  assert_eq "prompt [$2] -> $1" "$1/0" "$(kind)/$RC"
}

bash_case() { # expected command cwd
  fresh
  run bash "$(bash_json s1 "$2" "$3")"
  assert_eq "bash [$2] -> $1" "$1/0" "$(kind)/$RC"
}

# --- spec-example: skill-trigger-hooks / prompts and hints
prompt_case hint    '但現在dropbox沒同步欸'
prompt_case hint    'Dropbox 卡住了'
prompt_case hint    'My Dropbox is not syncing'
prompt_case hint    'Dropbox 很吃 CPU'
prompt_case prime   '把報告放到 Dropbox'
prompt_case prime   'Dropbox 裡的不動產估價表幫我整理一下'
prompt_case hint    'Dropbox 的同步數字一直不動'
prompt_case nothing 'build 卡住了'

fresh
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")"
assert_eq "prompt hint is one JSON object" "yes" "$(is_json_object)"

# --- spec-example: skill-trigger-hooks / prime once per session
fresh
run prompt "$(prompt_json s1 '把報告放到 Dropbox' "$THOME")";  k1="$(kind)"
assert_eq "prime hint is one JSON object" "yes" "$(is_json_object)"
run prompt "$(prompt_json s1 'Dropbox 裡還有一份' "$THOME")";  k2="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")";      k3="$(kind)"
assert_eq "prime: once per session, then the stuck hint" "prime nothing hint" "$k1 $k2 $k3"

# --- spec-example: skill-trigger-hooks / slash command before a Dropbox prompt
fresh
run prompt "$(prompt_json s1 '/mac-dropbox:dropbox-use ~/Dropbox/a' "$THOME")"; k1="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 裡的報告' "$THOME")";                          k2="$(kind)"
assert_eq "prime: a slash command silences it" "nothing nothing" "$k1 $k2"

# --- spec-example: skill-trigger-hooks / commands and decisions
bash_case soft    'cp -R ~/Library/CloudStorage/Dropbox/a /tmp/b' "$THOME"
bash_case soft    'mv ~/Dropbox/x ~/Dropbox/y'                    "$THOME"
bash_case soft    'tar czf /tmp/a.tgz notes'                      "$DBX/work"
bash_case soft    'tar czf /tmp/a.tgz notes'                      "/Volumes/x/Library/CloudStorage/Dropbox/w"
bash_case soft    'rsync -a "$HOME/Dropbox/a/" /tmp/a/'           "$THOME"
bash_case soft    "ditto $THOME/Dropbox/a /tmp/a"                 "$THOME"
bash_case soft    'cd ~/Dropbox; tar czf /tmp/a.tgz notes'        "$THOME"
bash_case soft    '(cd ~/Dropbox; zip -r /tmp/a.zip x)'           "$THOME"
bash_case soft    'SRC=$HOME/Dropbox; cp -R $SRC /tmp/a'          "$THOME"
bash_case soft    'bash -c "cp -R ~/Dropbox/a /tmp/a"'            "$THOME"
bash_case soft    '/bin/cp -R ~/Dropbox/a /tmp/a'                 "$THOME"
bash_case soft    'ls ~/Dropbox/tar'                              "$THOME"
bash_case soft    'ls ~/Library/CloudStorage/Dropbox'             "$THOME"
bash_case nothing 'cp a.txt b.txt'                                "$THOME"
bash_case soft    'scp ~/Dropbox/x host:'                         "$THOME"

# --- spec-example: skill-trigger-hooks / reading commands
bash_case soft    'cat ~/Dropbox/a.txt'                              "$THOME"
bash_case soft    'pdftotext ~/Library/CloudStorage/Dropbox/r.pdf -' "$THOME"
bash_case soft    'head -5 notes.txt'                                "$DBX/work"
bash_case soft    'shasum -a 256 ~/Dropbox/a.zip'                    "$THOME"
bash_case nothing 'cat a.txt'                                        "$THOME"
bash_case soft    'open ~/Dropbox/a.pdf'                             "$THOME"
bash_case soft    'grep x ~/Dropbox/a.txt'                           "$THOME"

# --- spec-example: skill-trigger-hooks / links into a Dropbox folder
# A real tree under the temporary directory: the decision resolves symbolic links.
LD="$TMPD/links"
mkdir -p "$LD/Library/CloudStorage/Dropbox/proj"
printf 'x\n' > "$LD/Library/CloudStorage/Dropbox/proj/a.txt"
ln -s "$LD/Library/CloudStorage/Dropbox/proj" "$LD/link"
# Only paths under the home directory are resolved, so this tree is the home directory here.
link_case() { # expected command cwd
  fresh
  OUT="$(printf '%s' "$(bash_json s1 "$2" "$3")" | HOME="$LD" DROPBOX_FIX_HINT_DIR="$MARK" /bin/bash "$SCRIPT" bash 2>/dev/null)"; RC=$?
  assert_eq "link [$2] -> $1" "$1/0" "$(kind)/$RC"
}
link_case soft    "cat $LD/link/a.txt"                "$LD"
link_case soft    "pdftotext $LD/link/missing.pdf -"  "$LD"
link_case soft    'cat a.txt'                         "$LD/link"
link_case soft    'cat link/a.txt'                    "$LD"
link_case soft    'cat ~/link/a.txt'                  "$LD"
link_case nothing "ls $LD/link"                       "$LD"
link_case nothing "cat $LD/../links/link/a.txt"       "$LD"
# Outside the home directory nothing is looked up, so the same link does not count there.
bash_case nothing "cat $LD/link/a.txt"                "$THOME"

fresh
run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"
assert_eq "bash reminder is one JSON object" "yes" "$(is_json_object)"
assert_has "bash reminder says it happens once per session" "session" "$OUT"

# --- spec-example: skill-trigger-hooks / same session twice, then another session
fresh
seq_out=""
run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; seq_out="$(kind)"
run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; seq_out="$seq_out $(kind)"
run bash "$(bash_json s2 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "bash: s1, s1, s2" "soft nothing soft" "$seq_out"

# --- spec-example: skill-trigger-hooks / prompt hint repeats in no session
fresh
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")"; seq_out="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "prompt: s1, s1" "hint nothing" "$seq_out"

# --- spec-example: skill-trigger-hooks / an old marker survives another session
fresh
run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; seq_out="$(kind)"
touch -t 202501010000 "$MARK/s1.use"
run bash "$(bash_json s2 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; seq_out="$seq_out $(kind)"
run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "old marker: s1, s2 after s1's marker is dated 2025, s1" "soft soft nothing" "$seq_out"
assert_eq "old marker: s1's marker file still exists" "yes" "$([ -e "$MARK/s1.use" ] && echo yes || echo no)"

# --- spec-example: skill-trigger-hooks / marker path is a symbolic link
fresh
ln -s /dev/null "$MARK/s1.use"
run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"
assert_eq "marker path is a symbolic link to /dev/null" "nothing/0" "$(kind)/$RC"

# --- spec-example: skill-trigger-hooks / marker directory sources
SRC_MATCH="$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"
DATA="$TMPD/data"; mkdir -p "$DATA"
OUT="$(printf '%s' "$SRC_MATCH" | env -u DROPBOX_FIX_HINT_DIR HOME="$THOME" CLAUDE_PLUGIN_DATA="$DATA" /bin/bash "$SCRIPT" bash 2>/dev/null)"; RC=$?
assert_eq "marker dir: CLAUDE_PLUGIN_DATA only" "soft/0" "$(kind)/$RC"
assert_eq "marker dir: marker is hints/s1.use under CLAUDE_PLUGIN_DATA" "yes" "$([ -e "$DATA/hints/s1.use" ] && echo yes || echo no)"
EMPTY_TMP="$TMPD/emptytmp"; mkdir -p "$EMPTY_TMP"
OUT="$(printf '%s' "$SRC_MATCH" | env -u DROPBOX_FIX_HINT_DIR -u CLAUDE_PLUGIN_DATA HOME="$THOME" TMPDIR="$EMPTY_TMP" /bin/bash "$SCRIPT" bash 2>/dev/null)"; RC=$?
assert_eq "marker dir: neither variable set" "nothing/0" "$(kind)/$RC"
assert_eq "marker dir: neither variable set, nothing written to the temporary directory" "" "$(ls -A "$EMPTY_TMP")"

# --- spec-example: skill-trigger-hooks / failure inputs
MATCH="$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"

fresh
run bash 'not json but dropbox cp'
assert_eq "failure: stdin is not JSON" "nothing/0" "$(kind)/$RC"

fresh
STUB_FAIL="$TMPD/stub-fail"; mkdir -p "$STUB_FAIL"
printf '#!/bin/bash\nexit 1\n' > "$STUB_FAIL/osascript"; chmod +x "$STUB_FAIL/osascript"
OUT="$(printf '%s' "$MATCH" | HOME="$THOME" DROPBOX_FIX_HINT_DIR="$MARK" DROPBOX_FIX_OSASCRIPT="$STUB_FAIL/osascript" /bin/bash "$SCRIPT" bash 2>/dev/null)"; RC=$?
assert_eq "failure: osascript exits 1" "nothing/0" "$(kind)/$RC"

fresh
rmdir "$MARK"; : > "$MARK"
run bash "$MATCH"
assert_eq "failure: marker directory is a regular file" "nothing/0" "$(kind)/$RC"
rm -f "$MARK"

fresh
run bash "{\"cwd\":\"$THOME\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"cp -R ~/Dropbox/a /tmp/a\"}}"
assert_eq "failure: no session_id" "nothing/0" "$(kind)/$RC"

fresh
run bash "$(bash_json '../x' 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"
assert_eq "failure: session_id is ../x" "nothing/0" "$(kind)/$RC"
assert_eq "failure: session_id ../x wrote nothing outside the marker directory" "" "$(ls "$TMPD" | grep -x 'x.use')"

fresh
run other "$MATCH"
assert_eq "failure: unknown mode" "nothing/0" "$(kind)/$RC"

# --- spec-example: skill-trigger-hooks / local-status before a copy
fresh
run bash "$(bash_json s1 'bash /p/scripts/dropbox-fix.sh local-status ~/Dropbox/a' "$THOME")"; seq_out="$(kind)"
run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "in use: local-status, then cp" "nothing nothing" "$seq_out"

fresh
run bash "$(bash_json s1 'bash /p/scripts/dropbox-fix.sh download ~/Dropbox/a' "$THOME")"
assert_eq "in use: the skill's own download is never refused" "nothing/0" "$(kind)/$RC"

fresh
run bash "$(bash_json s1 '/bin/bash /p/scripts/dropbox-fix.sh probe' "$THOME")"; seq_out="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "in use: probe, then a stuck prompt" "nothing nothing" "$seq_out"

# --- spec-example: skill-trigger-hooks / slash command before a stuck prompt
fresh
run prompt "$(prompt_json s1 '/mac-dropbox:dropbox-fix' "$THOME")"; seq_out="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "in use: slash command, then a stuck prompt" "nothing nothing" "$seq_out"

fresh
run prompt "$(prompt_json s1 '/dropbox-use ~/Dropbox/a' "$THOME")"; seq_out="$(kind)"
run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "in use: /dropbox-use, then cp" "nothing nothing" "$seq_out"

# --- spec-example: skill-trigger-hooks / script name as an argument
fresh
run bash "$(bash_json s1 'tar -czf /tmp/b.tgz ~/Dropbox/dropbox-fix.sh ~/Dropbox/data' "$THOME")"; seq_out="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "script as argument: tar of a file with that name, then a stuck prompt" "soft hint" "$seq_out"

fresh
run bash "$(bash_json s1 'S=/p/scripts/dropbox-fix.sh; bash "$S" probe' "$THOME")"; seq_out="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "script assigned to a variable, then a stuck prompt" "nothing nothing" "$seq_out"

fresh
run bash "$(bash_json s1 'cd /p && DROPBOX_FIX_READ_WAIT=5 /bin/bash scripts/dropbox-fix.sh probe' "$THOME")"; seq_out="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "script run after cd and an environment assignment, then a stuck prompt" "nothing nothing" "$seq_out"

fresh
run bash "$(bash_json s1 'S=/p/scripts/dropbox-fix.sh; "$S" local-status ~/Dropbox/a' "$THOME")"; seq_out="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$THOME")"; seq_out="$seq_out $(kind)"
assert_eq "variable run of local-status leaves the stuck hint available" "nothing hint" "$seq_out"

# --- spec-example: skill-trigger-hooks / variable run before a copy
then_cp() { # expected-pair name first-command
  fresh
  run bash "$(bash_json s1 "$3" "$THOME")"; seq_out="$(kind)"
  run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; seq_out="$seq_out $(kind)"
  assert_eq "then cp: $2" "$1" "$seq_out"
}
NL='
'
then_cp "nothing nothing" "variable, quoted run, local-status" 'S=/p/scripts/dropbox-fix.sh; "$S" local-status ~/Dropbox/a'
then_cp "nothing nothing" "quoted assignment, bash run, download" 'S="${CLAUDE_PLUGIN_ROOT}/scripts/dropbox-fix.sh"; bash "$S" download ~/Dropbox/a'
then_cp "nothing nothing" "quoted path with a space" 'bash "/p/with space/scripts/dropbox-fix.sh" local-status ~/Dropbox/a'
then_cp "nothing nothing" "comment line, line break, then the script" "# measure first${NL}bash /p/scripts/dropbox-fix.sh local-status ~/Dropbox/a"

# --- spec-example: skill-trigger-hooks / terminal subcommands belong to dropbox-use
then_cp "nothing nothing" "download-via-terminal belongs to dropbox-use" 'bash /p/scripts/dropbox-fix.sh download-via-terminal ~/Dropbox/a'
then_cp "nothing nothing" "terminal-result belongs to dropbox-use" 'bash /p/scripts/dropbox-fix.sh terminal-result abcd1234'
then_cp "nothing nothing" "terminal-cancel belongs to dropbox-use" 'bash /p/scripts/dropbox-fix.sh terminal-cancel abcd1234'
then_cp "nothing soft"    "variable run of probe belongs to the other skill" 'S=/p/scripts/dropbox-fix.sh; "$S" probe'

# --- spec-example: skill-trigger-hooks / fields that do not count
fresh
run bash "$(bash_json s1 'cp a.txt b.txt' "$THOME" 'cp files from ~/Dropbox')"
assert_eq "fields: Dropbox only in the description" "nothing/0" "$(kind)/$RC"

fresh
run bash "$(bash_json s1 'cp a.txt b.txt' "$THOME" 'copy' "$THOME/.claude/projects/-x-Library-CloudStorage-Dropbox-w/t.jsonl")"
assert_eq "fields: Dropbox only in transcript_path" "nothing/0" "$(kind)/$RC"

fresh
run prompt "$(prompt_json s1 'build 卡住了' "$DBX/work")"
assert_eq "fields: a Dropbox cwd gets the cwd reminder, not the stuck hint" "cwd/0" "$(kind)/$RC"

fresh
run prompt "{\"session_id\":\"s1\",\"cwd\":\"$THOME\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"Dropbox \\u6c92\\u540c\\u6b65\"}"
assert_eq "fields: prompt written with \\u escapes" "hint/0" "$(kind)/$RC"

fresh
run prompt "{\"session_id\":\"s1\",\"cwd\":\"$THOME\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"\\u0044\\u0072\\u006f\\u0070\\u0062\\u006f\\u0078 卡住了\"}"
assert_eq "fields: prompt with the word Dropbox written as escapes" "hint/0" "$(kind)/$RC"

fresh
run bash "{\"session_id\":\"s1\",\"cwd\":\"$THOME\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"\\u0063\\u0070 -R ~/\\u0044\\u0072\\u006f\\u0070\\u0062\\u006f\\u0078/a /tmp/a\"}}"
assert_eq "fields: command with cp and Dropbox written as escapes" "soft/0" "$(kind)/$RC"

# --- spec-example: skill-trigger-hooks / osascript invocations counted by a stub
STUB_COUNT="$TMPD/stub-count"; mkdir -p "$STUB_COUNT"
REAL_OSA="$(command -v osascript)"
printf '#!/bin/bash\necho x >> "%s/count"\nexec "%s" "$@"\n' "$STUB_COUNT" "$REAL_OSA" > "$STUB_COUNT/osascript"
chmod +x "$STUB_COUNT/osascript"

count_case() { # expected mode json name
  fresh
  rm -f "$STUB_COUNT/count"
  printf '%s' "$3" | HOME="$THOME" DROPBOX_FIX_HINT_DIR="$MARK" DROPBOX_FIX_OSASCRIPT="$STUB_COUNT/osascript" /bin/bash "$SCRIPT" "$2" >/dev/null 2>&1
  local c=0
  [ -f "$STUB_COUNT/count" ] && c="$(wc -l < "$STUB_COUNT/count" | tr -d ' ')"
  assert_eq "cost: $4 -> osascript runs $1" "$1" "$c"
}

count_case 0 bash   "$(bash_json s1 'git status' "$THOME")"            "git status at home"
count_case 1 bash   "$(bash_json s1 'ls' "$DBX/work" 'list')"          "ls inside the Dropbox folder"
count_case 0 prompt "$(prompt_json s1 'hello' "$THOME")"               "prompt hello"
count_case 0 prompt "$(prompt_json s1 'fix the \usepackage line' "$THOME")" "prompt with a literal backslash-u"
count_case 1 prompt "$(prompt_json s1 'hello' "$DBX/work")"            "prompt hello inside the Dropbox folder"
count_case 1 bash   "$(bash_json s1 'cp ~/Dropbox/a /tmp/a' "$THOME")" "cp from Dropbox"
count_case 1 bash   "$(bash_json s1 'cat /tmp/x' "$THOME")"           "cat with no Dropbox in the input"
count_case 0 bash   "$(bash_json s1 'concat x' "$THOME")"             "a verb inside a longer word"
# With the session's use marker in place, a matching command ends before osascript.
fresh
rm -f "$STUB_COUNT/count"; : > "$MARK/s1.use"
printf '%s' "$(bash_json s1 'cat ~/Dropbox/a' "$THOME")" | HOME="$THOME" DROPBOX_FIX_HINT_DIR="$MARK" DROPBOX_FIX_OSASCRIPT="$STUB_COUNT/osascript" /bin/bash "$SCRIPT" bash >/dev/null 2>&1
c=0; [ -f "$STUB_COUNT/count" ] && c="$(wc -l < "$STUB_COUNT/count" | tr -d ' ')"
assert_eq "cost: cat from Dropbox after the use marker -> osascript runs 0" 0 "$c"

# --- spec-example: skill-trigger-hooks / hooks.json contents
hooks_lines="$(osascript -l JavaScript -e '
  ObjC.import("Foundation");
  function run(argv) {
    var s = ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSUTF8StringEncoding, null));
    var o = JSON.parse(s), lines = [], ev, i, j, g, h;
    var names = Object.keys(o.hooks).sort();
    lines.push("events=" + names.join(","));
    for (ev = 0; ev < names.length; ev++) {
      for (i = 0; i < o.hooks[names[ev]].length; i++) {
        g = o.hooks[names[ev]][i];
        for (j = 0; j < g.hooks.length; j++) {
          h = g.hooks[j];
          lines.push([names[ev], g.matcher === undefined ? "-" : g.matcher, h.type, h.timeout, h.command].join("|"));
        }
      }
    }
    return lines.join("\n");
  }' "$HOOKS" 2>/dev/null)"
assert_eq "hooks.json: exactly two events" "events=PreToolUse,UserPromptSubmit" "$(printf '%s\n' "$hooks_lines" | sed -n '1p')"
assert_eq "hooks.json: three hook entries" "3" "$(printf '%s\n' "$hooks_lines" | sed '1d' | grep -c .)"
assert_eq "hooks.json: PreToolUse entry for Bash" \
  'PreToolUse|Bash|command|10|/bin/bash "${CLAUDE_PLUGIN_ROOT}/scripts/skill-hint.sh" bash' \
  "$(printf '%s\n' "$hooks_lines" | grep '^PreToolUse|Bash|')"
assert_eq "hooks.json: PreToolUse entry for Read" \
  'PreToolUse|Read|command|10|/bin/bash "${CLAUDE_PLUGIN_ROOT}/scripts/skill-hint.sh" read' \
  "$(printf '%s\n' "$hooks_lines" | grep '^PreToolUse|Read|')"
assert_eq "hooks.json: UserPromptSubmit entry" \
  'UserPromptSubmit|-|command|10|/bin/bash "${CLAUDE_PLUGIN_ROOT}/scripts/skill-hint.sh" prompt' \
  "$(printf '%s\n' "$hooks_lines" | grep '^UserPromptSubmit|')"

# --- spec-example: skill-trigger-hooks / disclosure strings
readme_section="$(awk '
  /^## / { if (found) exit; buf = "" }
  { buf = buf $0 "\n" }
  /UserPromptSubmit/ { found = 1 }
  END { if (found) printf "%s", buf }
' "$REPO_ROOT/README.md")"
assert_has "disclosure: README section names UserPromptSubmit" "UserPromptSubmit" "$readme_section"
assert_has "disclosure: the same README section names PreToolUse" "PreToolUse" "$readme_section"
assert_has "disclosure: the same README section states the once-per-session limit" "每個 session 最多" "$readme_section"
manifest_desc="$(grep '"description"' "$REPO_ROOT/plugin/.claude-plugin/plugin.json")"
assert_has "disclosure: manifest description mentions the hooks" "hook" "$manifest_desc"
assert_has "disclosure: manifest description says a script starts on every prompt, Bash command and Read" "每則訊息、每個 Bash 指令與每次 Read" "$manifest_desc"
for f in CLAUDE.md plugin/skills/dropbox-fix/SKILL.md plugin/skills/dropbox-use/SKILL.md; do
  assert_has "disclosure: $f says a script starts on every prompt, Bash command and Read" "每則訊息、每個 Bash 指令與每次 Read" "$(cat "$REPO_ROOT/$f")"
done
for s in dropbox-fix dropbox-use; do
  table="$(awk '/^## 驗證到哪裡/ { on = 1; next } on && /^## / { exit } on' "$REPO_ROOT/plugin/skills/$s/SKILL.md" | grep '^|')"
  assert_has "disclosure: $s verification table has a hook row" "hook" "$table"
done

# --- spec-example: skill-trigger-hooks / verbs after a line break and markers recorded after a quick-exit state
NL_TAB="$(printf '\t')"
bash_case soft "echo hi${LINE_BREAK}cp ~/Dropbox/a /tmp/b" "$THOME"
bash_case soft "x=1;${NL_TAB}cat ~/Dropbox/a.txt"         "$THOME"
fresh; : > "$MARK/s1.fix"; : > "$MARK/s1.prime"
run prompt "$(prompt_json s1 '/mac-dropbox:dropbox-use ~/Dropbox/a' "$THOME")"
assert_eq "quick exit: slash command after fix and prime records use" "nothing fix prime use" "$(kind) $(markers)"
fresh; : > "$MARK/s1.use"
run bash "$(bash_json s1 'bash dropbox-fix.sh probe' "$THOME")"
assert_eq "quick exit: dropbox-fix.sh after use records fix" "nothing fix use" "$(kind) $(markers)"
fresh
run bash "$(bash_json s1 'bash dropbox-fix.sh probe' "$THOME")"
assert_eq "bash: dropbox-fix.sh records fix but not prime" "nothing fix" "$(kind) $(markers)"

# --- spec-example: skill-trigger-hooks / a link that leaves the home directory
H2="$TMPD/home2"; O2="$TMPD/outside2"
mkdir -p "$H2" "$O2/Library/CloudStorage/Dropbox/p"
printf 'x\n' > "$O2/Library/CloudStorage/Dropbox/p/a.txt"
ln -s "$O2/Library/CloudStorage/Dropbox/p" "$H2/out"
fresh
OUT="$(printf '%s' "$(bash_json s1 "cat $H2/out/a.txt" "$H2")" | HOME="$H2" DROPBOX_FIX_HINT_DIR="$MARK" /bin/bash "$SCRIPT" bash 2>/dev/null)"; RC=$?
assert_eq "link leaving home -> nothing" "nothing/0" "$(kind)/$RC"

# --- spec-example: skill-trigger-hooks / link targets with `..`, links to the home directory, loops and long commands
H3="$TMPD/home3"
mkdir -p "$H3/Library/CloudStorage/Dropbox/proj" "$H3/Documents" "$TMPD/outside/Library/CloudStorage/Dropbox/p"
printf 'x\n' > "$H3/Library/CloudStorage/Dropbox/proj/a.txt"
ln -s ../Library/CloudStorage/Dropbox/proj "$H3/Documents/rel"
ln -s "$H3" "$H3/homelink"
ln -s ../../outside/Library/CloudStorage/Dropbox/p "$H3/Documents/esc"
ln -s lb "$H3/la"; ln -s la "$H3/lb"
LONGWORD="$(printf '%9000s' '' | tr ' ' a)"
h3_case() { # expected command
  fresh
  # A link loop that is not cut off would hang here; the alarm turns that into a failure.
  OUT="$(printf '%s' "$(bash_json s1 "$2" "$H3")" | HOME="$H3" DROPBOX_FIX_HINT_DIR="$MARK" perl -e 'alarm shift; exec @ARGV' 20 /bin/bash "$SCRIPT" bash 2>/dev/null)"; RC=$?
  label="${2//$H3/H}"; label="${label//$LONGWORD/<9000 letters>}"
  assert_eq "link: $label -> $1" "$1/0" "$(kind)/$RC"
}
h3_case soft    "cat $H3/Documents/rel/a.txt"
h3_case soft    "cat $H3/homelink/Documents/rel/a.txt"
h3_case nothing "cat $H3/Documents/esc/a.txt"
h3_case nothing "cat $H3/la/a.txt"
h3_case nothing "cat $LONGWORD $H3/Documents/rel/a.txt"
h3_case nothing "cat $H3/Documents/../Documents/rel/a.txt"

# --- spec-example: skill-trigger-hooks / the cwd of a long command is still looked at
fresh
OUT="$(printf '%s' "$(bash_json s1 "cat $LONGWORD a.txt" "$H3/Documents/rel")" | HOME="$H3" DROPBOX_FIX_HINT_DIR="$MARK" perl -e 'alarm shift; exec @ARGV' 20 /bin/bash "$SCRIPT" bash 2>/dev/null)"; RC=$?
assert_eq "link: long command, cwd a link into Dropbox -> reminder" "soft/0" "$(kind)/$RC"

# --- spec-example: skill-trigger-hooks / quick-exit exemption and the form-feed boundary
ex_case() { # name mode json markers-before expected-kind expected-markers expected-count
  fresh
  local m; for m in $4; do : > "$MARK/s1.$m"; done
  rm -f "$STUB_COUNT/count"
  OUT="$(printf '%s' "$3" | HOME="$THOME" DROPBOX_FIX_HINT_DIR="$MARK" DROPBOX_FIX_OSASCRIPT="$STUB_COUNT/osascript" /bin/bash "$SCRIPT" "$2" 2>/dev/null)"
  local c=0; [ -f "$STUB_COUNT/count" ] && c="$(wc -l < "$STUB_COUNT/count" | tr -d ' ')"
  assert_eq "exemption: $1" "$5 / $6 / $7" "$(kind) / $(markers) / $c"
}
FF="$(printf '\f')"
ex_case "/dropbox-use after fix and prime records use" prompt "$(prompt_json s1 '/dropbox-use ~/Dropbox/a' "$THOME")" "fix prime" nothing "fix prime use" 1
ex_case "/dropbox-fix after prime and use records fix"  prompt "$(prompt_json s1 '/dropbox-fix' "$THOME")" "prime use" nothing "fix prime use" 1
ex_case "a cwd under skills/dropbox-use takes the quick exit" bash "$(bash_json s1 'cat notes.txt' "$THOME/skills/dropbox-use")" "use" nothing "use" 0
ex_case "the new prefix /mac-dropbox: records use" prompt "$(prompt_json s1 '/mac-dropbox:dropbox-use ~/Dropbox/a' "$THOME")" "fix prime" nothing "fix prime use" 1
ex_case "the old prefix /mac-dropbox-fix: still records use" prompt "$(prompt_json s1 '/mac-dropbox-fix:dropbox-use ~/Dropbox/a' "$THOME")" "fix prime" nothing "fix prime use" 1
ex_case "a slash command after a leading space records use" prompt "$(prompt_json s1 ' /dropbox-use ~/Dropbox/a' "$THOME")" "fix prime" nothing "fix prime use" 1
ex_case "a verb after a form feed is reminded" bash "$(bash_json s1 "x=1;${FF}cat ~/Dropbox/a.txt" "$THOME")" "" soft "use" 1

# --- spec-example: skill-trigger-hooks / walking inside Library/CloudStorage and other link-walk cases
ln -s "$H3/Library/CloudStorage/Dropbox/proj" "$H3/Documents/abs2"
ln -s ../Library/CloudStorage/Dropbox/proj/../../../../.. "$H3/Documents/out2"
ln -s ../Library/CloudStorage/OtherDrive/x "$H3/Documents/gd"
ln -s ../Library/CloudStorage/OtherDrive/../Dropbox/proj "$H3/Documents/gd2"
h3_case soft    "cat $H3/Documents/abs2/a.txt"
h3_case soft    "cat $H3/./Documents/rel/a.txt"
h3_case soft    "cat $H3//Documents/rel/a.txt"
h3_case nothing "cat $H3/Documents/out2/a.txt"
h3_case nothing "cat $H3/Documents/gd/a.txt"
h3_case nothing "cat $H3/Documents/gd2/a.txt"
mkdir -p "$H3/Library/CloudStorage/Dropbox-Personal/p"
ln -s ../Library/CloudStorage/Dropbox/proj/../../../../Documents "$H3/Documents/back"
ln -s ../Library/CloudStorage/Dropbox-Personal/p "$H3/Documents/pers"
h3_case nothing "cat $H3/Documents/back/a.txt"
h3_case soft    "cat $H3/Documents/pers/a.txt"
mkdir -p "$H3/Library/CloudStorage/OtherDrive"; ln -s ../Dropbox/proj "$H3/Library/CloudStorage/OtherDrive/L"
h3_case nothing "cat $H3/library/cloudstorage/OtherDrive/L/a.txt"

# --- spec-example: skill-trigger-hooks / quoted, escaped, wildcard and letter-case forms
bash_case soft '"/bin/cp" ~/Dropbox/a /tmp/a' "$THOME"
bash_case soft '\cp ~/Dropbox/a /tmp/a'       "$THOME"
bash_case soft 'cat ~/Dropbox*'                "$THOME"
bash_case soft 'cat ~/dropbox/a.txt'           "$THOME"

# --- spec-example: skill-trigger-hooks / the script run through a shell's -c
ex_case "bash -c runs the script: use" bash "$(bash_json s1 'bash -c "dropbox-fix.sh local-status ~/Dropbox/a"' "$THOME")" "" nothing "use" 1
ex_case "sh -c runs the script: fix" bash "$(bash_json s1 "sh -c 'dropbox-fix.sh probe'" "$THOME")" "" nothing "fix" 1

bash_case soft "sh -c 'cp ~/Dropbox/a /tmp' dropbox-fix.sh" "$THOME"
bash_case soft "bash -c 'cp ~/Dropbox/a dropbox-fix.sh'"    "$THOME"
bash_case nothing 'grep "cat" notes.txt'                   "$THOME"
bash_case soft    "git commit -m 'fix cat' -- ~/Dropbox/a" "$THOME"

# --- spec-example: skill-trigger-hooks / PATH does not choose the program
fresh
rm -f "$STUB_COUNT/count"
OUT="$(printf '%s' "$(bash_json s1 'cat ~/Dropbox/a' "$THOME")" | HOME="$THOME" DROPBOX_FIX_HINT_DIR="$MARK" PATH="$STUB_COUNT:$PATH" /bin/bash "$SCRIPT" bash 2>/dev/null)"
c=0; [ -f "$STUB_COUNT/count" ] && c="$(wc -l < "$STUB_COUNT/count" | tr -d ' ')"
assert_eq "path: an osascript early in PATH is not run" "0 soft" "$c $(kind)"

# --- reminders added for #37.
read_json() { # session file_path cwd
  printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"file_path":"%s"}}' \
    "$(jesc "$1")" "$(jesc "$TRANSCRIPT")" "$(jesc "$3")" "$(jesc "$2")"
}
run_in() { # home mode json
  OUT="$(printf '%s' "$3" | HOME="$1" DROPBOX_FIX_HINT_DIR="$MARK" /bin/bash "$SCRIPT" "$2" 2>/dev/null)"; RC=$?
}
# A tree whose links lead into a Dropbox folder, with link names that do not contain the word.
H4="$TMPD/home4"
mkdir -p "$H4/Library/CloudStorage/Dropbox/proj" "$H4/plain"
ln -s "$H4/Library/CloudStorage/Dropbox/proj" "$H4/shortcut"
ln -s "$H4/Library/CloudStorage/Dropbox/proj" "$H4/研究 資料"

says_decision() { case "$OUT" in *permissionDecision*) echo yes ;; *) echo no ;; esac; }

# --- spec-example: skill-trigger-hooks / working directory reminders
cwd_case() { # expected home cwd prompt
  fresh
  run_in "$2" prompt "$(prompt_json s1 "$4" "$3")"
  assert_eq "cwd prompt [$4] in ${3#"$2"} -> $1" "$1/0" "$(kind)/$RC"
}
cwd_case cwd     "$THOME" "$DBX/work"        '幫我抓這些檔放到另一個資料夾'
cwd_case cwd     "$THOME" "$THOME/Dropbox/a" 'hello'
cwd_case cwd     "$H4"    "$H4/shortcut"     'hello'
cwd_case cwd     "$H4"    "$H4/研究 資料"     'hello'
cwd_case nothing "$H4"    "$H4/plain"        'hello'
cwd_case nothing "$THOME" "$THOME"           'hello'
cwd_case prime   "$THOME" "$DBX/work"        '把報告放到 Dropbox'

# --- spec-example: skill-trigger-hooks / the two prompt reminders share one marker
fresh
run prompt "$(prompt_json s1 'hello' "$DBX/work")";           k1="$(kind)"
assert_eq "cwd reminder is one JSON object" "yes" "$(is_json_object)"
assert_has "cwd reminder says online-only files can be downloaded" "僅線上" "$OUT"
assert_has "cwd reminder says when this process cannot download" "materialize_policy" "$OUT"
assert_has "cwd reminder names the Terminal route" "download-via-terminal" "$OUT"
assert_has "cwd reminder keeps Finder as the last resort" "不行時才請使用者在 Finder 下載" "$OUT"
run prompt "$(prompt_json s1 'hello' "$DBX/work")";           k2="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 裡的報告' "$DBX/work")";  k3="$(kind)"
run prompt "$(prompt_json s1 'Dropbox 卡住了' "$DBX/work")";    k4="$(kind)"
assert_eq "cwd, again, a Dropbox prompt, a stuck prompt" "cwd nothing nothing hint" "$k1 $k2 $k3 $k4"

# --- spec-example: skill-trigger-hooks / commands without a file verb
bash_case soft    "Rscript -e 'readxl::read_excel(\"a.xlsx\")'"          "$DBX/work"
bash_case soft    'python3 read.py'                                      "$DBX/work"
bash_case soft    'python3 ~/Library/CloudStorage/Dropbox/read.py'       "$THOME"
bash_case nothing "Rscript -e 'readxl::read_excel(\"a.xlsx\")'"          "$THOME"
bash_case nothing 'python3 read.py'                                      "$THOME"
fresh
run_in "$H4" bash "$(bash_json s1 'python3 read.py' "$H4/shortcut")"
assert_eq "soft: a linked cwd without the word" "soft/0" "$(kind)/$RC"

# --- spec-example: skill-trigger-hooks / Read calls
read_case() { # expected home file cwd
  fresh
  run_in "$2" read "$(read_json s1 "$3" "$4")"
  assert_eq "read ${3#"$2"} from ${4#"$2"} -> $1" "$1/0" "$(kind)/$RC"
}
read_case soft    "$THOME" "$DBX/work/a.xlsx"      "$THOME"
read_case soft    "$THOME" "$THOME/Dropbox/a.pdf"  "$THOME"
read_case soft    "$H4"    "$H4/shortcut/a.txt"    "$H4"
read_case soft    "$H4"    "$H4/研究 資料/a.txt"    "$H4"
read_case nothing "$H4"    "$H4/plain/a.txt"       "$H4"
read_case nothing "$THOME" "$THOME/notes.txt"      "$DBX/work"
read_case nothing "$THOME" "/tmp/a.txt"            "$THOME"

fresh
run read "$(read_json s1 "$DBX/work/a.xlsx" "$THOME")"
assert_eq "soft reminder is one JSON object" "yes" "$(is_json_object)"
assert_eq "soft reminder carries no permission decision" "no" "$(says_decision)"
assert_has "soft reminder says online-only files can be downloaded" "僅線上" "$OUT"
assert_has "soft reminder says when this process cannot download" "materialize_policy" "$OUT"
assert_has "soft reminder names the Terminal route" "download-via-terminal" "$OUT"
assert_has "soft reminder keeps Finder as the last resort" "不行時才請使用者在 Finder 下載" "$OUT"

# --- spec-example: skill-trigger-hooks / one reminder per session
fresh
run read "$(read_json s1 "$DBX/a" "$THOME")";                   k1="$(kind)"
run read "$(read_json s1 "$DBX/b" "$THOME")";                   k2="$(kind)"
run bash "$(bash_json s1 'python3 read.py' "$DBX/work")";       k3="$(kind)"
run read "$(read_json s2 "$DBX/a" "$THOME")";                   k4="$(kind)"
assert_eq "soft: Read, Read, python, another session" "soft nothing nothing soft" "$k1 $k2 $k3 $k4"

# --- spec-example: skill-trigger-hooks / one tool reminder for commands and Read
fresh
run bash "$(bash_json s1 'cp -R ~/Dropbox/a /tmp/a' "$THOME")"; k1="$(kind)"
run bash "$(bash_json s1 'python3 read.py' "$DBX/work")";       k2="$(kind)"
run read "$(read_json s1 "$DBX/a" "$THOME")";                   k3="$(kind)"
assert_eq "cp, then python, then Read" "soft nothing nothing" "$k1 $k2 $k3"
assert_eq "the tool reminder records the use marker only" "use" "$(markers)"

# --- spec-example: skill-trigger-hooks / the working-directory reminder silences the tool reminder
fresh
run prompt "$(prompt_json s1 'hello' "$DBX/work")";           k1="$(kind)"
run bash "$(bash_json s1 'cat a.txt' "$DBX/work")";           k2="$(kind)"
run read "$(read_json s1 "$DBX/work/a.txt" "$DBX/work")";     k3="$(kind)"
assert_eq "cwd reminder, then cat and Read there" "cwd nothing nothing" "$k1 $k2 $k3"
assert_eq "the cwd reminder records prime and use" "prime use" "$(markers)"

# --- spec-example: skill-trigger-hooks / a prompt that names Dropbox leaves the tool reminder available
fresh
run prompt "$(prompt_json s1 '把報告放到 Dropbox' "$THOME")";   k1="$(kind)"
run bash "$(bash_json s1 'cat ~/Dropbox/a.txt' "$THOME")";    k2="$(kind)"
assert_eq "a prompt that names Dropbox leaves the tool reminder available" "prime soft" "$k1 $k2"

# --- spec-example: skill-trigger-hooks / a session using dropbox-use gets no tool reminder
fresh
run bash "$(bash_json s1 'bash /p/scripts/dropbox-fix.sh local-status ~/Dropbox/a' "$THOME")"; k1="$(kind)"
run read "$(read_json s1 "$DBX/a" "$THOME")";                                                  k2="$(kind)"
assert_eq "local-status, then Read" "nothing nothing" "$k1 $k2"
fresh
run prompt "$(prompt_json s1 '/dropbox-use ~/Dropbox/a' "$THOME")"; k1="$(kind)"
run bash "$(bash_json s1 'python3 read.py' "$DBX/work")";           k2="$(kind)"
assert_eq "/dropbox-use, then python" "nothing nothing" "$k1 $k2"
fresh
run bash "$(bash_json s1 'bash /p/scripts/dropbox-fix.sh local-status ~/Dropbox/a' "$THOME")"; k1="$(kind)"
run prompt "$(prompt_json s1 'hello' "$DBX/work")";                                            k2="$(kind)"
assert_eq "local-status, then a prompt from a Dropbox folder" "nothing nothing" "$k1 $k2"
fresh
run bash "$(bash_json s1 'bash /p/scripts/dropbox-fix.sh probe' "$THOME")"; k1="$(kind)"
run read "$(read_json s1 "$DBX/a" "$THOME")";                               k2="$(kind)"
assert_eq "probe belongs to the other skill, Read is still reminded" "nothing soft" "$k1 $k2"

# --- spec-example: skill-trigger-hooks / failing Read inputs
READ_MATCH="$(read_json s1 "$DBX/a" "$THOME")"
fresh
run read 'not json but dropbox'
assert_eq "read failure: stdin is not JSON" "nothing/0" "$(kind)/$RC"
fresh
OUT="$(printf '%s' "$READ_MATCH" | HOME="$THOME" DROPBOX_FIX_HINT_DIR="$MARK" DROPBOX_FIX_OSASCRIPT="$STUB_FAIL/osascript" /bin/bash "$SCRIPT" read 2>/dev/null)"; RC=$?
assert_eq "read failure: osascript exits 1" "nothing/0" "$(kind)/$RC"
fresh
run read "{\"cwd\":\"$THOME\",\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"$DBX/a\"}}"
assert_eq "read failure: no session_id" "nothing/0" "$(kind)/$RC"
fresh
rmdir "$MARK"; : > "$MARK"
run read "$READ_MATCH"
assert_eq "read failure: marker directory is a regular file" "nothing/0" "$(kind)/$RC"
rm -f "$MARK"

# --- spec-example: skill-trigger-hooks / osascript runs for Read and for unlisted commands
ex_case "Read outside Dropbox starts nothing" read "$(read_json s1 /tmp/a.txt "$THOME")" "" nothing "" 0
ex_case "Read in Dropbox" read "$(read_json s1 "$DBX/a" "$THOME")" "" soft "use" 1
ex_case "Read after the use marker" read "$(read_json s1 "$DBX/a" "$THOME")" "use" nothing "use" 0
ex_case "an unlisted command after the use marker" bash "$(bash_json s1 'python3 read.py' "$DBX/work")" "use" nothing "use" 0
ex_case "an unlisted command at home" bash "$(bash_json s1 'python3 read.py' "$THOME")" "" nothing "" 0

# --- spec-example: skill-trigger-hooks / a path below Library/CloudStorage is not looked at, however it is written
# `entry` is a link in each tree. Looking at it starts osascript, so the runs of the stub show
# whether the link check looked. The second tree is made in upper case, so that its path exists
# as written on a case-sensitive volume too. The homes are named relative to $TMPD and the
# script runs there: the links have to exist, and a temporary path that holds a listed verb or
# the word dropbox would start osascript on its own.
H5=home5; H6=home6
( cd "$TMPD" || exit 1
  mkdir -p "$H5/plain" "$H5/Library/CloudStorage/OtherDrive" "$H6/plain" "$H6/LIBRARY/CLOUDSTORAGE/OtherDrive"
  ln -s plain "$H5/entry"
  ln -s ../../../plain "$H5/Library/CloudStorage/OtherDrive/entry"
  ln -s ../../../plain "$H6/LIBRARY/CLOUDSTORAGE/OtherDrive/entry" )
osa_runs() { # home mode json
  rm -f "$STUB_COUNT/count"
  ( cd "$TMPD" && printf '%s' "$3" | HOME="$1" DROPBOX_FIX_HINT_DIR="$MARK" DROPBOX_FIX_OSASCRIPT="$STUB_COUNT/osascript" /bin/bash "$SCRIPT" "$2" >/dev/null 2>&1 )
  if [ -f "$STUB_COUNT/count" ]; then wc -l < "$STUB_COUNT/count" | tr -d ' '; else echo 0; fi
}
look_case() { # expected osascript runs, home, path below it
  fresh
  assert_eq "link check: H/$3 -> osascript runs $1 (prompt, bash, read)" "$1 $1 $1" \
    "$(osa_runs "$2" prompt "$(prompt_json s1 'hello' "$2/$3")") $(osa_runs "$2" bash "$(bash_json s1 'git status' "$2/$3")") $(osa_runs "$2" read "$(read_json s1 "$2/$3" "$2")")"
}
look_case 0 "$H5" 'Library/CloudStorage/OtherDrive/entry/a.txt'
look_case 0 "$H5" './Library/CloudStorage/OtherDrive/entry/a.txt'
look_case 0 "$H5" 'Library/./CloudStorage/OtherDrive/entry/a.txt'
look_case 0 "$H5" '/Library/CloudStorage/OtherDrive/entry/a.txt'
look_case 0 "$H5" 'Library//CloudStorage/OtherDrive/entry/a.txt'
look_case 0 "$H6" 'LIBRARY/CLOUDSTORAGE/OtherDrive/entry/a.txt'
look_case 0 "$H6" './/LIBRARY/./CLOUDSTORAGE/OtherDrive/entry/a.txt'
look_case 1 "$H5" 'entry/a.txt'
look_case 1 "$H5" './/entry/a.txt'

# Nothing the script prints carries a permission decision: no command or read is refused,
# and none is approved on the user's behalf.
assert_eq "the script prints no permission decision" "0" "$(grep -c 'permissionDecision' "$SCRIPT")"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
