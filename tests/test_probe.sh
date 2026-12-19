#!/bin/bash
# Tests for plugin/scripts/dropbox-fix.sh: probe, match (through probe), restart-fileproviderd.
#
# pgrep, fileproviderctl and kill are replaced by stubs on PATH, so the tests never
# touch the real File Provider daemon or Dropbox. One block ("a process whose arguments are not
# valid UTF-8") runs the system's pgrep, which only reads, with two processes of its own; while
# they run, a pgrep of this user in a UTF-8 locale can fail. The dumps under tests/fixtures/ are
# synthetic: every identifier in them is a placeholder.
#
# Usage: bash tests/test_probe.sh   (from the repo root)

set -u

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$REPO_ROOT/plugin/scripts/dropbox-fix.sh"
FIX="$REPO_ROOT/tests/fixtures"

pass=0
fail=0

ok()  { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s\n     %s\n' "$1" "$2"; }

assert_eq() { # name expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2] got [$3]"; fi
}

sig() { # signal name, read from $OUT
  printf '%s\n' "$OUT" | sed -n "s/^$1=//p" | head -1
}

has_sig() { # signal name: is there such a line in $OUT at all
  if printf '%s\n' "$OUT" | grep -q "^$1="; then echo yes; else echo no; fi
}

setup() {
  T="$(mktemp -d)"
  export STUB_STATE="$T/state"
  export HOME="$T/home"
  export TMPDIR="$T/tmp"
  export DROPBOX_FIX_DUMP_WAIT=3
  export DROPBOX_FIX_RESTART_WAIT=3
  export DROPBOX_FIX_DOMAINS_PLIST="$T/Domains.plist"
  # The locale check of the pgrep stub means something only when the caller is not in C already.
  unset LC_ALL
  mkdir -p "$STUB_STATE" "$HOME" "$TMPDIR" "$T/bin"
  : > "$STUB_STATE/procs"
  : > "$STUB_STATE/calls"

  # procs: one process per line, "PID NAME FULL COMMAND LINE". The script must always
  # limit pgrep to the current user and run it with LC_ALL=C (#68); a call without one of them
  # is recorded as a fault. pgrep_exit: pgrep prints no pid, an error, and exits with that status;
  # pgrep_exit_times: only for that many calls; pgrep_exit_skip: only after that many calls that work.
  cat > "$T/bin/pgrep" <<'EOF'
#!/bin/bash
mode=""; pat=""; user=""
while [ $# -gt 0 ]; do
  case "$1" in
    -u) user="$2"; shift ;;
    -x) mode=x ;;
    -f) mode=f ;;
    *)  pat="$1" ;;
  esac
  shift
done
[ -n "$user" ] || echo "pgrep without -u: $mode $pat" >> "$STUB_STATE/calls"
[ "${LC_ALL:-}" = C ] || echo "pgrep without LC_ALL=C: $mode $pat" >> "$STUB_STATE/calls"
skip="$(cat "$STUB_STATE/pgrep_exit_skip" 2>/dev/null)"
if [ -s "$STUB_STATE/pgrep_exit" ] && [ "${skip:-0}" -gt 0 ]; then
  echo $((skip - 1)) > "$STUB_STATE/pgrep_exit_skip"
elif [ -s "$STUB_STATE/pgrep_exit" ]; then
  echo "pgrep: Regular expression evaluation error (illegal byte sequence)" >&2
  st="$(cat "$STUB_STATE/pgrep_exit")"
  if [ -s "$STUB_STATE/pgrep_exit_times" ]; then
    n=$(($(cat "$STUB_STATE/pgrep_exit_times") - 1)); echo "$n" > "$STUB_STATE/pgrep_exit_times"
    [ "$n" -gt 0 ] || rm -f "$STUB_STATE/pgrep_exit" "$STUB_STATE/pgrep_exit_times"
  fi
  exit "$st"
fi
found=1
while read -r pid name rest; do
  [ -n "$pid" ] || continue
  if [ "$mode" = x ]; then
    [ "$name" = "$pat" ] || continue
  else
    printf '%s %s\n' "$name" "$rest" | grep -Eq -- "$pat" || continue
  fi
  echo "$pid"; found=0
done < "$STUB_STATE/procs"
exit "$found"
EOF

  # dump: text to print. dump_hang: keep running afterwards, as the real dump of a
  # healthy domain does. dump_exit: exit status when it does not hang.
  cat > "$T/bin/fileproviderctl" <<'EOF'
#!/bin/bash
echo "fileproviderctl $*" >> "$STUB_STATE/calls"
[ -f "$STUB_STATE/dump" ] && cat "$STUB_STATE/dump"
if [ -e "$STUB_STATE/dump_hang" ]; then
  echo $$ > "$STUB_STATE/dump_pid"
  exec sleep 30
fi
[ -f "$STUB_STATE/dump_exit" ] && exit "$(cat "$STUB_STATE/dump_exit")"
exit 0
EOF

  # `env kill -TERM PID` in the script resolves to this stub.
  cat > "$T/bin/kill" <<'EOF'
#!/bin/bash
echo "kill $*" >> "$STUB_STATE/calls"
[ -e "$STUB_STATE/kill_fails" ] && exit 1
if [ -f "$STUB_STATE/procs_after_kill" ]; then cp "$STUB_STATE/procs_after_kill" "$STUB_STATE/procs"; fi
if [ -f "$STUB_STATE/pgrep_exit_after_kill" ]; then cp "$STUB_STATE/pgrep_exit_after_kill" "$STUB_STATE/pgrep_exit"; fi
if [ -f "$STUB_STATE/pgrep_exit_skip_after_kill" ]; then cp "$STUB_STATE/pgrep_exit_skip_after_kill" "$STUB_STATE/pgrep_exit_skip"; fi
exit 0
EOF
  chmod +x "$T/bin/pgrep" "$T/bin/fileproviderctl" "$T/bin/kill"
  OLD_PATH="$PATH"
  PATH="$T/bin:$PATH"
  export PATH
}

teardown() { PATH="$OLD_PATH"; export PATH; rm -rf "$T"; }

procs() { printf '%s\n' "$@" > "$STUB_STATE/procs"; }

# Nothing may be left in the temporary directory, the hanging dump must be gone, and
# pgrep must never have been called for every user or in another locale than C.
assert_clean() { # name
  assert_eq "$1: temporary files removed" "" "$(ls -A "$TMPDIR")"
  assert_eq "$1: pgrep limited to this user, in the C locale" "" "$(grep '^pgrep without' "$STUB_STATE/calls")"
  if [ -f "$STUB_STATE/dump_pid" ]; then
    # the stub is ended asynchronously; give it a moment before judging
    sleep 1
    if kill -0 "$(cat "$STUB_STATE/dump_pid")" 2>/dev/null; then
      bad "$1: dump process ended" "pid $(cat "$STUB_STATE/dump_pid") is still running"
      kill "$(cat "$STUB_STATE/dump_pid")" 2>/dev/null
    else
      ok "$1: dump process ended"
    fi
  fi
}

APP='100 Dropbox /Applications/Dropbox.app/Contents/MacOS/Dropbox'
EXT='200 DropboxFileProvider /Applications/Dropbox.app/Contents/PlugIns/DropboxFileProvider.appex/Contents/MacOS/DropboxFileProvider -x'
FPD='300 fileproviderd /System/Library/PrivateFrameworks/FileProvider.framework/Support/fileproviderd'

[ -f "$SCRIPT" ] || { echo "FAIL script not found: $SCRIPT"; exit 1; }

# --- probe: domain failed to start because its database was locked -----------------
setup
procs "$APP" "$FPD"
cp "$FIX/dump_startup_locked.txt" "$STUB_STATE/dump"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "locked: dropbox_app"            running        "$(sig dropbox_app)"
assert_eq "locked: dropbox_extension"      not_running    "$(sig dropbox_extension)"
assert_eq "locked: fileproviderd"          running        "$(sig fileproviderd)"
assert_eq "locked: dump_result"            ok             "$(sig dump_result)"
assert_eq "locked: domain_state"           startup_failed "$(sig domain_state)"
assert_eq "locked: domain_startup_error"   sqlite_locked  "$(sig domain_startup_error)"
assert_eq "locked: needs_auth"             no             "$(sig needs_auth)"
assert_eq "locked: pending_indexable"      734720         "$(sig pending_indexable)"
assert_eq "locked: stray_sqlite3"          0              "$(sig stray_sqlite3)"
assert_eq "locked: no domain_count without the plist" no  "$(has_sig domain_count)"
assert_clean "locked"
MATCH="$(/bin/bash "$SCRIPT" match 2>/dev/null | head -1 | cut -f1)"
assert_eq "locked: match runs the probe"   fileprovider-domain-startup-locked "$MATCH"
assert_clean "locked, match"
teardown

# --- probe: domain failed to start for another reason ------------------------------
setup
procs "$APP" "$FPD"
cp "$FIX/dump_startup_other.txt" "$STUB_STATE/dump"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "other error: domain_state"         startup_failed "$(sig domain_state)"
assert_eq "other error: domain_startup_error" other          "$(sig domain_startup_error)"
teardown

# --- probe: healthy domain that is still re-indexing; colour codes are removed ------
setup
procs "$APP" "$EXT" "$FPD"
cp "$FIX/dump_alive_reindexing.txt" "$STUB_STATE/dump"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "alive: dropbox_extension"     running "$(sig dropbox_extension)"
assert_eq "alive: domain_state"          alive   "$(sig domain_state)"
assert_eq "alive: domain_startup_error"  none    "$(sig domain_startup_error)"
assert_eq "alive: index_dropped"         no      "$(sig index_dropped)"
assert_eq "alive: sync_anchor_drop"      no      "$(sig sync_anchor_drop)"
assert_eq "alive: last_drop_reason"      "Error while indexing a batch" "$(sig last_drop_reason)"
assert_eq "alive: last_drop_date"        "2026-01-01 00:00:00 +0000"    "$(sig last_drop_date)"
assert_eq "alive: pending_indexable"     602720  "$(sig pending_indexable)"
assert_eq "alive: total_indexable"       1282895 "$(sig total_indexable)"
teardown

# --- probe: the index is dropped and the reason names the sync anchor ---------------
setup
procs "$APP" "$EXT" "$FPD"
cp "$FIX/dump_sync_anchor_dropped.txt" "$STUB_STATE/dump"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "anchor: sync_anchor_drop" yes "$(sig sync_anchor_drop)"
assert_eq "anchor: index_dropped"    yes "$(sig index_dropped)"
teardown

# --- probe: fields that are not printed are reported as unknown or left out ---------
setup
procs "$APP" "$EXT" "$FPD"
cp "$FIX/dump_alive_no_indexer.txt" "$STUB_STATE/dump"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "no indexer: domain_state"      alive   "$(sig domain_state)"
assert_eq "no indexer: needs_auth"        unknown "$(sig needs_auth)"
assert_eq "no indexer: index_dropped"     unknown "$(sig index_dropped)"
assert_eq "no indexer: sync_anchor_drop"  unknown "$(sig sync_anchor_drop)"
assert_eq "no indexer: no pending_indexable line" no "$(has_sig pending_indexable)"
assert_eq "no indexer: no last_drop_reason line"  no "$(has_sig last_drop_reason)"
teardown

# --- probe: a state line this tool does not know ------------------------------------
setup
procs "$APP" "$EXT" "$FPD"
cp "$FIX/dump_unknown_state.txt" "$STUB_STATE/dump"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "unknown state: domain_state" unknown "$(sig domain_state)"
assert_eq "unknown state: no domain_startup_error line" no "$(has_sig domain_startup_error)"
teardown

# --- probe: domain registered but nothing is serving it ----------------------------
setup
procs "$FPD"
cp "$FIX/dump_no_process.txt" "$STUB_STATE/dump"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "no process: dropbox_app"   not_running "$(sig dropbox_app)"
assert_eq "no process: domain_state"  no_process  "$(sig domain_state)"
teardown

# --- probe: Dropbox has no File Provider domain on this Mac ------------------------
setup
procs "$FPD"
cp "$FIX/dump_no_provider.txt" "$STUB_STATE/dump"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "no provider: dump_result"  no_provider "$(sig dump_result)"
assert_eq "no provider: domain_state" absent      "$(sig domain_state)"
teardown

# --- probe: the dump command fails ---------------------------------------------------
setup
procs "$APP" "$EXT" "$FPD"
echo 1 > "$STUB_STATE/dump_exit"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "dump fails: dump_result"  failed  "$(sig dump_result)"
assert_eq "dump fails: domain_state" unknown "$(sig domain_state)"
teardown

# --- probe: the dump never prints anything; the probe gives up, nothing is left -----
setup
procs "$APP" "$EXT" "$FPD"
: > "$STUB_STATE/dump_hang"
start=$(date +%s)
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
elapsed=$(( $(date +%s) - start ))
assert_eq "hang: dump_result"  timeout "$(sig dump_result)"
assert_eq "hang: domain_state" unknown "$(sig domain_state)"
if [ "$elapsed" -le 10 ]; then ok "hang: probe returns within the wait"; else bad "hang: probe returns within the wait" "took ${elapsed}s"; fi
assert_clean "hang"
teardown

# --- probe: the dump prints the provider header, then stalls -----------------------
# This is not "Dropbox has no domain": the domain was never reached.
setup
procs "$APP" "$EXT" "$FPD"
cp "$FIX/dump_header_only.txt" "$STUB_STATE/dump"
: > "$STUB_STATE/dump_hang"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "stall after header: dump_result"  timeout "$(sig dump_result)"
assert_eq "stall after header: domain_state" unknown "$(sig domain_state)"
MATCH="$(/bin/bash "$SCRIPT" match 2>/dev/null | head -1 | cut -f1)"
assert_eq "stall after header: fits the deadlock entry" fileprovider-xpc-deadlock "$MATCH"
assert_clean "stall after header"
teardown

# --- probe: the dump stalls in the middle of a number -------------------------------
setup
procs "$APP" "$EXT" "$FPD"
cp "$FIX/dump_cut_mid_number.txt" "$STUB_STATE/dump"
: > "$STUB_STATE/dump_hang"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "cut mid-number: dump_result" timeout "$(sig dump_result)"
assert_eq "cut mid-number: no pending_indexable line" no "$(has_sig pending_indexable)"
teardown

# --- probe: a full dump that keeps printing after the fields we need ---------------
setup
procs "$APP" "$EXT" "$FPD"
cp "$FIX/dump_alive_idle.txt" "$STUB_STATE/dump"
: > "$STUB_STATE/dump_hang"
start=$(date +%s)
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
elapsed=$(( $(date +%s) - start ))
assert_eq "long dump: dump_result"  ok    "$(sig dump_result)"
assert_eq "long dump: domain_state" alive "$(sig domain_state)"
if [ "$elapsed" -le 10 ]; then ok "long dump: probe stops reading early"; else bad "long dump: probe stops reading early" "took ${elapsed}s"; fi
assert_clean "long dump"
teardown

# --- probe: interrupted while the dump hangs ----------------------------------------
setup
procs "$APP" "$EXT" "$FPD"
: > "$STUB_STATE/dump_hang"
export DROPBOX_FIX_DUMP_WAIT=20
start=$(date +%s)
/bin/bash "$SCRIPT" probe >/dev/null 2>&1 &
probe_pid=$!
sleep 2
kill -TERM "$probe_pid"
wait "$probe_pid" 2>/dev/null
elapsed=$(( $(date +%s) - start ))
if [ "$elapsed" -le 8 ]; then ok "interrupted: probe stops promptly"; else bad "interrupted: probe stops promptly" "took ${elapsed}s"; fi
assert_clean "interrupted"
teardown

# --- probe: more than one Dropbox domain --------------------------------------------
setup
procs "$APP" "$EXT" "$FPD"
cp "$FIX/dump_alive_idle.txt" "$STUB_STATE/dump"
cp "$FIX/domains_1.plist" "$DROPBOX_FIX_DOMAINS_PLIST"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "one domain: domain_count" 1     "$(sig domain_count)"
assert_eq "one domain: domain_state" alive "$(sig domain_state)"
cp "$FIX/domains_2.plist" "$DROPBOX_FIX_DOMAINS_PLIST"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "two domains: domain_count" 2       "$(sig domain_count)"
assert_eq "two domains: domain_state" unknown "$(sig domain_state)"
assert_eq "two domains: no pending_indexable line" no "$(has_sig pending_indexable)"
teardown

# --- probe: sqlite3 processes left on Dropbox's own database -----------------------
setup
procs "$APP" "$EXT" "$FPD" \
  '401 sqlite3 sqlite3 /tmp/d/.dropbox/instance1/sync_fp/nucleus.sqlite3 .tables' \
  '402 sqlite3 sqlite3 /tmp/d/.dropbox/instance1/sync_fp/nucleus.sqlite3 VACUUM' \
  '403 sqlite3 sqlite3 /tmp/other.db'
cp "$FIX/dump_alive_idle.txt" "$STUB_STATE/dump"
OUT="$(/bin/bash "$SCRIPT" probe 2>/dev/null)"
assert_eq "stray: stray_sqlite3 counts only nucleus" 2 "$(sig stray_sqlite3)"
teardown

# spec-example: fileprovider-probe / a failed lookup is reported as unknown
# pgrep exits 3 on an internal error and 2 on bad options; neither says that nothing runs.
for st in 3 2; do
  setup
  procs "$APP" "$EXT" "$FPD"
  echo "$st" > "$STUB_STATE/pgrep_exit"
  cp "$FIX/dump_alive_idle.txt" "$STUB_STATE/dump"
  OUT="$(/bin/bash "$SCRIPT" probe 2>"$T/stderr")"; rc=$?
  assert_eq "pgrep exits $st: probe exit status" 0 "$rc"
  assert_eq "pgrep exits $st: stderr names each signal, its lookup and the status" \
    "dropbox_app is unknown: pgrep -x Dropbox failed with exit status $st
dropbox_extension is unknown: pgrep -f DropboxFileProvider\\.appex/Contents/MacOS/DropboxFileProvider failed with exit status $st
fileproviderd is unknown: pgrep -x fileproviderd failed with exit status $st
stray_sqlite3 is unknown: pgrep -f sqlite3.*nucleus\\.sqlite3 failed with exit status $st" "$(grep ' is unknown: ' "$T/stderr")"
  assert_eq "pgrep exits $st: pgrep's own error is kept" 4 "$(grep -c 'illegal byte sequence' "$T/stderr")"
  assert_eq "pgrep exits $st: the four lines of the lookups" \
    "dropbox_app=unknown dropbox_extension=unknown fileproviderd=unknown stray_sqlite3=unknown" \
    "$(printf '%s\n' "$OUT" | grep -E '^(dropbox_app|dropbox_extension|fileproviderd|stray_sqlite3)=' | tr '\n' ' ' | sed 's/ $//')"
  assert_eq "pgrep exits $st: the dump is still read" alive "$(sig domain_state)"
  printf '%s\n' "$OUT" > "$T/signals"
  FROM_FILE="$(/bin/bash "$SCRIPT" match "$T/signals" 2>"$T/stderr")"; rc=$?
  assert_eq "pgrep exits $st: match on the saved signals looks nothing up" "" "$(grep 'is unknown\|illegal byte sequence' "$T/stderr")"
  case "$rc" in 0|3) ok "pgrep exits $st: match compared the saved signals" ;; *) bad "pgrep exits $st: match compared the saved signals" "exit status $rc" ;; esac
  MATCH="$(/bin/bash "$SCRIPT" match 2>"$T/stderr")"; rc=$?
  assert_eq "pgrep exits $st: match without a file says which signals are unknown" 4 "$(grep -c ' is unknown: pgrep .* failed with exit status' "$T/stderr")"
  assert_eq "pgrep exits $st: both ways of match agree" "$FROM_FILE" "$MATCH"
  case "$rc" in 0|3) ok "pgrep exits $st: match compared the signals" ;; *) bad "pgrep exits $st: match compared the signals" "exit status $rc" ;; esac
  MATCH="$(printf '%s\n' "$MATCH" | cut -f1 | tr '\n' ' ')"
  case " $MATCH" in
    *" dropbox-app-not-running "*|*" stray-sqlite3-on-nucleus "*) bad "pgrep exits $st: no entry that rests on these signals" "$MATCH" ;;
    *) ok "pgrep exits $st: no entry that rests on these signals" ;;
  esac
  assert_clean "pgrep exits $st"
  teardown
done

# spec-example: fileprovider-probe / a process whose arguments are not valid UTF-8
# The system's pgrep in a UTF-8 locale, with two real processes of this user: one whose
# arguments hold bytes that are not UTF-8, one whose arguments name the Dropbox extension.
setup
printf '#!/bin/bash\necho "system pgrep" >> "$STUB_STATE/calls"\nexec /usr/bin/pgrep "$@"\n' > "$T/bin/pgrep"
cp "$FIX/dump_alive_idle.txt" "$STUB_STATE/dump"
odd_pid=""; ext_pid=""
trap 'kill $odd_pid $ext_pid 2>/dev/null' EXIT; trap 'exit 130' INT; trap 'exit 143' TERM HUP
( exec -a "$(printf 'sleeper-\377\376')" /bin/sleep 60 ) & odd_pid=$!
( exec -a "$T/Dropbox.app/Contents/PlugIns/DropboxFileProvider.appex/Contents/MacOS/DropboxFileProvider" /bin/sleep 60 ) & ext_pid=$!
both_run() { # the two processes run under the names given to them
  LC_ALL=C ps -o args= -p "$odd_pid" | LC_ALL=C grep -q '^sleeper-' && LC_ALL=C ps -o args= -p "$ext_pid" | LC_ALL=C grep -q '/DropboxFileProvider 60$'
}
n=0; while ! both_run && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
both_run && ready=yes || ready=no
assert_eq "invalid UTF-8 in arguments: both processes run before the probe" yes "$ready"
OUT="$(env -u LC_ALL -u LC_CTYPE LANG=en_US.UTF-8 /bin/bash "$SCRIPT" probe 2>/dev/null)"
env -u LC_ALL -u LC_CTYPE LANG=en_US.UTF-8 /usr/bin/pgrep -u "$(id -un)" -x no-such-name >/dev/null 2>&1; raw=$?
both_run && ok "invalid UTF-8 in arguments: both processes ran during the probe" || bad "invalid UTF-8 in arguments: both processes ran during the probe" "$(ps -o args= -p "$odd_pid,$ext_pid")"
assert_eq "invalid UTF-8 in arguments: the probe used the system's pgrep" 4 "$(grep -c '^system pgrep' "$STUB_STATE/calls")"
kill "$odd_pid" "$ext_pid" 2>/dev/null; wait "$odd_pid" "$ext_pid" 2>/dev/null
trap - EXIT INT TERM HUP
[ "$ready" = no ] || [ "$raw" -eq 3 ] || echo "note: pgrep exited $raw, not 3, in a UTF-8 locale with such a process; this macOS may not have the problem of #68"
assert_eq "invalid UTF-8 in arguments: the extension is found" running "$(sig dropbox_extension)"
for s in dropbox_app fileproviderd; do
  case "$(sig $s)" in running|not_running) ok "invalid UTF-8 in arguments: $s is looked up" ;; *) bad "invalid UTF-8 in arguments: $s is looked up" "$(sig $s)" ;; esac
done
case "$(sig stray_sqlite3)" in *[!0-9]*|'') bad "invalid UTF-8 in arguments: stray_sqlite3 is a number" "$(sig stray_sqlite3)" ;; *) ok "invalid UTF-8 in arguments: stray_sqlite3 is a number" ;; esac
teardown

# spec-example: fileprovider-probe / the knowledge base lists unknown
for s in dropbox_app dropbox_extension fileproviderd; do
  V="$(plutil -extract "signals.$s.values" json -o - "$REPO_ROOT/plugin/data/problems.json" 2>/dev/null)"
  case "$V" in *'"unknown"'*) ok "knowledge base: $s can be unknown" ;; *) bad "knowledge base: $s can be unknown" "$V" ;; esac
done

# spec-example: fileprovider-probe / the skill says what unknown means
LINE="$(grep 'stray_sqlite3' "$REPO_ROOT/plugin/skills/dropbox-fix/SKILL.md" | grep 'unknown')"
assert_eq "skill: one paragraph on a failed lookup" 1 "$(printf '%s' "$LINE" | grep -c .)"
for w in '不當成 `not_running` 或 0' 'illegal byte sequence' 'LC_ALL=C pgrep' 'failed with exit status'; do
  case "$LINE" in *"$w"*) ok "skill: a failed lookup: $w" ;; *) bad "skill: a failed lookup: $w" "$LINE" ;; esac
done

# spec-example: fileprovider-probe / the skill matches the signals it showed
STEP1="$(awk '/^## Step 1/{f=1} /^## Step 2/{f=0} f' "$REPO_ROOT/plugin/skills/dropbox-fix/SKILL.md")"
for w in 'dropbox-fix.sh probe > "$f"' 'signals file: $f' '不再量一次'; do
  case "$STEP1" in *"$w"*) ok "skill: Step 1 keeps the signals: $w" ;; *) bad "skill: Step 1 keeps the signals: $w" "not in Step 1" ;; esac
done
STEP2="$(awk '/^## Step 2/{f=1} /^## Step 3/{f=0} f' "$REPO_ROOT/plugin/skills/dropbox-fix/SKILL.md")"
assert_eq "skill: Step 2 runs match on the saved signals only" 'dropbox-fix.sh match <signals file 的路徑>' "$(printf '%s\n' "$STEP2" | grep '^dropbox-fix.sh match')"
for w in '沒辦法判斷' '不符合' '個人條目' 'problems.json'; do
  case "$STEP2" in *"$w"*) ok "skill: Step 2 on a failed lookup: $w" ;; *) bad "skill: Step 2 on a failed lookup: $w" "not in Step 2" ;; esac
done

# --- restart-fileproviderd ---------------------------------------------------------
setup
procs "$APP" "$FPD"
printf '%s\n' "$APP" '301 fileproviderd /System/Library/PrivateFrameworks/FileProvider.framework/Support/fileproviderd' > "$STUB_STATE/procs_after_kill"
OUT="$(/bin/bash "$SCRIPT" restart-fileproviderd 2>&1)"; rc=$?
assert_eq "restart: exit status"       0 "$rc"
assert_eq "restart: sends TERM to the old pid" "kill -TERM 300" "$(grep '^kill' "$STUB_STATE/calls")"
case "$OUT" in *301*) ok "restart: reports the new pid" ;; *) bad "restart: reports the new pid" "$OUT" ;; esac
assert_clean "restart"
teardown

# spec-example: fileprovider-probe / a daemon that is not running or does not come back
says() { # name, text: $OUT holds the text and does not call it a failed lookup
  case "$OUT" in *"$2"*) ok "$1: says \"$2\"" ;; *) bad "$1: says \"$2\"" "$OUT" ;; esac
  case "$OUT" in *"could not be looked up"*) bad "$1: not called a failed lookup" "$OUT" ;; *) ok "$1: not called a failed lookup" ;; esac
}
setup
procs "$APP"
OUT="$(/bin/bash "$SCRIPT" restart-fileproviderd 2>&1)"; rc=$?
assert_eq "restart, not running: exit status" 1 "$rc"
says "restart, not running" "is not running"
assert_eq "restart, not running: nothing is killed" "" "$(grep '^kill' "$STUB_STATE/calls")"
teardown

setup
procs "$APP" "$FPD"
printf '%s\n' "$APP" > "$STUB_STATE/procs_after_kill"
OUT="$(/bin/bash "$SCRIPT" restart-fileproviderd 2>&1)"; rc=$?
assert_eq "restart, never comes back: exit status" 2 "$rc"
says "restart, never comes back" "no new one appeared"
teardown

# The signal was accepted but the same process is still there: that is not a restart.
setup
procs "$APP" "$FPD"
OUT="$(/bin/bash "$SCRIPT" restart-fileproviderd 2>&1)"; rc=$?
assert_eq "restart, same pid stays: exit status" 2 "$rc"
says "restart, same pid stays" "no new one appeared"
teardown

setup
procs "$APP" "$FPD"
: > "$STUB_STATE/kill_fails"
OUT="$(/bin/bash "$SCRIPT" restart-fileproviderd 2>&1)"; rc=$?
assert_eq "restart, kill refused: exit status" 1 "$rc"
teardown

# spec-example: fileprovider-probe / restart with a lookup that fails signals nothing
for st in 3 2; do
  setup
  procs "$APP" "$FPD"
  echo "$st" > "$STUB_STATE/pgrep_exit"
  OUT="$(/bin/bash "$SCRIPT" restart-fileproviderd 2>&1 >/dev/null)"; rc=$?
  assert_eq "restart, lookup exits $st: exit status" 1 "$rc"
  assert_eq "restart, lookup exits $st: nothing is killed" "" "$(grep '^kill' "$STUB_STATE/calls")"
  case "$OUT" in *"could not be looked up (pgrep failed with exit status $st)"*) ok "restart, lookup exits $st: stderr says so" ;; *) bad "restart, lookup exits $st: stderr says so" "$OUT" ;; esac
  case "$OUT" in *"illegal byte sequence"*) ok "restart, lookup exits $st: pgrep's own error is kept" ;; *) bad "restart, lookup exits $st: pgrep's own error is kept" "$OUT" ;; esac
  case "$OUT" in *"is not running"*) bad "restart, lookup exits $st: does not say it is not running" "$OUT" ;; *) ok "restart, lookup exits $st: does not say it is not running" ;; esac
  teardown
done

# spec-example: fileprovider-probe / restart whose result cannot be looked up
# every: no lookup after the signal works. last: the first ones still find the old pid.
for case in every last; do
  setup
  procs "$APP" "$FPD"
  echo 3 > "$STUB_STATE/pgrep_exit_after_kill"
  [ "$case" = every ] || echo $((DROPBOX_FIX_RESTART_WAIT - 1)) > "$STUB_STATE/pgrep_exit_skip_after_kill"
  OUT="$(/bin/bash "$SCRIPT" restart-fileproviderd 2>&1 >/dev/null)"; rc=$?
  assert_eq "restart, result unknown ($case): exit status" 2 "$rc"
  assert_eq "restart, result unknown ($case): the old one was signalled" "kill -TERM 300" "$(grep '^kill' "$STUB_STATE/calls")"
  case "$OUT" in *"could not be looked up afterwards (pgrep failed with exit status 3)"*"is not known"*) ok "restart, result unknown ($case): stderr says so" ;; *) bad "restart, result unknown ($case): stderr says so" "$OUT" ;; esac
  case "$OUT" in *"illegal byte sequence"*) ok "restart, result unknown ($case): pgrep's own error is kept" ;; *) bad "restart, result unknown ($case): pgrep's own error is kept" "$OUT" ;; esac
  case "$OUT" in *"no new one appeared"*) bad "restart, result unknown ($case): does not say that none appeared" "$OUT" ;; *) ok "restart, result unknown ($case): does not say that none appeared" ;; esac
  teardown
done

# spec-example: fileprovider-probe / a lookup that fails once does not decide the restart
# The first lookup after the signal fails, the next one works: what it finds decides. old: the
# process that was signalled is still there.
for case in new none old; do
  setup
  procs "$APP" "$FPD"
  case "$case" in
    new)  printf '%s\n' "$APP" "${FPD/300/301}" > "$STUB_STATE/procs_after_kill" ;;
    none) printf '%s\n' "$APP" > "$STUB_STATE/procs_after_kill" ;;
  esac
  echo 3 > "$STUB_STATE/pgrep_exit_after_kill"; echo 1 > "$STUB_STATE/pgrep_exit_times"
  OUT="$(/bin/bash "$SCRIPT" restart-fileproviderd 2>&1)"; rc=$?
  if [ "$case" = new ]; then
    assert_eq "restart, one lookup fails, then a new one: exit status" 0 "$rc"
    case "$OUT" in *"pid 300 -> 301"*) ok "restart, one lookup fails, then a new one: reports it" ;; *) bad "restart, one lookup fails, then a new one: reports it" "$OUT" ;; esac
  else
    assert_eq "restart, one lookup fails, then $case: exit status" 2 "$rc"
    case "$OUT" in *"no new one appeared"*) ok "restart, one lookup fails, then $case: says that none appeared" ;; *) bad "restart, one lookup fails, then $case: says that none appeared" "$OUT" ;; esac
    case "$OUT" in *"could not be looked up"*) bad "restart, one lookup fails, then $case: not called a failed lookup" "$OUT" ;; *) ok "restart, one lookup fails, then $case: not called a failed lookup" ;; esac
  fi
  [ ! -e "$STUB_STATE/pgrep_exit" ] && ok "restart, one lookup fails, then $case: the failing lookup happened" || bad "restart, one lookup fails, then $case: the failing lookup happened" "still armed"
  teardown
done

# spec-example: fileprovider-probe / only the first of two daemons is signalled
setup
procs "$APP" "$FPD" "${FPD/300/310}"
printf '%s\n' "$APP" "${FPD/300/301}" > "$STUB_STATE/procs_after_kill"
OUT="$(/bin/bash "$SCRIPT" restart-fileproviderd 2>&1)"; rc=$?
assert_eq "restart, two pids: exit status" 0 "$rc"
assert_eq "restart, two pids: only the first one is signalled" "kill -TERM 300" "$(sed -n '/^kill/,$p' "$STUB_STATE/calls")"
teardown

# spec-example: fileprovider-probe / the skill tells the exit codes of a restart apart
LINE="$(grep '^`restart-fileproviderd` 的結束碼' "$REPO_ROOT/plugin/skills/dropbox-fix/SKILL.md")"
for w in 'could not be looked up' 'no new one appeared' 'stderr' 'dropbox-fix.sh probe' '再失敗就停下'; do
  case "$LINE" in *"$w"*) ok "skill: exit codes of a restart: $w" ;; *) bad "skill: exit codes of a restart: $w" "$LINE" ;; esac
done

# --- usage -------------------------------------------------------------------------
setup
/bin/bash "$SCRIPT" no-such-command >/dev/null 2>&1; rc=$?
assert_eq "unknown subcommand: exit status" 64 "$rc"
/bin/bash "$SCRIPT" show >/dev/null 2>&1; rc=$?
assert_eq "show without an id: exit status" 64 "$rc"
teardown

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
