#!/bin/bash
# Tests for the local-status and download subcommands of plugin/scripts/dropbox-fix.sh.
#
# stat, df and dd are replaced by stubs on PATH, so the tests need no Dropbox:
#   - a file's File Provider flags come from $STUB_STATE/flags, one "name<TAB>flags" line
#     per file name (no line means no flags, printed as "-" like the real stat);
#   - the free space comes from $STUB_STATE/free_kb, the Available column of `df -Pk`;
#   - dd is the read that makes File Provider download a file: it records the read and
#     clears the file's dataless flag, unless the file name is listed in
#     $STUB_STATE/stubborn (stays dataless), $STUB_STATE/hang (the read never returns) or
#     $STUB_STATE/refuse (the read fails at once and the file stays dataless);
#   - osascript answers iopolicy.js with the materialization policy in $STUB_STATE/policy
#     (`on` when the file is missing, so download reads) and runs every other script for real.
# Every test is tagged with the spec Example it checks: `spec-example: <capability> / <title>`.
#
# Usage: bash tests/test_local.sh   (from the repo root)

set -u

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$REPO_ROOT/plugin/scripts/dropbox-fix.sh"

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
    *)      bad "$1" "[$2] not found in [$3]" ;;
  esac
}

sig() { # key, read from $OUT
  printf '%s\n' "$OUT" | sed -n "s/^$1=//p" | head -1
}

reads() { # how many reads the dd stub recorded, optionally of one file name
  if [ -n "${1:-}" ]; then
    grep -cxF "read $1" "$STUB_STATE/calls"
  else
    grep -c '^read ' "$STUB_STATE/calls"
  fi
}

setup() {
  T="$(mktemp -d)"
  export STUB_STATE="$T/state"
  export HOME="$T/home"
  export TMPDIR="$T/tmp"
  export DROPBOX_FIX_READ_WAIT=5
  export DROPBOX_FIX_KILL_WAIT=2
  mkdir -p "$STUB_STATE" "$HOME" "$TMPDIR" "$T/bin"
  : > "$STUB_STATE/flags"
  : > "$STUB_STATE/calls"
  : > "$STUB_STATE/stubborn"
  : > "$STUB_STATE/refuse"
  : > "$STUB_STATE/hang"
  : > "$STUB_STATE/hang_pids"
  echo 5000 > "$STUB_STATE/free_kb"
  DBX="$HOME/Library/CloudStorage/Dropbox"
  mkdir -p "$DBX"

  cat > "$T/bin/stat" <<'EOF'
#!/bin/bash
fmt=""
while [ $# -gt 0 ]; do
  case "$1" in
    -f) fmt="$2"; shift 2 ;;
    *)  break ;;
  esac
done
for p in "$@"; do
  name="${p##*/}"
  name="${name//$'\n'/|}"
  size="$(/usr/bin/stat -f %z "$p")" || exit 1
  flags="$(awk -F'\t' -v n="$name" '$1 == n { print $2; exit }' "$STUB_STATE/flags")"
  [ -n "$flags" ] || flags="-"
  out="${fmt//"%z"/$size}"
  out="${out//"%Sf"/$flags}"
  printf '%s\n' "$out"
done
EOF

  cat > "$T/bin/df" <<'EOF'
#!/bin/bash
echo "Filesystem 1024-blocks Used Available Capacity Mounted on"
echo "/dev/stub 10000000 5000000 $(cat "$STUB_STATE/free_kb") 50% /"
EOF

  cat > "$T/bin/dd" <<'EOF'
#!/bin/bash
src=""
for a in "$@"; do
  case "$a" in if=*) src="${a#if=}" ;; esac
done
name="${src##*/}"
name="${name//$'\n'/|}"
echo "read $name" >> "$STUB_STATE/calls"
if grep -qxF "$name" "$STUB_STATE/hang"; then
  echo $$ >> "$STUB_STATE/hang_pids"
  exec sleep 30
fi
grep -qxF "$name" "$STUB_STATE/stubborn" && exit 0
if grep -qxF "$name" "$STUB_STATE/refuse"; then echo "dd: $src: Operation not permitted" >&2; exit 1; fi
awk -F'\t' -v OFS='\t' -v n="$name" '
  $1 == n {
    k = split($2, a, ","); out = ""
    for (i = 1; i <= k; i++) if (a[i] != "dataless") out = out (out == "" ? "" : ",") a[i]
    if (out == "") out = "-"
    $2 = out
  }
  { print }
' "$STUB_STATE/flags" > "$STUB_STATE/flags.new" && mv "$STUB_STATE/flags.new" "$STUB_STATE/flags"
exit 0
EOF
  # osascript answers iopolicy.js from $STUB_STATE/policy (on when the file is
  # missing) and passes other JavaScript to the real osascript. Every other call (the
  # AppleScript of download-via-terminal) never reaches the real osascript, so no test
  # opens a Terminal window: its arguments go to $STUB_STATE/osa_args (one per line),
  # its standard input to $STUB_STATE/osa_stdin, and $STUB_STATE/osa_mode decides the
  # rest: ok (default) exits 0, fail exits 1, hang sleeps 30 seconds.
  cat > "$T/bin/osascript" <<'EOF'
#!/bin/bash
for a in "$@"; do
  case "$a" in
    */iopolicy.js)
      if [ -f "$STUB_STATE/policy" ]; then cat "$STUB_STATE/policy"; else echo on; fi
      exit 0 ;;
  esac
done
if [ "${1:-}" = "-l" ] && [ "${2:-}" = "JavaScript" ]; then exec /usr/bin/osascript "$@"; fi
printf '%s\n' "$@" > "$STUB_STATE/osa_args"
cat > "$STUB_STATE/osa_stdin"
echo $$ > "$STUB_STATE/osa_pid"
case "$(cat "$STUB_STATE/osa_mode" 2>/dev/null)" in
  fail) echo "execution error: Not authorized to send Apple events to Terminal. (-1743)" >&2; exit 1 ;;
  hang) exec sleep 30 ;;
esac
echo "tab 1 of window id 1"
exit 0
EOF
  chmod +x "$T/bin/stat" "$T/bin/df" "$T/bin/dd" "$T/bin/osascript"
  OLD_PATH="$PATH"
  PATH="$T/bin:$PATH"
  export PATH
}

teardown() { PATH="$OLD_PATH"; export PATH; rm -rf "$T"; }

mkfile() { # path under the Dropbox folder, size in bytes, flags ("" for none)
  mkdir -p "$(dirname "$DBX/$1")"
  head -c "$2" /dev/zero > "$DBX/$1"
  local key="${1##*/}"
  key="${key//$'\n'/|}"   # the stubs look files up by name, with a newline written as |
  [ -n "$3" ] && printf '%s\t%s\n' "$key" "$3" >> "$STUB_STATE/flags"
  return 0
}

# No read may be left running and the temporary directory must be empty afterwards.
assert_no_reads_left() { # name
  local pid alive=""
  sleep 1
  while read -r pid; do
    [ -n "$pid" ] || continue
    if kill -0 "$pid" 2>/dev/null; then alive="$alive $pid"; kill -9 "$pid" 2>/dev/null; fi
  done < "$STUB_STATE/hang_pids"
  assert_eq "$1: no read process left running" "" "$alive"
  assert_eq "$1: temporary files removed" "" "$(ls -A "$TMPDIR")"
}

[ -f "$SCRIPT" ] || { echo "FAIL script not found: $SCRIPT"; exit 1; }

# spec-example: dropbox-local-files / two of three files online-only
setup
mkfile a.pdf 1000 compressed,dataless
mkfile sub/b.docx 500 dataless
mkfile c.txt 20 ""
echo default > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"; rc=$?
assert_eq "local-status: exit status"       0       "$rc"
assert_eq "local-status: files"             3       "$(sig files)"
assert_eq "local-status: online_only"       2       "$(sig online_only)"
assert_eq "local-status: online_only_bytes" 1500    "$(sig online_only_bytes)"
assert_eq "local-status: free_bytes"        5120000 "$(sig free_bytes)"
assert_eq "local-status: materialize_policy" default "$(sig materialize_policy)"
assert_eq "local-status: key order" "files online_only online_only_bytes free_bytes materialize_policy" \
  "$(printf '%s\n' "$OUT" | sed 's/=.*//' | tr '\n' ' ' | sed 's/ $//')"
assert_eq "local-status: no file read"      0       "$(reads)"
assert_no_reads_left "local-status"
teardown

# spec-example: dropbox-local-files / policy off is reported
setup
mkfile a.pdf 1000 dataless
echo off > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"; rc=$?
assert_eq "local-status off: exit status" 0 "$rc"
assert_eq "local-status off: last line" "materialize_policy=off" "$(printf '%s\n' "$OUT" | tail -1)"
assert_eq "local-status off: no file read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / path scope cases
# Every subcommand that takes a PATH runs through the same physical-path check.
SCOPED_SUBCOMMANDS="local-status download download-via-terminal"
setup
CS="$HOME/Library/CloudStorage"
mkdir -p "$DBX/work" "$CS/Dropbox-Personal/work" "$HOME/Documents/work" "$CS/GoogleDrive-x/work"
ln -s "$HOME/Documents" "$DBX/link-out"
for sub in $SCOPED_SUBCOMMANDS; do
  while IFS='|' read -r path want label; do
    ERR="$(/bin/bash "$SCRIPT" "$sub" "$path" 2>&1 >/dev/null)"; rc=$?
    assert_eq "$sub scope: $label" "$want" "$rc"
    if [ "$want" = 1 ]; then
      [ -n "$ERR" ] && ok "$sub scope: $label states a reason" \
                    || bad "$sub scope: $label states a reason" "stderr was empty"
    fi
  done <<ROWS
$DBX/work|0|inside the Dropbox folder
$CS/Dropbox-Personal/work|0|folder name starts with Dropbox
$HOME/Documents/work|1|not under CloudStorage
$CS/GoogleDrive-x/work|1|another provider
$DBX/link-out|1|symlink resolved physically lands outside
$DBX/missing|1|does not exist
ROWS
done
assert_eq "scope: no file read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / two files downloaded in the first pass
setup
mkfile a.pdf 1000 compressed,dataless
mkfile sub/b.docx 500 dataless
mkfile c.txt 20 ""
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "download all: exit status"       0 "$rc"
assert_eq "download all: downloaded"        2 "$(sig downloaded)"
assert_eq "download all: still_online_only" 0 "$(sig still_online_only)"
assert_eq "download all: a.pdf read once"   1 "$(reads a.pdf)"
assert_eq "download all: b.docx read once"  1 "$(reads b.docx)"
assert_eq "download all: c.txt not read"    0 "$(reads c.txt)"
assert_eq "download all: nothing listed"    "" "$(printf '%s\n' "$OUT" | grep '^online_only_file=')"
assert_no_reads_left "download all"
teardown

# spec-example: dropbox-local-files / nothing to download
setup
mkfile a.pdf 1000 ""
mkfile sub/b.docx 500 compressed
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "nothing to download: exit status" 0 "$rc"
assert_eq "nothing to download: output" "online_only=0" "$OUT"
assert_eq "nothing to download: no file read" 0 "$(reads)"
assert_no_reads_left "nothing to download"
teardown

# spec-example: dropbox-local-files / one stubborn file among two
setup
mkfile a.pdf 1000 dataless
mkfile sub/big.pptx 3000 compressed,dataless
echo big.pptx >> "$STUB_STATE/stubborn"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "stubborn: exit status"            2 "$rc"
assert_eq "stubborn: big.pptx read twice"    2 "$(reads big.pptx)"
assert_eq "stubborn: a.pdf read once"        1 "$(reads a.pdf)"
assert_eq "stubborn: downloaded"             1 "$(sig downloaded)"
assert_eq "stubborn: still_online_only"      1 "$(sig still_online_only)"
assert_eq "stubborn: listed" "sub/big.pptx" "$(sig online_only_file)"
assert_eq "stubborn: not stopped on timeouts" "" "$(sig stopped)"
assert_no_reads_left "stubborn"
teardown

# spec-example: dropbox-local-files / 1024 bytes free for 1500 bytes needed
setup
mkfile a.pdf 1000 dataless
mkfile b.docx 500 dataless
echo 1 > "$STUB_STATE/free_kb"
ERR="$(/bin/bash "$SCRIPT" download "$DBX" 2>&1 >/dev/null)"; rc=$?
assert_eq  "no space: exit status" 4 "$rc"
assert_has "no space: names the free bytes"   1024 "$ERR"
assert_has "no space: names the bytes needed" 1500 "$ERR"
assert_eq  "no space: no file read" 0 "$(reads)"
assert_no_reads_left "no space"
teardown

# spec-example: dropbox-local-files / hanging read stopped after two seconds
setup
export DROPBOX_FIX_READ_WAIT=2
mkfile a.pdf 1000 dataless
mkfile hang.pdf 2000 dataless
echo hang.pdf >> "$STUB_STATE/hang"
started=$SECONDS
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
took=$((SECONDS - started))
assert_eq "hang: exit status"        2 "$rc"
assert_eq "hang: a.pdf downloaded"   1 "$(sig downloaded)"
assert_eq "hang: listed" "hang.pdf" "$(sig online_only_file)"
assert_eq "hang: hang.pdf read twice" 2 "$(reads hang.pdf)"
if [ "$took" -le 15 ]; then ok "hang: reads stopped (took ${took}s)"
else bad "hang: reads stopped" "took ${took}s; each read should end after about 2s"; fi
assert_no_reads_left "hang"
teardown

# spec-example: dropbox-local-files / offline run stops after three timeouts
setup
export DROPBOX_FIX_READ_WAIT=1
for i in 1 2 3 4 5; do
  mkfile "c$i.pdf" 100 dataless
  echo "c$i.pdf" >> "$STUB_STATE/hang"
done
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "offline: exit status"        2 "$rc"
assert_eq "offline: reads started"      3 "$(reads)"
assert_eq "offline: stopped"            timeouts "$(sig stopped)"
assert_eq "offline: downloaded"         0 "$(sig downloaded)"
assert_eq "offline: still_online_only"  5 "$(sig still_online_only)"
assert_eq "offline: every file listed"  5 "$(printf '%s\n' "$OUT" | grep -c '^online_only_file=')"
assert_eq "offline: stopped comes first" "stopped downloaded still_online_only" \
  "$(printf '%s\n' "$OUT" | sed 's/=.*//' | grep -v online_only_file | tr '\n' ' ' | sed 's/ $//')"
assert_no_reads_left "offline"
teardown

# spec-example: dropbox-local-files / a file name with a newline stays on one line
setup
NL='
'
mkfile "evil${NL}stopped=timeouts.pdf" 100 dataless
mkfile "報告.pdf" 100 dataless
printf '%s\n' "evil|stopped=timeouts.pdf" "報告.pdf" >> "$STUB_STATE/stubborn"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq  "newline name: exit status" 2 "$rc"
assert_has "newline name: printed on one line" "online_only_file=evil?stopped=timeouts.pdf" "$OUT"
assert_has "newline name: non-ASCII name unchanged" "online_only_file=報告.pdf" "$OUT"
assert_eq  "newline name: no injected line" "" "$(printf '%s\n' "$OUT" | grep -x 'stopped=timeouts')"
assert_no_reads_left "newline name"
teardown

# spec-example: dropbox-local-files / progress lines name each read and its result
setup
export DROPBOX_FIX_READ_WAIT=2
mkfile a.pdf 1000 dataless
mkfile hang.pdf 2000 dataless
echo hang.pdf >> "$STUB_STATE/hang"
ERR="$(/bin/bash "$SCRIPT" download "$DBX" 2>&1 >"$T/stdout")"
assert_has "progress: first read named"  "pass 1, file 1/2: a.pdf"    "$ERR"
assert_has "progress: first read done"   "  done in "                 "$ERR"
assert_has "progress: second read named" "pass 1, file 2/2: hang.pdf" "$ERR"
assert_has "progress: second read stopped" "  stopped after 2s"       "$ERR"
assert_eq  "progress: nothing on stdout" "" "$(grep '^pass ' "$T/stdout")"
assert_no_reads_left "progress"
teardown

# spec-example: dropbox-local-files / download with no argument
setup
ERR="$(/bin/bash "$SCRIPT" download 2>&1 >/dev/null)"; rc=$?
assert_eq "download without PATH: exit status" 64 "$rc"
assert_has "usage names local-status PATH" "dropbox-fix.sh local-status PATH" "$ERR"
assert_has "usage names download PATH" "dropbox-fix.sh download PATH" "$ERR"
/bin/bash "$SCRIPT" local-status >/dev/null 2>&1; rc=$?
assert_eq "local-status without PATH: exit status" 64 "$rc"
teardown

# spec-example: dropbox-local-files / two online-only files, policy off
setup
mkfile a.pdf 1000 compressed,dataless
mkfile sub/b.docx 500 dataless
echo off > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "policy off: exit status" 5 "$rc"
assert_has "policy off: reported on stdout" "materialize_policy=off" "$OUT"
[ -s "$T/stderr" ] && ok "policy off: reason on stderr" || bad "policy off: reason on stderr" "stderr was empty"
assert_eq  "policy off: no file read" 0 "$(reads)"
assert_eq  "policy off: a.pdf still dataless" "compressed,dataless" "$(stat -f %Sf "$DBX/a.pdf")"
assert_eq  "policy off: b.docx still dataless" "dataless" "$(stat -f %Sf "$DBX/sub/b.docx")"
assert_no_reads_left "policy off"
teardown

# spec-example: dropbox-local-files / policy default
setup
mkfile a.pdf 1000 dataless
echo default > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq  "policy default: exit status" 5 "$rc"
assert_has "policy default: reported on stdout" "materialize_policy=default" "$OUT"
assert_eq  "policy default: no file read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / policy off with too little space
setup
mkfile a.pdf 100000000 dataless
echo 1 > "$STUB_STATE/free_kb"
echo off > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "policy off, no space: exit status" 5 "$rc"
assert_eq "policy off, no space: no file read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / four files refused
setup
for f in a b c d; do mkfile "$f.pdf" 1000 dataless; echo "$f.pdf" >> "$STUB_STATE/refuse"; done
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "fast failures: exit status" 2 "$rc"
assert_has "fast failures: stopped" "stopped=fast_failures" "$OUT"
assert_eq  "fast failures: still online-only" 4 "$(sig still_online_only)"
assert_eq  "fast failures: three reads" 3 "$(reads)"
[ -s "$T/stderr" ] && ok "fast failures: reason on stderr" || bad "fast failures: reason on stderr" "stderr was empty"
teardown

# spec-example: dropbox-local-files / policy on downloads
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "policy on: exit status" 0 "$rc"
assert_eq "policy on: a.pdf read once" 1 "$(reads a.pdf)"
assert_eq "policy on: downloaded" 1 "$(sig downloaded)"
assert_eq "policy on: still_online_only" 0 "$(sig still_online_only)"
teardown

# spec-example: dropbox-local-files / policy unknown still downloads
setup
mkfile a.pdf 1000 dataless
echo garbage > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "policy unknown: exit status" 0 "$rc"
assert_eq "policy unknown: a.pdf read once" 1 "$(reads a.pdf)"
assert_eq "policy unknown: downloaded" 1 "$(sig downloaded)"
assert_eq "policy unknown: still_online_only" 0 "$(sig still_online_only)"
assert_no_reads_left "policy unknown"
teardown

# The policy check runs after the online_only=0 check and before the free-space check.
setup
mkfile a.pdf 1000 ""
echo off > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "policy off, nothing online-only: exit status" 0 "$rc"
assert_eq "policy off, nothing online-only: output" "online_only=0" "$OUT"
teardown

setup
mkfile a.pdf 1000 dataless
mkfile b.docx 500 dataless
echo 1 > "$STUB_STATE/free_kb"
echo off > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "policy off before the space check: exit status" 5 "$rc"
assert_eq "policy off before the space check: no file read" 0 "$(reads)"
teardown

# A failed osascript run counts as unknown: download goes on as before.
setup
mkfile a.pdf 1000 dataless
cat > "$T/bin/osascript" <<'EOF'
#!/bin/bash
for a in "$@"; do case "$a" in */iopolicy.js) exit 1 ;; esac; done
exec /usr/bin/osascript "$@"
EOF
chmod +x "$T/bin/osascript"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"
assert_eq "osascript fails: local-status reports unknown" unknown "$(sig materialize_policy)"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "osascript fails: download still reads" 1 "$(reads a.pdf)"
assert_eq "osascript fails: exit status" 0 "$rc"
teardown

# --- download-via-terminal, the runner and terminal-result (#33) ---

run_dir_of() { printf '%s\n' "$OUT" | sed -n 's/^run_dir=//p' | head -1; }
terminal_calls() { [ -f "$STUB_STATE/osa_args" ] && echo 1 || echo 0; }

# spec-example: dropbox-local-files / nothing online-only, no Terminal
setup
mkfile a.pdf 1000 ""
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "via terminal, nothing online-only: exit status" 0 "$rc"
assert_eq "via terminal, nothing online-only: output" "online_only=0" "$OUT"
assert_eq "via terminal, nothing online-only: no Terminal call" 0 "$(terminal_calls)"
assert_eq "via terminal, nothing online-only: no run folder" "" "$(ls -A "$TMPDIR")"
teardown

# spec-example: dropbox-local-files / too little space, no Terminal
setup
mkfile a.pdf 1000 dataless
mkfile b.docx 500 dataless
echo 1 > "$STUB_STATE/free_kb"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
ERR="$(cat "$T/stderr")"
assert_eq  "via terminal, no space: exit status" 4 "$rc"
assert_has "via terminal, no space: free bytes named" 1024 "$ERR"
assert_has "via terminal, no space: needed bytes named" 1500 "$ERR"
assert_eq  "via terminal, no space: no Terminal call" 0 "$(terminal_calls)"
assert_eq  "via terminal, no space: no run folder" "" "$(ls -A "$TMPDIR")"
teardown

# spec-example: dropbox-local-files / AppleScript source holds no path
setup
ODD="it's \$(x) a"
mkdir -p "$DBX/$ODD"
head -c 100 /dev/zero > "$DBX/$ODD/b'c d.pdf"
printf '%s\t%s\n' "b'c d.pdf" dataless >> "$STUB_STATE/flags"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX/$ODD" 2>/dev/null)"; rc=$?
RUN="$(run_dir_of)"
assert_eq  "via terminal: exit status" 0 "$rc"
[ -n "$RUN" ] && [ -d "$RUN" ] && ok "via terminal: run_dir printed and exists" || bad "via terminal: run_dir printed and exists" "[$OUT]"
assert_eq  "via terminal: osascript arguments" "$(printf -- '-\n%s' "$RUN/runner.sh")" "$(cat "$STUB_STATE/osa_args" 2>/dev/null)"
STDIN="$(cat "$STUB_STATE/osa_stdin" 2>/dev/null)"
assert_has "via terminal: AppleScript quotes its argument" "quoted form of" "$STDIN"
assert_has "via terminal: AppleScript runs do script" "do script" "$STDIN"
case "$STDIN" in *"$ODD"*|*"$RUN"*|*"b'c d"*) bad "via terminal: no path in the AppleScript" "[$STDIN]" ;; *) ok "via terminal: no path in the AppleScript" ;; esac
assert_eq  "via terminal: path file" "$(cd "$DBX/$ODD" && pwd -P)" "$(cat "$RUN/path" 2>/dev/null)"
[ -f "$RUN/mac-dropbox-run" ] && ok "via terminal: marker file" || bad "via terminal: marker file" "missing"
case "$(cat "$RUN/runner.sh" 2>/dev/null)" in *"$ODD"*) bad "via terminal: runner holds no path" "path found" ;; '') bad "via terminal: runner holds no path" "no runner" ;; *) ok "via terminal: runner holds no path" ;; esac
assert_eq  "via terminal: no file read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / osascript refused
setup
mkfile a.pdf 1000 dataless
echo fail > "$STUB_STATE/osa_mode"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq "via terminal refused: exit status" 6 "$rc"
[ -s "$T/stderr" ] && ok "via terminal refused: reason on stderr" || bad "via terminal refused: reason on stderr" "stderr was empty"
assert_eq "via terminal refused: no run folder left" "" "$(ls -A "$TMPDIR" | grep '^mac-dropbox-dl\.')"
teardown

# spec-example: dropbox-local-files / osascript hangs
setup
mkfile a.pdf 1000 dataless
echo hang > "$STUB_STATE/osa_mode"
t0=$SECONDS
OUT="$(DROPBOX_FIX_OSA_WAIT=2 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
took=$((SECONDS - t0))
assert_eq "via terminal hangs: exit status" 6 "$rc"
[ "$took" -le 10 ] && ok "via terminal hangs: ends within 10 seconds ($took)" || bad "via terminal hangs: ends within 10 seconds" "took $took"
[ -n "$(run_dir_of)" ] && ok "via terminal hangs: run_dir printed" || bad "via terminal hangs: run_dir printed" "[$OUT]"
PID="$(cat "$STUB_STATE/osa_pid" 2>/dev/null)"
if [ -z "$PID" ]; then bad "via terminal hangs: the stub started" "no pid recorded"
elif kill -0 "$PID" 2>/dev/null; then bad "via terminal hangs: osascript stopped" "pid $PID alive"; kill -9 "$PID"
else ok "via terminal hangs: osascript stopped"; fi
teardown

# spec-example: dropbox-local-files / runner records the download
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(run_dir_of)"
( cd / && env -u DROPBOX_FIX_READ_WAIT /bin/bash "$RUN/runner.sh" ) >/dev/null 2>&1
[ -f "$RUN/started" ] && ok "runner: started written" || bad "runner: started written" "missing"
assert_eq  "runner: exit_code" 0 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "runner: output" "downloaded=1" "$(cat "$RUN/output" 2>/dev/null)"
assert_eq  "runner: a.pdf read once" 1 "$(reads a.pdf)"
teardown

mkrun() { # folder with the marker; extra files named by the arguments
  RUN="$TMPDIR/mac-dropbox-dl.test01"
  mkdir -p "$RUN"
  : > "$RUN/mac-dropbox-run"
  for f in "$@"; do : > "$RUN/$f"; done
}

# spec-example: dropbox-local-files / not started
setup
mkrun
OUT="$(/bin/bash "$SCRIPT" terminal-result "$RUN" 2>/dev/null)"; rc=$?
assert_eq "result not started: exit status" 0 "$rc"
assert_eq "result not started: started" no "$(sig started)"
assert_eq "result not started: finished" no "$(sig finished)"
[ -d "$RUN" ] && ok "result not started: folder kept" || bad "result not started: folder kept" "removed"
teardown

# spec-example: dropbox-local-files / started, not finished
setup
mkrun started
t0=$SECONDS
OUT="$(/bin/bash "$SCRIPT" terminal-result "$RUN" 1 2>/dev/null)"; rc=$?
assert_eq "result running: exit status" 0 "$rc"
assert_eq "result running: started" yes "$(sig started)"
assert_eq "result running: finished" no "$(sig finished)"
[ $((SECONDS - t0)) -le 4 ] && ok "result running: bounded wait" || bad "result running: bounded wait" "took $((SECONDS - t0))"
[ -d "$RUN" ] && ok "result running: folder kept" || bad "result running: folder kept" "removed"
teardown

# spec-example: dropbox-local-files / finished, then removed
setup
mkrun started
echo 2 > "$RUN/exit_code"
printf 'downloaded=0\nstill_online_only=1\n' > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result "$RUN" 2>/dev/null)"; rc=$?
assert_eq  "result finished: exit status" 0 "$rc"
assert_eq  "result finished: finished" yes "$(sig finished)"
assert_eq  "result finished: exit_code" 2 "$(sig exit_code)"
assert_has "result finished: output" "still_online_only=1" "$OUT"
[ -e "$RUN" ] && bad "result finished: folder removed" "still there" || ok "result finished: folder removed"
teardown

# A run that finishes while terminal-result waits is reported in that call.
setup
mkrun started
( sleep 1; echo 0 > "$RUN/exit_code.tmp"; : > "$RUN/output"; mv "$RUN/exit_code.tmp" "$RUN/exit_code" ) &
OUT="$(/bin/bash "$SCRIPT" terminal-result "$RUN" 5 2>/dev/null)"
assert_eq "result waits: finished" yes "$(sig finished)"
assert_eq "result waits: exit_code" 0 "$(sig exit_code)"
wait
teardown

# spec-example: dropbox-local-files / folder without marker refused
setup
mkdir -p "$TMPDIR/plain"
/bin/bash "$SCRIPT" terminal-result "$TMPDIR/plain" >/dev/null 2>&1; rc=$?
assert_eq "result no marker: exit status" 1 "$rc"
[ -d "$TMPDIR/plain" ] && ok "result no marker: folder kept" || bad "result no marker: folder kept" "removed"
mkdir -p "$TMPDIR/mac-dropbox-dl.abcdef/sub"
echo 0 > "$TMPDIR/mac-dropbox-dl.abcdef/exit_code"
/bin/bash "$SCRIPT" terminal-result "$TMPDIR/mac-dropbox-dl.abcdef" >/dev/null 2>&1; rc=$?
assert_eq "result right name, no marker: exit status" 1 "$rc"
: > "$TMPDIR/mac-dropbox-dl.abcdef/sub/mac-dropbox-run"
echo 0 > "$TMPDIR/mac-dropbox-dl.abcdef/sub/exit_code"
: > "$TMPDIR/mac-dropbox-dl.abcdef/sub/output"
/bin/bash "$SCRIPT" terminal-result "$TMPDIR/mac-dropbox-dl.abcdef/sub" >/dev/null 2>&1; rc=$?
assert_eq "result ancestor named like a run folder: exit status" 1 "$rc"
[ -d "$TMPDIR/mac-dropbox-dl.abcdef/sub" ] && ok "result ancestor named like a run folder: kept" || bad "result ancestor named like a run folder: kept" "removed"
mkdir -p "$TMPDIR/real"
: > "$TMPDIR/real/mac-dropbox-run"; echo 0 > "$TMPDIR/real/exit_code"; : > "$TMPDIR/real/output"
ln -s "$TMPDIR/real" "$TMPDIR/mac-dropbox-dl.zzzzzz"
/bin/bash "$SCRIPT" terminal-result "$TMPDIR/mac-dropbox-dl.zzzzzz//" >/dev/null 2>&1; rc=$?
assert_eq "result symlink with trailing slashes: exit status" 1 "$rc"
[ -f "$TMPDIR/real/exit_code" ] && ok "result symlink with trailing slashes: target kept" || bad "result symlink with trailing slashes: target kept" "removed"
mkrun
/bin/bash "$SCRIPT" terminal-result "$RUN" x >/dev/null 2>&1; rc=$?
assert_eq "result bad seconds: usage" 64 "$rc"
/bin/bash "$SCRIPT" terminal-result >/dev/null 2>&1; rc=$?
assert_eq "result without RUN_DIR: usage" 64 "$rc"
/bin/bash "$SCRIPT" download-via-terminal >/dev/null 2>&1; rc=$?
assert_eq "via terminal without PATH: usage" 64 "$rc"
teardown

# --- fix round 1 of #33 ---

# spec-example: dropbox-local-files / unreadable subfolder reported
setup
mkfile a.pdf 1000 dataless
mkfile locked/x.pdf 10 ""
chmod 000 "$DBX/locked"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"; rc=$?
chmod 755 "$DBX/locked"
assert_eq "scan errors: local-status exit status" 0 "$rc"
assert_eq "scan errors: local-status reports them" 1 "$(sig scan_errors)"
teardown

# spec-example: dropbox-local-files / unreadable subfolder stops download
setup
mkfile a.pdf 1000 dataless
mkfile locked/x.pdf 10 ""
chmod 000 "$DBX/locked"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq "scan errors: download exit status" 7 "$rc"
[ -s "$T/stderr" ] && ok "scan errors: download says why" || bad "scan errors: download says why" "stderr was empty"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
chmod 755 "$DBX/locked"
assert_eq "scan errors: via terminal exit status" 7 "$rc"
assert_eq "scan errors: no file read" 0 "$(reads)"
assert_eq "scan errors: no Terminal call" 0 "$(terminal_calls)"
teardown

# A local-status with no scan error prints no scan_errors line.
setup
mkfile a.pdf 1000 dataless
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"
assert_eq "scan errors: none, no line" "" "$(sig scan_errors)"
teardown

# spec-example: dropbox-local-files / untrusted temporary folder refused
setup
mkfile a.pdf 1000 dataless
mkdir -p "$T/open"
chmod 777 "$T/open"
OUT="$(TMPDIR="$T/open" /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq "untrusted tmp: exit status" 1 "$rc"
[ -s "$T/stderr" ] && ok "untrusted tmp: reason on stderr" || bad "untrusted tmp: reason on stderr" "stderr was empty"
assert_eq "untrusted tmp: no Terminal call" 0 "$(terminal_calls)"
assert_eq "untrusted tmp: no run folder" "" "$(ls -A "$T/open" | grep '^mac-dropbox-dl\.')"
chmod 700 "$T/open"
teardown

# A sticky world-writable folder (like /tmp) is accepted.
setup
mkfile a.pdf 1000 dataless
mkdir -p "$T/sticky"
chmod 1777 "$T/sticky"
OUT="$(TMPDIR="$T/sticky" /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "sticky tmp: exit status" 0 "$rc"
chmod 700 "$T/sticky"
teardown

# spec-example: dropbox-local-files / unsafe characters in the run folder path refused
setup
mkfile a.pdf 1000 dataless
mkdir -p "$T/with space"
chmod 700 "$T/with space"
OUT="$(TMPDIR="$T/with space" /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "unsafe tmp path: exit status" 1 "$rc"
assert_eq "unsafe tmp path: no Terminal call" 0 "$(terminal_calls)"
teardown

# spec-example: dropbox-local-files / relative temporary folder resolved
setup
mkfile a.pdf 1000 dataless
mkdir -p "$T/rel"
chmod 700 "$T/rel"
OUT="$(cd "$T" && TMPDIR=rel /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "relative tmp: exit status" 0 "$rc"
case "$(sed -n 2p "$STUB_STATE/osa_args" 2>/dev/null)" in
  /*) ok "relative tmp: runner path is absolute" ;;
  *)  bad "relative tmp: runner path is absolute" "[$(sed -n 2p "$STUB_STATE/osa_args" 2>/dev/null)]" ;;
esac
teardown

# spec-example: dropbox-local-files / invalid wait value
setup
mkfile a.pdf 1000 dataless
OUT="$(DROPBOX_FIX_OSA_WAIT=x /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "invalid wait: usage" 64 "$rc"
assert_eq "invalid wait: no Terminal call" 0 "$(terminal_calls)"
teardown

# spec-example: dropbox-local-files / a trailing newline is kept
setup
NLNAME="b.pdf"$'\n'
head -c 100 /dev/zero > "$DBX/$NLNAME"
printf '%s\t%s\n' "b.pdf|" dataless >> "$STUB_STATE/flags"
mkfile b.pdf 100 dataless
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX/$NLNAME" 2>/dev/null)"; rc=$?
RUN="$(run_dir_of)"
assert_eq "trailing newline: exit status" 0 "$rc"
got=""; [ -f "$RUN/path" ] && IFS= read -r -d '' got < "$RUN/path"
want="$(cd "$DBX" && pwd -P)/$NLNAME"
[ "$got" = "$want" ] && ok "trailing newline: path file keeps it" || bad "trailing newline: path file keeps it" "got [$got]"
teardown

# spec-example: dropbox-local-files / unreadable result kept
setup
mkrun started
echo 0 > "$RUN/exit_code"
/bin/bash "$SCRIPT" terminal-result "$RUN" >/dev/null 2>"$T/stderr"; rc=$?
assert_eq "result unreadable: exit status" 1 "$rc"
[ -s "$T/stderr" ] && ok "result unreadable: reason on stderr" || bad "result unreadable: reason on stderr" "stderr was empty"
[ -d "$RUN" ] && ok "result unreadable: folder kept" || bad "result unreadable: folder kept" "removed"
teardown

# spec-example: dropbox-local-files / finished implies started
setup
mkrun
echo 0 > "$RUN/exit_code"
: > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result "$RUN" 2>/dev/null)"
assert_eq "result order: started" yes "$(sig started)"
assert_eq "result order: finished" yes "$(sig finished)"
teardown

# Only the run's own files are removed: an extra file keeps the folder.
setup
mkrun started
echo 0 > "$RUN/exit_code"
: > "$RUN/output"
: > "$RUN/someone-elses"
/bin/bash "$SCRIPT" terminal-result "$RUN" >/dev/null 2>&1
[ -f "$RUN/someone-elses" ] && ok "result cleanup: other files are left" || bad "result cleanup: other files are left" "removed"
teardown

# An empty SECONDS given explicitly is a usage error.
setup
mkrun
/bin/bash "$SCRIPT" terminal-result "$RUN" "" >/dev/null 2>&1; rc=$?
assert_eq "result empty seconds: usage" 64 "$rc"
/bin/bash "$SCRIPT" terminal-result "$RUN" 9999999 >/dev/null 2>&1; rc=$?
assert_eq "result huge seconds: usage" 64 "$rc"
teardown

# spec-example: dropbox-local-files / one word, no setter
# Runs the real script with the real osascript: the value depends on who started this
# shell, so the test accepts any of the four words but nothing else.
IOPOLICY="$REPO_ROOT/plugin/scripts/iopolicy.js"
if [ -f "$IOPOLICY" ]; then
  POL="$(/usr/bin/osascript -l JavaScript "$IOPOLICY" 2>/dev/null)"
  case "$POL" in
    default|off|on|unknown) ok "iopolicy.js: one word ($POL)" ;;
    *) bad "iopolicy.js: one word" "got [$POL]" ;;
  esac
  if grep -q 'setiopolicy_np' "$IOPOLICY"; then
    bad "iopolicy.js: never sets the policy" "source mentions setiopolicy_np"
  else
    ok "iopolicy.js: never sets the policy"
  fi
else
  bad "iopolicy.js: exists" "not found: $IOPOLICY"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
