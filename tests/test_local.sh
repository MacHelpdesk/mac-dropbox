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
#     $STUB_STATE/refuse (the read fails at once and the file stays dataless); a file listed
#     in $STUB_STATE/slow is made local only after a read of about five seconds; one listed in
#     $STUB_STATE/quick waits (at most ten seconds) for $STUB_STATE/quick_release and is then
#     made local; every read writes the file's name to $STUB_STATE/read_started when it starts
#     and drops it from $STUB_STATE/read_ended; a read that gets past the hang branch writes
#     its name to $STUB_STATE/read_ended when its stub exits, also when TERM ends it (not when
#     KILL does), and a hanging read (hang) execs sleep and records no end; the marks are kept
#     per file name, as every list here is;
#   - a file's allocated blocks (stat %b) come from $STUB_STATE/blocks, one "name<TAB>blocks"
#     line per file name (no line means 0); once the file's first read has started, a file
#     listed in $STUB_STATE/grow gets one more block at every %b read, as a file that is
#     downloading, up to the count given for it in $STUB_STATE/grow_max ("name<TAB>count", no
#     cap without a line); the reads before the file's first read starts (the scan's, the
#     first one of that read) do not count as growth; a %b read of a file whose latest read has ended
#     appends its name to $STUB_STATE/b_after_end; every %b read adds a line `blocks <name>`
#     to $STUB_STATE/fake_clock_log (see fake_clock_env); a %b read of a file listed in
#     $STUB_STATE/bad_blocks prints `12a`, a value that is not a whole number;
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

assert_lacks() { # name needle haystack
  case "$3" in
    *"$2"*) bad "$1" "[$2] found in [$3]" ;;
    *)      ok "$1" ;;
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
  unset DROPBOX_FIX_READ_MAX
  export DROPBOX_FIX_KILL_WAIT=2
  export DROPBOX_FIX_PAUSE=0
  export DROPBOX_FIX_TOOL="$TOOL_BIN"
  # dropbox-run asks Terminal through /usr/bin/osascript, not PATH; this names the stub.
  export DROPBOX_FIX_OSASCRIPT="$T/bin/osascript"
  mkdir -p "$STUB_STATE" "$HOME" "$TMPDIR" "$T/bin"
  : > "$STUB_STATE/flags"
  : > "$STUB_STATE/calls"
  : > "$STUB_STATE/stubborn"
  : > "$STUB_STATE/refuse"
  : > "$STUB_STATE/hang"
  : > "$STUB_STATE/hang_pids"
  : > "$STUB_STATE/blocks"
  : > "$STUB_STATE/grow"
  : > "$STUB_STATE/grow_calls"
  : > "$STUB_STATE/grow_max"
  : > "$STUB_STATE/bad_blocks"
  : > "$STUB_STATE/slow"
  : > "$STUB_STATE/quick"
  : > "$STUB_STATE/read_started"
  : > "$STUB_STATE/read_ended"
  : > "$STUB_STATE/b_after_end"
  : > "$STUB_STATE/fake_clock_log"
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
  flags="$(STUB_NAME="$name" awk -F'\t' '$1 == ENVIRON["STUB_NAME"] { print $2; exit }' "$STUB_STATE/flags")"   # not -v: awk reads a backslash in it
  [ -n "$flags" ] || flags="-"
  blocks="$(STUB_NAME="$name" awk -F'\t' '$1 == ENVIRON["STUB_NAME"] { print $2; exit }' "$STUB_STATE/blocks")"
  [ -n "$blocks" ] || blocks=0
  case "$fmt" in
    *%b*)
      printf 'blocks %s\n' "$name" >> "$STUB_STATE/fake_clock_log"
      started=no
      grep -qxF "$name" "$STUB_STATE/read_started" && started=yes
      grep -qxF "$name" "$STUB_STATE/read_ended" && printf '%s\n' "$name" >> "$STUB_STATE/b_after_end"
      if grep -qxF "$name" "$STUB_STATE/grow" && [ "$started" = yes ]; then
        printf '%s\n' "$name" >> "$STUB_STATE/grow_calls"
        grown="$(grep -cxF "$name" "$STUB_STATE/grow_calls")"
        cap="$(STUB_NAME="$name" awk -F'\t' '$1 == ENVIRON["STUB_NAME"] { print $2; exit }' "$STUB_STATE/grow_max")"
        if [ -n "$cap" ] && [ "$grown" -gt "$cap" ]; then grown="$cap"; fi
        blocks=$((blocks + grown))
      fi
      if grep -qxF "$name" "$STUB_STATE/bad_blocks"; then blocks=12a; fi ;;
  esac
  out="${fmt//"%z"/$size}"
  out="${out//"%Sf"/$flags}"
  out="${out//"%b"/$blocks}"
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
echo "$(/bin/date +%s) $name" >> "$STUB_STATE/read_at"
printf '%s\n' "$name" >> "$STUB_STATE/read_started"
# A new read of the file has not ended yet: drop its earlier end mark.
grep -vxF -- "$name" "$STUB_STATE/read_ended" > "$STUB_STATE/read_ended.new"; mv "$STUB_STATE/read_ended.new" "$STUB_STATE/read_ended"
if [ -f "$STUB_STATE/block" ] && grep -qxF "$name" "$STUB_STATE/block"; then
  echo $$ >> "$STUB_STATE/hang_pids"
  echo $PPID >> "$STUB_STATE/dd_parents"
  while [ ! -e "$STUB_STATE/release" ]; do sleep 0.2; done
fi
if grep -qxF "$name" "$STUB_STATE/hang"; then
  echo $$ >> "$STUB_STATE/hang_pids"
  exec sleep 30
fi
# Every read from here on returns; its end is recorded when this stub exits.
trap 'printf "%s\n" "$name" >> "$STUB_STATE/read_ended"' EXIT
if grep -qxF "$name" "$STUB_STATE/quick"; then
  n=0
  while [ ! -e "$STUB_STATE/quick_release" ] && [ "$n" -lt 200 ]; do sleep 0.05; n=$((n + 1)); done
fi
if grep -qxF "$name" "$STUB_STATE/slow"; then
  echo $$ >> "$STUB_STATE/hang_pids"
  sleep 5
fi
grep -qxF "$name" "$STUB_STATE/stubborn" && exit 0
if grep -qxF "$name" "$STUB_STATE/refuse"; then echo "dd: $src: Operation not permitted" >&2; exit 1; fi
STUB_NAME="$name" awk -F'\t' -v OFS='\t' '
  $1 == ENVIRON["STUB_NAME"] {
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
echo call >> "$STUB_STATE/osa_calls"
cat > "$STUB_STATE/osa_stdin"
echo $$ > "$STUB_STATE/osa_pid"
case "$(cat "$STUB_STATE/osa_mode" 2>/dev/null)" in
  fail) echo "execution error: Not authorized to send Apple events to Terminal. (-1743)" >&2; exit 1 ;;
  fail_after_start) "$2" run "$3" >/dev/null 2>&1; echo "execution error: no reply (-1712)" >&2; exit 1 ;;
  hang) exec sleep 30 ;;
esac
echo "tab 1 of window id 1"
exit 0
EOF
  # pgrep answers fileproviderd's pid from $STUB_STATE/fpd, one line per call in order and the
  # last one repeated; a line `none` prints nothing and exits 1 (no such process), a line
  # `error` prints no pid and exits 3, as pgrep does on an internal error, and `error 2` exits 2. Without the file it answers 100, so the pid never changes. A call in another locale
  # than C (#68) is recorded in $STUB_STATE/pgrep_locale.
  cat > "$T/bin/pgrep" <<'EOF'
#!/bin/bash
f="$STUB_STATE/fpd"
[ "${LC_ALL:-}" = C ] || echo "pgrep $*" >> "$STUB_STATE/pgrep_locale"
if [ -s "$f" ]; then
  line="$(head -1 "$f")"
  if [ "$(wc -l < "$f" | tr -d ' ')" -gt 1 ]; then tail -n +2 "$f" > "$f.new" && mv "$f.new" "$f"; fi
  [ "$line" != none ] || exit 1
  case "$line" in error*) echo "pgrep: Regular expression evaluation error (illegal byte sequence)" >&2; set -- $line; exit "${2:-3}" ;; esac
  echo "$line"
else
  echo 100
fi
EOF
  chmod +x "$T/bin/stat" "$T/bin/df" "$T/bin/dd" "$T/bin/osascript" "$T/bin/pgrep"
  OLD_PATH="$PATH"
  PATH="$T/bin:$PATH"
  export PATH
}

teardown() { PATH="$OLD_PATH"; export PATH; rm -rf "$T"; }

mkfile() { # path under the Dropbox folder, size in bytes, flags ("" for none), [allocated blocks]
  mkdir -p "$(dirname "$DBX/$1")"
  head -c "$2" /dev/zero > "$DBX/$1"
  local key="${1##*/}"
  key="${key//$'\n'/|}"   # the stubs look files up by name, with a newline written as |
  [ -n "$3" ] && printf '%s\t%s\n' "$key" "$3" >> "$STUB_STATE/flags"
  [ -n "${4:-}" ] && printf '%s\t%s\n' "$key" "$4" >> "$STUB_STATE/blocks"
  return 0
}

# A BASH_ENV file for download: while $STUB_STATE/stuck exists, `kill -0` and `kill -9` of a read
# the dd stub recorded do nothing but report success, so the read looks as if it survived TERM
# and KILL; TERM itself goes to the real builtin, so no read is left running afterwards.
stuck_env() { # prints the path of the file
  cat > "$T/stuck_env" <<'EOF'
kill() {
  if [ -e "$STUB_STATE/stuck" ] && [ $# -eq 2 ] && grep -qxF -- "$2" "$STUB_STATE/hang_pids" 2>/dev/null; then
    case "$1" in -0|-9) return 0 ;; esac
  fi
  builtin kill "$@"
}
EOF
  printf '%s\n' "$T/stuck_env"
}

# A BASH_ENV file for download that puts the shell's clock on a fake one, so the Examples
# that hinge on a second are exact. It unsets SECONDS, which makes it a plain variable that no
# longer follows real time, and sets it to 1000; a DEBUG trap (functrace, so it runs inside
# read_one) then moves it: one second at each `sleep 1` (stop_read's too), FAKE_SAMPLE_COST
# seconds at each of read_one's %b reads, the one before the read starts and the samples
# (default 3, which is how a slow stat looks on the clock), and 1000 seconds at download's own
# `t0=$SECONDS`, before each read (download and read_one use SECONDS only as differences taken
# after that line). Before every command the trap checks that
# SECONDS is still the value it set last; when it is not (it runs on real time, or the script
# set it) the trap leaves fake_clock_off.
# The trap writes what it sees to $STUB_STATE/fake_clock_log, one line each, in order, with the
# file's name: `jump` (the one of 1000 seconds), `first` (read_one's %b read before the read
# starts), `read` (read_one's `READ_PID=$!`: the read was
# started), `pause` (read_one's `sleep 1`), `sample` (read_one's %b sample) and `end`
# (download's `rc=$?`, right after read_one). The stat stub adds `blocks` at every %b read.
# Before a sample the trap waits until read_started lists the file as many times as the log has
# a `read` of it, so it waits for the current read of the file, also when the file is read
# again, and the order of events does not depend on how fast the dd stub starts. It waits at
# most FAKE_START_TICKS rounds (default 100) of 0.05 seconds and a grep, then leaves
# fake_clock_late.
# With an argument, the file starts with the stuck_env kill function.
fake_clock_env() { # [stuck]; prints the path of the file
  : > "$T/fake_clock_env"
  [ "${1:-}" = stuck ] && cat "$(stuck_env)" >> "$T/fake_clock_env"
  cat >> "$T/fake_clock_env" <<'EOF'
set -T
unset SECONDS
SECONDS=1000
__FAKE_CLOCK=1000
__fc_log() { printf "%s %s\n" "$1" "${2##*/}" >> "$STUB_STATE/fake_clock_log"; }
__fc_count() { grep -cxF -- "$1" "$2" 2>/dev/null; }
__fc_wait() { # file: until its current read has started
  local n=0 k
  k=$(__fc_count "read ${1##*/}" "$STUB_STATE/fake_clock_log")
  while [ "$(__fc_count "${1##*/}" "$STUB_STATE/read_started")" -lt "$k" ]; do
    [ "$n" -lt "${FAKE_START_TICKS:-100}" ] || { : > "$STUB_STATE/fake_clock_late"; return 0; }
    /bin/sleep 0.05; n=$((n + 1))
  done
}
trap '[ "$SECONDS" = "$__FAKE_CLOCK" ] || : > "$STUB_STATE/fake_clock_off"
case "${FUNCNAME[0]:-} $BASH_COMMAND" in
  "read_one sleep 1") __FAKE_CLOCK=$((__FAKE_CLOCK + 1)); __fc_log pause "$1" ;;
  *" sleep 1") __FAKE_CLOCK=$((__FAKE_CLOCK + 1)) ;;
  "download t0=\$SECONDS") __FAKE_CLOCK=$((__FAKE_CLOCK + 1000)); __fc_log jump "$f" ;;
  "read_one last="*blocks_of*) __fc_log first "$1"; __FAKE_CLOCK=$((__FAKE_CLOCK + ${FAKE_SAMPLE_COST:-3})) ;;
  "read_one READ_PID=\$!") __fc_log read "$1" ;;
  "read_one now="*blocks_of*) __fc_wait "$1"; __fc_log sample "$1"; __FAKE_CLOCK=$((__FAKE_CLOCK + ${FAKE_SAMPLE_COST:-3})) ;;
  "download rc=\$?") __fc_log end "$f" ;;
esac; SECONDS=$__FAKE_CLOCK' DEBUG
EOF
  printf '%s\n' "$T/fake_clock_env"
}
# Checks the harness and the log of a run with fake_clock_env. The first check fails when the
# trap missed one of the six lines of the script it matches by their text, when it left
# fake_clock_late or fake_clock_off, or when it saw other reads than the dd stub. The second
# follows the log: one jump right before each read, and in a read each pause is followed by one
# sample with one %b read, or by the end of the read; no other %b read of the file in between.
fake_clock_ran() { # test name
  local k missing="" log="$STUB_STATE/fake_clock_log"
  for k in jump first read pause sample end; do grep -q "^$k " "$log" || missing="$missing $k"; done
  if [ -e "$STUB_STATE/fake_clock_late" ]; then
    bad "$1: the fake clock ran" "a sample came before the read of its file had started (the wait for read_started ran out); the order of events was not the one the test sets up"
  elif [ -n "$missing" ]; then
    bad "$1: the fake clock ran" "the hook never ran: the trap did not see the line of the script that stands for:$missing"
  elif [ -e "$STUB_STATE/fake_clock_off" ]; then
    bad "$1: the fake clock ran" "the clock was not replaced: SECONDS was not the value the trap had set"
  elif [ "$(sed -n 's/^read //p' "$log" | sort)" != "$(sort "$STUB_STATE/read_started")" ]; then
    bad "$1: the fake clock ran" "the trap and the dd stub saw different reads: [$(sed -n 's/^read //p' "$log" | sort | tr '\n' ' ')] and [$(sort "$STUB_STATE/read_started" | tr '\n' ' ')]"
  else ok "$1: the fake clock ran"; fi
  assert_eq "$1: one jump before each read, one %b read after each pause" "" "$(awk '
    function bad(m) { if (!said) print "line " NR ": " m; said = 1 }
    { k = $1; name = substr($0, length($1) + 2) }
    k == "jump" { if (due != "") bad("a jump inside a read"); jumps++ }
    k == "read" { if (due != "" || jumps != 1) bad((jumps + 0) " jumps before the read of " name); jumps = 0; cur = name; due = "pause" }
    k == "pause" { if (due != "pause") bad("a pause where a " (due == "" ? "read" : due) " was expected"); due = "sample" }
    k == "sample" { if (due != "sample") bad("a sample that does not follow a pause"); due = "blocks" }
    k == "blocks" && due != "" && name == cur { if (due != "blocks") bad("a %b read of " name " that is not the one of a sample"); due = "pause" }
    k == "end" { if (due == "") bad("an end without a read"); if (due == "blocks") bad("a sample without its %b read"); due = "" }
    END { if (due != "") bad("a read without an end") }' "$log")"
}
one_stop_line() { # test name: $T/stderr has one stop line in all, stopped or could not be stopped
  assert_eq "$1: one stop line in all" 1 "$(grep -cE '^  (stopped|could not be stopped) after ' "$T/stderr")"
}
fake_clock_samples() { # file name: how many %b samples read_one took of it
  grep -cxF -- "sample $1" "$STUB_STATE/fake_clock_log"
}

# A BASH_ENV file for download that ends a read after read_one's loop has seen it running and
# before its first one-second pause: when the trap sees read_one's first `sleep 1` (before the
# command runs) it lets a quick read go ($STUB_STATE/quick_release) and waits, at most five
# seconds, until that read is gone. For read_one this is a read that ends during the pause: the
# next look at the read is the check after the pause. It leaves $STUB_STATE/handshake_done when
# the read ended in time and $STUB_STATE/handshake_timeout when it did not.
pause_handshake_env() { # prints the path of the file
  cat > "$T/pause_handshake_env" <<'EOF'
set -T
trap 'if [ "$BASH_COMMAND" = "sleep 1" ] && [ "${FUNCNAME[0]:-}" = read_one ] && [ ! -e "$STUB_STATE/handshake_done" ] && [ ! -e "$STUB_STATE/handshake_timeout" ]; then
  : > "$STUB_STATE/quick_release"
  __hs_n=0
  while kill -0 "$READ_PID" 2>/dev/null && [ "$__hs_n" -lt 100 ]; do /bin/sleep 0.05; __hs_n=$((__hs_n + 1)); done
  if kill -0 "$READ_PID" 2>/dev/null; then : > "$STUB_STATE/handshake_timeout"; else : > "$STUB_STATE/handshake_done"; fi
fi' DEBUG
EOF
  printf '%s\n' "$T/pause_handshake_env"
}

# Prints the pids the system's pgrep finds, each followed by a space. LC_ALL=C: in a UTF-8
# locale one process whose arguments are not valid UTF-8 makes pgrep print nothing and exit 3
# (#68). A failure prints a word instead of pids, so it is never read as "no such process".
pids_of() { # pgrep arguments
  local out rc
  out="$(LC_ALL=C /usr/bin/pgrep "$@")"; rc=$?
  if [ "$rc" -gt 1 ]; then printf 'pgrep-failed-%s ' "$rc"; return 0; fi
  [ -z "$out" ] || printf '%s\n' "$out" | tr '\n' ' '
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

# The Terminal route runs the dropbox-run tool (#36): the one given in DROPBOX_FIX_TOOL, or
# the one built here from the package at the repo root.
TOOL_BIN="${DROPBOX_FIX_TOOL:-}"
if [ -z "$TOOL_BIN" ]; then
  ( cd "$REPO_ROOT" && swift build -q --product dropbox-run ) || { echo "FAIL swift build"; exit 1; }
  TOOL_BIN="$(cd "$REPO_ROOT" && swift build --show-bin-path)/dropbox-run"
fi
[ -x "$TOOL_BIN" ] || { echo "FAIL no dropbox-run at $TOOL_BIN"; exit 1; }

# spec-example: dropbox-local-files / two of three files online-only
setup
mkfile a.pdf 1000 compressed,dataless 2
mkfile sub/b.docx 500 dataless 0
mkfile c.txt 20 ""
echo default > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"; rc=$?
assert_eq "local-status: exit status"       0       "$rc"
assert_eq "local-status: files"             3       "$(sig files)"
assert_eq "local-status: online_only"       2       "$(sig online_only)"
assert_eq "local-status: online_only_bytes" 1500    "$(sig online_only_bytes)"
assert_eq "local-status: online_only_allocated_bytes" 1024 "$(sig online_only_allocated_bytes)"
assert_eq "local-status: free_bytes"        5120000 "$(sig free_bytes)"
assert_eq "local-status: materialize_policy" default "$(sig materialize_policy)"
assert_eq "local-status: key order" "files online_only online_only_bytes online_only_allocated_bytes free_bytes materialize_policy" \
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
OUT="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
took=$((SECONDS - started))
fake_clock_ran "hang"
assert_eq "hang: exit status"        2 "$rc"
assert_eq "hang: a.pdf downloaded"   1 "$(sig downloaded)"
assert_eq "hang: listed" "hang.pdf" "$(sig online_only_file)"
assert_eq "hang: hang.pdf read twice" 2 "$(reads hang.pdf)"
assert_eq "hang: two stop lines in all, each read stopped after exactly 2s" "2|2" \
  "$(grep -cE '^  (stopped|could not be stopped) after ' "$T/stderr")|$(grep -cxF '  stopped after 2s with no growth for 2s (0 of 2000 bytes allocated on this Mac)' "$T/stderr")"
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
assert_eq "offline: stopped comes first" "stopped downloaded still_online_only still_online_only_allocated_bytes" \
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
ERR="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>&1 >"$T/stdout")"
fake_clock_ran "progress"
assert_has "progress: first read named"  "pass 1, file 1/2: a.pdf"    "$ERR"
assert_has "progress: first read done"   "  done in "                 "$ERR"
assert_has "progress: second read named" "pass 1, file 2/2: hang.pdf" "$ERR"
# a.pdf becomes local in pass 1, so pass 2 reads hang.pdf again: two reads, one stop line each
assert_eq  "progress: two reads of hang.pdf, two stop lines in all, each stopped after exactly 2s" \
  "2|2|2" \
  "$(reads hang.pdf)|$(printf '%s\n' "$ERR" | grep -cE '^  (stopped|could not be stopped) after ')|$(printf '%s\n' "$ERR" | grep -cxF '  stopped after 2s with no growth for 2s (0 of 2000 bytes allocated on this Mac)')"
assert_eq  "progress: each read is followed by its own result line" \
"pass 1, file 1/2: a.pdf
  done
pass 1, file 2/2: hang.pdf
  stopped
pass 2, file 1/1: hang.pdf
  stopped" \
  "$(printf '%s\n' "$ERR" | sed -nE -e '/^pass /p' -e 's/^  (done|stopped|failed|could not be stopped) .*/  \1/p')"
assert_eq  "progress: nothing on stdout" "" "$(grep '^pass ' "$T/stdout")"
assert_no_reads_left "progress"
teardown

# spec-example: dropbox-local-files / a partly downloaded file reports its allocated bytes
setup
mkfile big.pdf 4000 dataless 3
echo big.pdf >> "$STUB_STATE/stubborn"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "partly downloaded: exit status" 2 "$rc"
assert_eq "partly downloaded: the whole stdout, in order" \
  "downloaded=0 still_online_only=1 still_online_only_allocated_bytes=1536 online_only_file=big.pdf" \
  "$(printf '%s\n' "$OUT" | tr '\n' ' ' | sed 's/ $//')"
assert_no_reads_left "partly downloaded"
teardown

# spec-example: dropbox-local-files / no allocated-bytes line when everything is local
setup
mkfile a.pdf 1000 dataless 2
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "all local: exit status" 0 "$rc"
assert_eq "all local: stdout" "downloaded=1 still_online_only=0" "$(printf '%s\n' "$OUT" | tr '\n' ' ' | sed 's/ $//')"
assert_no_reads_left "all local"
teardown

# spec-example: dropbox-local-files / a stopped read names the limit and the allocated bytes
setup
export DROPBOX_FIX_READ_WAIT=2
mkfile hang.pdf 2000 dataless 3
echo hang.pdf >> "$STUB_STATE/hang"
FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" >/dev/null 2>"$T/stderr"; rc=$?
fake_clock_ran "stop line"
one_stop_line "stop line"
assert_eq "stop line: exit status" 2 "$rc"
assert_eq "stop line: names the limit and the allocated bytes after exactly 2s, in one line" 1 \
  "$(grep -cxF '  stopped after 2s with no growth for 2s (1536 of 2000 bytes allocated on this Mac)' "$T/stderr")"
assert_no_reads_left "stop line"
teardown

# spec-example: dropbox-local-files / a read that ends during the pause is not sampled again
setup
mkfile quick.pdf 1000 dataless
echo quick.pdf >> "$STUB_STATE/quick"
OUT="$(BASH_ENV="$(pause_handshake_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
if [ -e "$STUB_STATE/handshake_done" ] && [ ! -e "$STUB_STATE/handshake_timeout" ]; then ok "quick read: the read ended after the loop saw it running, before the first pause (the hook ran)"
elif [ -e "$STUB_STATE/handshake_timeout" ]; then bad "quick read: the read ended after the loop saw it running, before the first pause" "the read was still running five seconds after it was let go"
else bad "quick read: the read ended after the loop saw it running, before the first pause" "the hook never ran: the trap did not see read_one's sleep 1"; fi
assert_eq "quick read: exit status" 0 "$rc"
assert_eq "quick read: downloaded" 1 "$(sig downloaded)"
assert_eq "quick read: the read started and ended" "quick.pdf|quick.pdf" \
  "$(cat "$STUB_STATE/read_started" | tr -d '\n')|$(cat "$STUB_STATE/read_ended" | tr -d '\n')"
assert_eq "quick read: no %b read after the read ended" 0 "$(grep -cxF quick.pdf "$STUB_STATE/b_after_end")"
assert_no_reads_left "quick read"
teardown

# spec-example: dropbox-local-files / a growing file is read past DROPBOX_FIX_READ_WAIT
setup
export DROPBOX_FIX_READ_WAIT=2
mkfile slow.pdf 3000 dataless
echo slow.pdf >> "$STUB_STATE/slow"
echo slow.pdf >> "$STUB_STATE/grow"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq     "growing: exit status" 0 "$rc"
assert_eq     "growing: read once" 1 "$(reads slow.pdf)"
assert_eq     "growing: downloaded" 1 "$(sig downloaded)"
assert_eq     "growing: still_online_only" 0 "$(sig still_online_only)"
assert_has    "growing: the read finished" "  done in " "$(cat "$T/stderr")"
assert_lacks  "growing: the read was not stopped" "stopped after" "$(cat "$T/stderr")"
assert_no_reads_left "growing"
teardown

# spec-example: dropbox-local-files / a growing file is stopped at DROPBOX_FIX_READ_MAX
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=4
mkfile grow.pdf 3000 dataless
echo grow.pdf >> "$STUB_STATE/hang"
echo grow.pdf >> "$STUB_STATE/grow"
started=$SECONDS
OUT="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
took=$((SECONDS - started))
fake_clock_ran "upper limit"
one_stop_line "upper limit"
assert_eq  "upper limit: exit status" 2 "$rc"
assert_eq  "upper limit: stopped at the upper limit after exactly 4s, in one line" 1 \
  "$(grep -cE '^  stopped after 4s at the upper limit \(' "$T/stderr")"
assert_eq  "upper limit: still_online_only" 1 "$(sig still_online_only)"
if [ "$took" -ge 4 ] && [ "$took" -le 10 ]; then ok "upper limit: stopped after the limit (took ${took}s)"
else bad "upper limit: stopped after the limit" "took ${took}s; the read should end after about 4s"; fi
assert_no_reads_left "upper limit"
teardown

# spec-example: dropbox-local-files / an upper limit below the wait counts as the wait
setup
export DROPBOX_FIX_READ_WAIT=3
export DROPBOX_FIX_READ_MAX=1
mkfile grow.pdf 3000 dataless
echo grow.pdf >> "$STUB_STATE/hang"
echo grow.pdf >> "$STUB_STATE/grow"
started=$SECONDS
OUT="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
took=$((SECONDS - started))
fake_clock_ran "limit below wait"
one_stop_line "limit below wait"
assert_eq  "limit below wait: exit status" 2 "$rc"
assert_eq  "limit below wait: stopped at the upper limit after exactly three seconds" 1 \
  "$(grep -cE '^  stopped after 3s at the upper limit \(' "$T/stderr")"
if [ "$took" -ge 3 ]; then ok "limit below wait: not stopped after one second (took ${took}s)"
else bad "limit below wait: not stopped after one second" "took ${took}s"; fi
assert_no_reads_left "limit below wait"
teardown

# spec-example: dropbox-local-files / an upper limit that is not whole seconds is a usage error
setup
mkfile a.pdf 1000 dataless
OUT="$(DROPBOX_FIX_READ_MAX=10m /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "upper limit 10m: exit status" 64 "$rc"
assert_has "upper limit 10m: says what is wrong" "DROPBOX_FIX_READ_MAX" "$(cat "$T/stderr")"
assert_has "upper limit 10m: usage text" "local-status" "$(cat "$T/stderr")"
assert_eq  "upper limit 10m: no file read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / a read that grows and then stops is stopped after the wait
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=60
mkfile stall.pdf 3000 dataless
echo stall.pdf >> "$STUB_STATE/hang"
echo stall.pdf >> "$STUB_STATE/grow"
printf 'stall.pdf\t2\n' >> "$STUB_STATE/grow_max"
started=$SECONDS
OUT="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
took=$((SECONDS - started))
fake_clock_ran "grows then stalls"
one_stop_line "grows then stalls"
assert_eq     "grows then stalls: exit status" 2 "$rc"
assert_eq     "grows then stalls: the wait counts from the last growth, exactly 4s, in one line" 1 \
  "$(grep -cE '^  stopped after 4s with no growth for 2s \(' "$T/stderr")"
assert_lacks  "grows then stalls: not at the upper limit" "at the upper limit" "$(cat "$T/stderr")"
if [ "$took" -le 20 ]; then ok "grows then stalls: stopped soon after the growth ended (took ${took}s)"
else bad "grows then stalls: stopped soon after the growth ended" "took ${took}s; the read should stop about 2s after the last growth"; fi
assert_no_reads_left "grows then stalls"
teardown

# spec-example: dropbox-local-files / a slow stat does not stretch the upper limit
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=3
mkfile slowstat.pdf 3000 dataless
echo slowstat.pdf >> "$STUB_STATE/hang"
echo slowstat.pdf >> "$STUB_STATE/grow"
OUT="$(FAKE_SAMPLE_COST=3 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "slow stat"
one_stop_line "slow stat"
assert_eq  "slow stat: exit status" 2 "$rc"
assert_eq  "slow stat: one %b sample" 1 "$(fake_clock_samples slowstat.pdf)"
assert_eq  "slow stat: stopped at the upper limit after exactly 4s, in one line" 1 \
  "$(grep -cE '^  stopped after 4s at the upper limit \(' "$T/stderr")"
assert_no_reads_left "slow stat"
teardown

# spec-example: dropbox-local-files / a slow stat does not stretch the wait
# The wait is 3, so the clock, at four seconds after one poll, is one second past it: a check that
# waits one second longer takes a second sample. The slow %b read before the read starts costs
# three seconds too; they are not part of the four.
setup
export DROPBOX_FIX_READ_WAIT=3
export DROPBOX_FIX_READ_MAX=60
mkfile still.pdf 3000 dataless
echo still.pdf >> "$STUB_STATE/hang"
OUT="$(FAKE_SAMPLE_COST=3 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "slow stat, no growth"
one_stop_line "slow stat, no growth"
assert_eq  "slow stat, no growth: exit status" 2 "$rc"
assert_eq  "slow stat, no growth: one %b sample" 1 "$(fake_clock_samples still.pdf)"
assert_eq  "slow stat, no growth: stopped after exactly 4s, in one line" 1 \
  "$(grep -cE '^  stopped after 4s with no growth for 3s \(' "$T/stderr")"
assert_no_reads_left "slow stat, no growth"
teardown

# The next four Examples put the fake clock on the edge of a rule: exactly at a limit it has not
# passed it, and the seconds of the stop line come from it only when it is at least two ahead of
# the polls.

# spec-example: dropbox-local-files / a clock exactly at the upper limit has not passed it
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=4
mkfile edge.pdf 3000 dataless
echo edge.pdf >> "$STUB_STATE/hang"
echo edge.pdf >> "$STUB_STATE/grow"
OUT="$(FAKE_SAMPLE_COST=3 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "clock at the limit"
one_stop_line "clock at the limit"
assert_eq  "clock at the limit: exit status" 2 "$rc"
assert_eq  "clock at the limit: not stopped at 4s, so two %b samples" 2 "$(fake_clock_samples edge.pdf)"
assert_eq  "clock at the limit: stopped after exactly 8s, in one line" 1 \
  "$(grep -cE '^  stopped after 8s at the upper limit \(' "$T/stderr")"
assert_no_reads_left "clock at the limit"
teardown

# spec-example: dropbox-local-files / a clock exactly at the wait has not passed it
setup
export DROPBOX_FIX_READ_WAIT=4
export DROPBOX_FIX_READ_MAX=60
mkfile edge.pdf 3000 dataless
echo edge.pdf >> "$STUB_STATE/hang"
OUT="$(FAKE_SAMPLE_COST=3 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "clock at the wait"
one_stop_line "clock at the wait"
assert_eq  "clock at the wait: exit status" 2 "$rc"
assert_eq  "clock at the wait: not stopped at 4s, so two %b samples" 2 "$(fake_clock_samples edge.pdf)"
assert_eq  "clock at the wait: stopped after exactly 8s, in one line" 1 \
  "$(grep -cxF '  stopped after 8s with no growth for 4s (0 of 3000 bytes allocated on this Mac)' "$T/stderr")"
assert_no_reads_left "clock at the wait"
teardown

# spec-example: dropbox-local-files / a clock one second ahead of the polls reports the polls
setup
export DROPBOX_FIX_READ_WAIT=1
export DROPBOX_FIX_READ_MAX=60
mkfile edge.pdf 3000 dataless
echo edge.pdf >> "$STUB_STATE/hang"
OUT="$(FAKE_SAMPLE_COST=1 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "clock one ahead"
one_stop_line "clock one ahead"
assert_eq  "clock one ahead: exit status" 2 "$rc"
assert_eq  "clock one ahead: one %b sample" 1 "$(fake_clock_samples edge.pdf)"
assert_eq  "clock one ahead: the line names the 1 poll, not the 2 seconds of the clock" 1 \
  "$(grep -cxF '  stopped after 1s with no growth for 1s (0 of 3000 bytes allocated on this Mac)' "$T/stderr")"
assert_no_reads_left "clock one ahead"
teardown

# spec-example: dropbox-local-files / a clock two seconds ahead of the polls reports the clock
setup
export DROPBOX_FIX_READ_WAIT=1
export DROPBOX_FIX_READ_MAX=60
mkfile edge.pdf 3000 dataless
echo edge.pdf >> "$STUB_STATE/hang"
OUT="$(FAKE_SAMPLE_COST=2 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "clock two ahead"
one_stop_line "clock two ahead"
assert_eq  "clock two ahead: exit status" 2 "$rc"
assert_eq  "clock two ahead: one %b sample" 1 "$(fake_clock_samples edge.pdf)"
assert_eq  "clock two ahead: the line names the 3 seconds of the clock, not the 1 poll" 1 \
  "$(grep -cxF '  stopped after 3s with no growth for 1s (0 of 3000 bytes allocated on this Mac)' "$T/stderr")"
assert_no_reads_left "clock two ahead"
teardown

# spec-example: dropbox-local-files / the blocks are read once after each pause
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=4
mkfile grow.pdf 3000 dataless
echo grow.pdf >> "$STUB_STATE/hang"
echo grow.pdf >> "$STUB_STATE/grow"
OUT="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "one block read a second"
one_stop_line "one block read a second"
assert_eq  "one block read a second: exit status" 2 "$rc"
assert_eq  "one block read a second: stopped after exactly 4s, in one line" 1 \
  "$(grep -cE '^  stopped after 4s at the upper limit \(' "$T/stderr")"
assert_eq  "one block read a second: a sample and one %b read after each of four pauses, nothing else" \
  "read pause sample blocks pause sample blocks pause sample blocks pause sample blocks end" \
  "$(sed -n '/^read /,/^end /s/ .*//p' "$STUB_STATE/fake_clock_log" | tr '\n' ' ' | sed 's/ $//')"
assert_no_reads_left "one block read a second"
teardown

# The three Examples on which limit came first run on the fake clock: each one-second pause
# takes one second and each %b sample three, and the sample waits until the read has started,
# so the growth is seen at 4 seconds, the wait ends at 6 and the check after the next sample
# runs at 8, the same on any machine.
both_limits() { # READ_MAX
  export DROPBOX_FIX_READ_WAIT=2
  export DROPBOX_FIX_READ_MAX="$1"
  mkfile late.pdf 3000 dataless
  echo late.pdf >> "$STUB_STATE/hang"
  echo late.pdf >> "$STUB_STATE/grow"
  printf 'late.pdf\t1\n' >> "$STUB_STATE/grow_max"
  OUT="$(BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
}

# spec-example: dropbox-local-files / when both limits have passed, the stop line names the one that came first
setup
both_limits 5
fake_clock_ran "both passed, limit first"
one_stop_line "both passed, limit first"
assert_eq     "both passed, limit first: exit status" 2 "$rc"
assert_eq     "both passed, limit first: stopped at the upper limit after 8s" 1 \
  "$(grep -cxF '  stopped after 8s at the upper limit (512 of 3000 bytes allocated on this Mac)' "$T/stderr")"
assert_lacks  "both passed, limit first: not reported as no growth" "with no growth" "$(cat "$T/stderr")"
assert_no_reads_left "both passed, limit first"
teardown

# spec-example: dropbox-local-files / when the wait came first, the stop line names no growth
setup
both_limits 7
fake_clock_ran "both passed, wait first"
one_stop_line "both passed, wait first"
assert_eq     "both passed, wait first: exit status" 2 "$rc"
assert_eq     "both passed, wait first: stopped with no growth after 8s" 1 \
  "$(grep -cxF '  stopped after 8s with no growth for 2s (512 of 3000 bytes allocated on this Mac)' "$T/stderr")"
assert_lacks  "both passed, wait first: not reported as the upper limit" "at the upper limit" "$(cat "$T/stderr")"
assert_no_reads_left "both passed, wait first"
teardown

# spec-example: dropbox-local-files / when both came in the same second, the stop counts as no growth
setup
both_limits 6
fake_clock_ran "both passed, same second"
one_stop_line "both passed, same second"
assert_eq     "both passed, same second: exit status" 2 "$rc"
assert_eq     "both passed, same second: counted as no growth" 1 \
  "$(grep -cxF '  stopped after 8s with no growth for 2s (512 of 3000 bytes allocated on this Mac)' "$T/stderr")"
assert_lacks  "both passed, same second: not reported as the upper limit" "at the upper limit" "$(cat "$T/stderr")"
assert_no_reads_left "both passed, same second"
teardown

# spec-example: dropbox-local-files / leading zeros in the upper limit are decimal
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=08
mkfile grow.pdf 3000 dataless
echo grow.pdf >> "$STUB_STATE/hang"
echo grow.pdf >> "$STUB_STATE/grow"
OUT="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "upper limit 08"
one_stop_line "upper limit 08"
assert_eq     "upper limit 08: exit status" 2 "$rc"
assert_eq     "upper limit 08: stopped at the upper limit after exactly 8 seconds" 1 \
  "$(grep -cE '^  stopped after 8s at the upper limit \(' "$T/stderr")"
assert_lacks  "upper limit 08: no usage text" "local-status" "$(cat "$T/stderr")"
assert_lacks  "upper limit 08: not read as octal" "value too great" "$(cat "$T/stderr")"
assert_no_reads_left "upper limit 08"
teardown

# spec-example: dropbox-local-files / an upper limit of 0 counts as the wait
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=0
mkfile grow.pdf 3000 dataless
echo grow.pdf >> "$STUB_STATE/hang"
echo grow.pdf >> "$STUB_STATE/grow"
OUT="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "upper limit 0"
one_stop_line "upper limit 0"
assert_eq     "upper limit 0: exit status" 2 "$rc"
assert_eq     "upper limit 0: counted as the wait, exactly 2 seconds" 1 \
  "$(grep -cE '^  stopped after 2s at the upper limit \(' "$T/stderr")"
assert_lacks  "upper limit 0: no usage text" "local-status" "$(cat "$T/stderr")"
assert_no_reads_left "upper limit 0"
teardown

# spec-example: dropbox-local-files / an empty upper limit is a usage error
setup
mkfile a.pdf 1000 dataless
OUT="$(DROPBOX_FIX_READ_MAX= /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "empty upper limit: exit status" 64 "$rc"
assert_has "empty upper limit: says what is wrong" "DROPBOX_FIX_READ_MAX" "$(cat "$T/stderr")"
assert_has "empty upper limit: usage text" "local-status" "$(cat "$T/stderr")"
assert_eq  "empty upper limit: no file read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / a block count that is not a whole number counts as no growth
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=60
mkfile good.pdf 2000 dataless 3
echo good.pdf >> "$STUB_STATE/stubborn"
mkfile odd.pdf 2000 dataless
echo odd.pdf >> "$STUB_STATE/hang"
echo odd.pdf >> "$STUB_STATE/bad_blocks"
OUT="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "bad %b"
one_stop_line "bad %b"
assert_eq  "bad %b: exit status" 2 "$rc"
assert_eq  "bad %b: good.pdf is read first (the scan sorts by name)" 1 "$(grep -c 'file 1/2: good.pdf$' "$T/stderr")"
assert_lacks "bad %b: no arithmetic error (value too great)" "value too great" "$(cat "$T/stderr")"
assert_lacks "bad %b: no arithmetic error (syntax error)" "syntax error" "$(cat "$T/stderr")"
assert_eq  "bad %b: no growth, 0 bytes allocated, after exactly 2s, in one line" 1 \
  "$(grep -cxF '  stopped after 2s with no growth for 2s (0 of 2000 bytes allocated on this Mac)' "$T/stderr")"
assert_eq  "bad %b: odd.pdf adds 0 and good.pdf is kept in the sum" 1536 "$(sig still_online_only_allocated_bytes)"
assert_no_reads_left "bad %b"
teardown

# spec-example: dropbox-local-files / a block count that is not a whole number adds 0 to the allocated bytes
setup
# good.pdf comes before odd.pdf because the scan sorts the paths by name (LC_ALL=C sort).
mkfile good.pdf 2000 dataless 3
mkfile odd.pdf 2000 dataless
echo odd.pdf >> "$STUB_STATE/bad_blocks"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "bad %b, local-status: exit status" 0 "$rc"
assert_eq  "bad %b, local-status: online_only" 2 "$(sig online_only)"
assert_eq  "bad %b, local-status: odd.pdf adds 0 and good.pdf is kept in the sum" 1536 "$(sig online_only_allocated_bytes)"
assert_lacks "bad %b, local-status: no arithmetic error (value too great)" "value too great" "$(cat "$T/stderr")"
assert_lacks "bad %b, local-status: no arithmetic error (syntax error)" "syntax error" "$(cat "$T/stderr")"
assert_eq  "bad %b, local-status: no file read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / a read that cannot be stopped names its limit
# The file grows twice, so the read runs four seconds on the fake clock: not the two of the
# wait, and not the six it would show with the two seconds of stopping it.
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=60
export DROPBOX_FIX_KILL_WAIT=1
mkfile stuck.pdf 2000 dataless
echo stuck.pdf >> "$STUB_STATE/hang"
echo stuck.pdf >> "$STUB_STATE/grow"
printf 'stuck.pdf\t2\n' >> "$STUB_STATE/grow_max"
: > "$STUB_STATE/stuck"
OUT="$(FAKE_SAMPLE_COST=0 BASH_ENV="$(fake_clock_env stuck)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "not stopped"
one_stop_line "not stopped"
assert_eq  "not stopped: exit status" 2 "$rc"
assert_eq  "not stopped: the line names the 4 seconds the read ran and no growth" 1 \
  "$(grep -cxF '  could not be stopped after 4s with no growth for 2s' "$T/stderr")"
assert_eq  "not stopped: stop reason" read_not_stopped "$(sig stopped)"
rm -f "$STUB_STATE/stuck"
assert_no_reads_left "not stopped"
teardown

# spec-example: dropbox-local-files / a read that cannot be stopped at the upper limit names it
# One slow sample takes the read to four seconds on the fake clock: past the upper limit of
# three, and not the six it would show with the two seconds of stopping it.
setup
export DROPBOX_FIX_READ_WAIT=2
export DROPBOX_FIX_READ_MAX=3
export DROPBOX_FIX_KILL_WAIT=1
mkfile stuck.pdf 2000 dataless
echo stuck.pdf >> "$STUB_STATE/hang"
echo stuck.pdf >> "$STUB_STATE/grow"
: > "$STUB_STATE/stuck"
OUT="$(BASH_ENV="$(fake_clock_env stuck)" /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
fake_clock_ran "not stopped at the limit"
one_stop_line "not stopped at the limit"
assert_eq  "not stopped at the limit: exit status" 2 "$rc"
assert_eq  "not stopped at the limit: the line names the 4 seconds the read ran and the limit" 1 \
  "$(grep -cxF '  could not be stopped after 4s at the upper limit' "$T/stderr")"
assert_eq  "not stopped at the limit: stop reason" read_not_stopped "$(sig stopped)"
rm -f "$STUB_STATE/stuck"
assert_no_reads_left "not stopped at the limit"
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

# --- download-via-terminal, the runner, terminal-result and terminal-cancel (#33) ---

run_id_of() { printf '%s\n' "$OUT" | sed -n 's/^run_id=//p' | head -1; }
terminal_calls() { if [ -f "$STUB_STATE/osa_calls" ]; then wc -l < "$STUB_STATE/osa_calls" | tr -d ' '; else echo 0; fi; }
runs_dir() { printf '%s' "$HOME/.local/state/mac-dropbox/runs"; }
mode_of() { /usr/bin/stat -f '%Lp' "$1" 2>/dev/null; }
# The entries of the runs folder other than the lock file, which stays once it exists.
runs_left() { ls -A "$(runs_dir)" 2>/dev/null | grep -vx lock; }
# Holds flock on runs/lock in the background until stopped, recording "$1" in it, as a
# runner does. Sets LOCKER to its pid.
hold_lock() { # content
  mkdir -p "$(runs_dir)"
  chmod 700 "$HOME/.local" "$HOME/.local/state" "$HOME/.local/state/mac-dropbox" "$(runs_dir)"
  rm -f "$T/locked"
  perl -MFcntl=:flock -MIO::Handle -e 'open(my $f, ">>", $ARGV[0]) or die; flock($f, LOCK_EX) or die;
    truncate($f, 0); $f->autoflush(1); print $f "$ARGV[1]\n"; close(STDOUT); open(my $r, ">", $ARGV[2]); close($r); sleep 60' \
    "$(runs_dir)/lock" "$1" "$T/locked" &
  LOCKER=$!
  local n=0
  while [ ! -e "$T/locked" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
}
stop_lock() { kill "$LOCKER" 2>/dev/null; wait "$LOCKER" 2>/dev/null; }

# A run folder made by hand, as download-via-terminal leaves it: marker only, mode 700.
# A run a runner has claimed, as a real runner leaves it: the claim and its process id are
# written together. The pid is this test shell's own, which is alive for the whole test; a
# run with a runner's claim and no pid is what is left of an incomplete removal.
runner_claim() {
  ln -s runner "$RUN/claim"
  echo "$$" > "$RUN/pid"
}
mkrun() {
  local r
  r="$(runs_dir)"
  mkdir -p "$r"
  chmod 700 "$HOME/.local" "$HOME/.local/state" "$HOME/.local/state/mac-dropbox" "$r"
  RUN="$r/test0001"
  mkdir "$RUN"
  chmod 700 "$RUN"
  : > "$RUN/mac-dropbox-run"
}

# spec-example: dropbox-local-files / nothing online-only, no Terminal
setup
mkfile a.pdf 1000 ""
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "via terminal, nothing online-only: exit status" 0 "$rc"
assert_eq "via terminal, nothing online-only: output" "online_only=0" "$OUT"
assert_eq "via terminal, nothing online-only: no Terminal call" 0 "$(terminal_calls)"
assert_eq "via terminal, nothing online-only: no run left" "" "$(runs_left)"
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
assert_eq  "via terminal, no space: no run left" "" "$(runs_left)"
teardown

# spec-example: dropbox-local-files / AppleScript source holds no path
setup
ODD="it's \$(x) a"
mkdir -p "$DBX/$ODD"
head -c 100 /dev/zero > "$DBX/$ODD/b'c d.pdf"
printf '%s\t%s\n' "b'c d.pdf" dataless >> "$STUB_STATE/flags"
OUT="$(env -u DROPBOX_FIX_PAUSE /bin/bash "$SCRIPT" download-via-terminal "$DBX/$ODD" 2>/dev/null)"; rc=$?
ID="$(run_id_of)"
RUN="$(cd "$(runs_dir)" 2>/dev/null && pwd -P)/$ID"
assert_eq  "via terminal: exit status" 0 "$rc"
case "$ID" in ????????) ok "via terminal: run_id printed" ;; *) bad "via terminal: run_id printed" "[$OUT]" ;; esac
assert_eq  "via terminal: osascript arguments" "$(printf -- '-\n%s\n%s' "$RUN/dropbox-run" "$RUN")" "$(cat "$STUB_STATE/osa_args" 2>/dev/null)"
assert_eq  "via terminal: exactly one Terminal call" 1 "$(terminal_calls)"
STDIN="$(cat "$STUB_STATE/osa_stdin" 2>/dev/null)"
assert_has "via terminal: AppleScript quotes its argument" "quoted form of" "$STDIN"
assert_has "via terminal: AppleScript runs do script" "do script" "$STDIN"
assert_has "via terminal: AppleScript runs the tool's run" '" run "' "$STDIN"
case "$STDIN" in *"$ODD"*|*"$RUN"*|*"b'c d"*) bad "via terminal: no path in the AppleScript" "[$STDIN]" ;; *) ok "via terminal: no path in the AppleScript" ;; esac
got=""; [ -f "$RUN/path" ] && IFS= read -r -d '' got < "$RUN/path"
assert_eq  "via terminal: path file" "$(cd "$DBX/$ODD" && pwd -P)" "$got"
[ -f "$RUN/mac-dropbox-run" ] && ok "via terminal: marker file" || bad "via terminal: marker file" "missing"
cmp -s "$TOOL_BIN" "$RUN/dropbox-run" && ok "via terminal: tool copied into the run" || bad "via terminal: tool copied into the run" "copy differs or missing"
[ -e "$RUN/scan" ] && bad "via terminal: no scan folder left" "scan exists" || ok "via terminal: no scan folder left"
assert_eq  "via terminal: run folder mode" 700 "$(mode_of "$RUN")"
assert_eq  "via terminal: path file read-only" 400 "$(mode_of "$RUN/path")"
assert_eq  "via terminal: tool copy mode" 500 "$(mode_of "$RUN/dropbox-run")"
cmp -s "$SCRIPT" "$RUN/dropbox-fix.sh" && ok "via terminal: script copied into the run" || bad "via terminal: script copied into the run" "copy differs or missing"
cmp -s "$REPO_ROOT/plugin/scripts/iopolicy.js" "$RUN/iopolicy.js" && ok "via terminal: iopolicy.js copied into the run" || bad "via terminal: iopolicy.js copied into the run" "copy differs or missing"
assert_eq  "via terminal: script copy read-only" 400 "$(mode_of "$RUN/dropbox-fix.sh")"
assert_eq  "via terminal: pause default" 180 "$(cat "$RUN/pause" 2>/dev/null)"
assert_eq  "via terminal: no file read" 0 "$(reads)"
teardown

# The pause given in DROPBOX_FIX_PAUSE reaches the run.
setup
mkfile a.pdf 1000 dataless
OUT="$(DROPBOX_FIX_PAUSE=5 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
assert_eq "via terminal: pause from the environment" 5 "$(cat "$RUN/pause" 2>/dev/null)"
teardown

# spec-example: dropbox-local-files / osascript refused
setup
mkfile a.pdf 1000 dataless
echo fail > "$STUB_STATE/osa_mode"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq "via terminal refused: exit status" 6 "$rc"
[ -s "$T/stderr" ] && ok "via terminal refused: reason on stderr" || bad "via terminal refused: reason on stderr" "stderr was empty"
assert_eq "via terminal refused: no run_id" "" "$(run_id_of)"
assert_eq "via terminal refused: no run folder left" "" "$(runs_left)"
teardown

# spec-example: dropbox-local-files / osascript error after the run started
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
echo fail_after_start > "$STUB_STATE/osa_mode"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
ID="$(run_id_of)"
assert_eq "via terminal started then error: exit status" 0 "$rc"
case "$ID" in ????????) ok "via terminal started then error: run_id printed" ;; *) bad "via terminal started then error: run_id printed" "[$OUT]" ;; esac
assert_eq "via terminal started then error: the run finished" 0 "$(cat "$(runs_dir)/$ID/exit_code" 2>/dev/null)"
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
[ -n "$(run_id_of)" ] && ok "via terminal hangs: run_id printed" || bad "via terminal hangs: run_id printed" "[$OUT]"
PID="$(cat "$STUB_STATE/osa_pid" 2>/dev/null)"
if [ -z "$PID" ]; then bad "via terminal hangs: the stub started" "no pid recorded"
elif kill -0 "$PID" 2>/dev/null; then bad "via terminal hangs: osascript stopped" "pid $PID alive"; kill -9 "$PID"
else ok "via terminal hangs: osascript stopped"; fi
teardown

# spec-example: dropbox-local-files / interrupted while osascript runs
setup
mkfile a.pdf 1000 dataless
echo hang > "$STUB_STATE/osa_mode"
t0=$SECONDS
/bin/bash "$SCRIPT" download-via-terminal "$DBX" >"$T/stdout" 2>"$T/stderr" &
LP=$!
n=0; while [ ! -s "$STUB_STATE/osa_pid" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
sleep 1
kill -TERM "$LP"
wait "$LP"; rc=$?
took=$((SECONDS - t0))
assert_eq  "interrupted launch: exit status" 143 "$rc"
[ "$took" -le 8 ] && ok "interrupted launch: ends within 8 seconds ($took)" || bad "interrupted launch: ends within 8 seconds" "took $took"
assert_has "interrupted launch: cancelled" "cancelled" "$(cat "$T/stderr")"
assert_eq  "interrupted launch: no run left" "" "$(runs_left)"
PID="$(cat "$STUB_STATE/osa_pid" 2>/dev/null)"
[ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && { bad "interrupted launch: osascript stopped" "alive"; kill -9 "$PID"; } || ok "interrupted launch: osascript stopped"
teardown

# spec-example: dropbox-local-files / invalid wait value
setup
mkfile a.pdf 1000 dataless
OUT="$(DROPBOX_FIX_OSA_WAIT=x /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "invalid wait: usage" 64 "$rc"
OUT="$(DROPBOX_FIX_OSA_WAIT= /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "empty wait: usage" 64 "$rc"
OUT="$(DROPBOX_FIX_PAUSE=x /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "invalid pause via terminal: usage" 64 "$rc"
assert_eq "invalid values: no Terminal call" 0 "$(terminal_calls)"
teardown

# spec-example: dropbox-local-files / a trailing newline is kept
setup
NLNAME="b.pdf"$'\n'
head -c 100 /dev/zero > "$DBX/$NLNAME"
printf '%s\t%s\n' "b.pdf|" dataless >> "$STUB_STATE/flags"
mkfile b.pdf 100 dataless
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX/$NLNAME" 2>/dev/null)"; rc=$?
RUN="$(runs_dir)/$(run_id_of)"
assert_eq "trailing newline: exit status" 0 "$rc"
got=""; rd=1; [ -f "$RUN/path" ] && { IFS= read -r -d '' got < "$RUN/path"; rd=$?; }
want="$(cd "$DBX" && pwd -P)/$NLNAME"
assert_eq "trailing newline: the path ends with a NUL" 0 "$rd"
[ "$got" = "$want" ] && ok "trailing newline: path file keeps it" || bad "trailing newline: path file keeps it" "got [$got]"
teardown

# spec-example: dropbox-local-files / runner records the download
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
( cd / && env -u DROPBOX_FIX_READ_WAIT "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_eq  "runner: claim" runner "$(readlink "$RUN/claim" 2>/dev/null)"
assert_eq  "runner: exit_code" 0 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "runner: output" "downloaded=1" "$(cat "$RUN/output" 2>/dev/null)"
assert_eq  "runner: a.pdf read once" 1 "$(reads a.pdf)"
teardown

# spec-example: dropbox-local-files / runner does nothing after a cancel
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
ln -s cancel "$RUN/claim"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq "runner after cancel: exit status" 0 "$rc"
assert_eq "runner after cancel: no read" 0 "$(reads)"
[ -e "$RUN/exit_code" ] && bad "runner after cancel: no exit_code" "exit_code written" || ok "runner after cancel: no exit_code"
teardown

# spec-example: dropbox-local-files / runner writes nothing in a folder outside the contract
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
chmod 755 "$RUN"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq "runner open folder: exit status" 8 "$rc"
[ -e "$RUN/exit_code" ] || [ -e "$RUN/claim" ] || [ -L "$RUN/claim" ] || [ -e "$RUN/pid" ] \
  && bad "runner open folder: nothing written" "found exit_code, claim or pid" || ok "runner open folder: nothing written"
assert_eq "runner open folder: no read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / the run keeps its copy when the plugin changes
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
mkdir -p "$T/plugin-copy"
cp "$SCRIPT" "$REPO_ROOT/plugin/scripts/iopolicy.js" "$T/plugin-copy/"
OUT="$(/bin/bash "$T/plugin-copy/dropbox-fix.sh" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
printf 'exit 99 &&\n' > "$T/plugin-copy/dropbox-fix.sh"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_eq  "own copy: exit_code" 0 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "own copy: output" "downloaded=1" "$(cat "$RUN/output" 2>/dev/null)"
teardown

# spec-example: dropbox-local-files / a copy that does not parse is refused
setup
mkfile a.pdf 1000 dataless
mkdir -p "$T/plugin-copy"
cp "$REPO_ROOT/plugin/scripts/iopolicy.js" "$T/plugin-copy/"
{ cat "$SCRIPT"; printf '\nif then\n'; } > "$T/plugin-copy/dropbox-fix.sh"
OUT="$(/bin/bash "$T/plugin-copy/dropbox-fix.sh" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "broken copy: exit status" 1 "$rc"
assert_has "broken copy: reason" "does not parse" "$(cat "$T/stderr")"
assert_eq  "broken copy: no Terminal call" 0 "$(terminal_calls)"
assert_eq  "broken copy: no run folder left" "" "$(runs_left)"
teardown

# spec-example: dropbox-local-files / not started
setup
mkrun
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "result not started: exit status" 0 "$rc"
assert_eq "result not started: started" no "$(sig started)"
assert_eq "result not started: finished" no "$(sig finished)"
[ -d "$RUN" ] && ok "result not started: folder kept" || bad "result not started: folder kept" "removed"
teardown

# spec-example: dropbox-local-files / started, not finished
setup
mkrun
runner_claim
t0=$SECONDS
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 1 2>/dev/null)"; rc=$?
assert_eq "result running: exit status" 0 "$rc"
assert_eq "result running: started" yes "$(sig started)"
assert_eq "result running: finished" no "$(sig finished)"
[ $((SECONDS - t0)) -le 4 ] && ok "result running: bounded wait" || bad "result running: bounded wait" "took $((SECONDS - t0))"
teardown

# spec-example: dropbox-local-files / finished, then removed
setup
mkrun
ln -s runner "$RUN/claim"
echo 2 > "$RUN/exit_code"
printf 'downloaded=0\nstill_online_only=1\n' > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq  "result finished: exit status" 0 "$rc"
assert_eq  "result finished: finished" yes "$(sig finished)"
assert_eq  "result finished: exit_code" 2 "$(sig exit_code)"
assert_has "result finished: separator" "--- download output ---" "$OUT"
assert_has "result finished: output" "still_online_only=1" "$OUT"
[ -e "$RUN" ] && bad "result finished: folder removed" "still there" || ok "result finished: folder removed"
assert_eq "result finished: nothing in TMPDIR" "" "$(ls -A "$TMPDIR")"
teardown

# spec-example: dropbox-local-files / unreadable result kept
setup
mkrun
ln -s runner "$RUN/claim"
echo 0 > "$RUN/exit_code"
/bin/bash "$SCRIPT" terminal-result test0001 >/dev/null 2>"$T/stderr"; rc=$?
assert_eq "result unreadable: exit status" 1 "$rc"
[ -s "$T/stderr" ] && ok "result unreadable: reason on stderr" || bad "result unreadable: reason on stderr" "stderr was empty"
[ -d "$RUN" ] && ok "result unreadable: folder kept" || bad "result unreadable: folder kept" "removed"
teardown

# spec-example: dropbox-local-files / a linked exit status is refused
setup
mkrun
echo 0 > "$T/elsewhere"
ln -s "$T/elsewhere" "$RUN/exit_code"
: > "$RUN/output"
/bin/bash "$SCRIPT" terminal-result test0001 >/dev/null 2>&1; rc=$?
assert_eq "result linked exit status: exit status" 1 "$rc"
[ -d "$RUN" ] && ok "result linked exit status: folder kept" || bad "result linked exit status: folder kept" "removed"
teardown

# spec-example: dropbox-local-files / finished implies started
setup
mkrun
echo 0 > "$RUN/exit_code"
: > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"
assert_eq "result order: started" yes "$(sig started)"
assert_eq "result order: finished" yes "$(sig finished)"
teardown

# Only the run's own files are removed: an extra file keeps the folder.
setup
mkrun
echo 0 > "$RUN/exit_code"
: > "$RUN/output"
: > "$RUN/someone-elses"
/bin/bash "$SCRIPT" terminal-result test0001 >/dev/null 2>&1
[ -f "$RUN/someone-elses" ] && ok "result cleanup: other files are left" || bad "result cleanup: other files are left" "removed"
teardown

# A run that finishes while terminal-result waits is reported in that call.
setup
mkrun
runner_claim
( sleep 1; : > "$RUN/output"; echo 0 > "$RUN/exit_code.tmp"; mv "$RUN/exit_code.tmp" "$RUN/exit_code" ) &
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 5 2>/dev/null)"
assert_eq "result waits: finished" yes "$(sig finished)"
assert_eq "result waits: exit_code" 0 "$(sig exit_code)"
wait
teardown

# spec-example: dropbox-local-files / run ids that are not runs are refused
setup
mkrun
/bin/bash "$SCRIPT" terminal-result abc >/dev/null 2>&1; rc=$?
assert_eq "result short id: usage" 64 "$rc"
/bin/bash "$SCRIPT" terminal-result '../x/yy' >/dev/null 2>&1; rc=$?
assert_eq "result id with a slash: usage" 64 "$rc"
/bin/bash "$SCRIPT" terminal-result zzzz9999 >/dev/null 2>&1; rc=$?
assert_eq "result unknown id: exit status" 1 "$rc"
mkdir -p "$T/real"
: > "$T/real/mac-dropbox-run"; echo 0 > "$T/real/exit_code"; : > "$T/real/output"
chmod 700 "$T/real"
ln -s "$T/real" "$(runs_dir)/linked01"
/bin/bash "$SCRIPT" terminal-result linked01 >/dev/null 2>&1; rc=$?
assert_eq "result linked run folder: exit status" 1 "$rc"
[ -f "$T/real/exit_code" ] && ok "result linked run folder: target kept" || bad "result linked run folder: target kept" "removed"
rm -f "$RUN/mac-dropbox-run"
/bin/bash "$SCRIPT" terminal-result test0001 >/dev/null 2>&1; rc=$?
assert_eq "result no marker: exit status" 1 "$rc"
[ -d "$RUN" ] && ok "result no marker: folder kept" || bad "result no marker: folder kept" "removed"
/bin/bash "$SCRIPT" terminal-result test0001 "" >/dev/null 2>&1; rc=$?
assert_eq "result empty seconds: usage" 64 "$rc"
/bin/bash "$SCRIPT" terminal-result test0001 9999999 >/dev/null 2>&1; rc=$?
assert_eq "result huge seconds: usage" 64 "$rc"
/bin/bash "$SCRIPT" terminal-result >/dev/null 2>&1; rc=$?
assert_eq "result without RUN_ID: usage" 64 "$rc"
/bin/bash "$SCRIPT" download-via-terminal >/dev/null 2>&1; rc=$?
assert_eq "via terminal without PATH: usage" 64 "$rc"
teardown

# spec-example: dropbox-local-files / cancel before the runner starts
setup
mkrun
OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>/dev/null)"; rc=$?
assert_eq "cancel not started: exit status" 0 "$rc"
assert_eq "cancel not started: cancelled" yes "$(sig cancelled)"
[ -e "$RUN" ] && bad "cancel not started: folder removed" "still there" || ok "cancel not started: folder removed"
teardown

# spec-example: dropbox-local-files / cancel after the runner started
setup
mkrun
runner_claim
OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>/dev/null)"; rc=$?
assert_eq "cancel started: exit status" 0 "$rc"
assert_eq "cancel started: cancelled" no "$(sig cancelled)"
assert_eq "cancel started: started" yes "$(sig started)"
[ -d "$RUN" ] && ok "cancel started: folder kept" || bad "cancel started: folder kept" "removed"
teardown

# --- pacing and fileproviderd (#33, #34) ---

# spec-example: dropbox-local-files / a pause between files
setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
t0=$SECONDS
OUT="$(DROPBOX_FIX_PAUSE=1 /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq "pause: exit status" 0 "$rc"
assert_eq "pause: one pause between two files" 1 "$(grep -c 'pausing 1s' "$T/stderr")"
[ $((SECONDS - t0)) -ge 1 ] && ok "pause: took at least a second" || bad "pause: took at least a second" "took $((SECONDS - t0))"
OUT="$(DROPBOX_FIX_PAUSE=x /bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "pause: invalid value is a usage error" 64 "$rc"
teardown

# spec-example: dropbox-local-files / fileproviderd restarts during the download
setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
printf '100\n200\n' > "$STUB_STATE/fpd"
OUT="$(env -u LC_ALL /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "fpd restart: exit status" 2 "$rc"
assert_has "fpd restart: stopped" "stopped=fileproviderd_restarted" "$OUT"
assert_eq  "fpd restart: one read" 1 "$(reads)"
assert_has "fpd restart: reason on stderr" "fileproviderd changed" "$(cat "$T/stderr")"
assert_eq  "fpd restart: pgrep runs in the C locale" "" "$(cat "$STUB_STATE/pgrep_locale" 2>/dev/null)"
teardown

# spec-example: dropbox-local-files / a pid lookup that fails does not stop the download
setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
printf '100\nerror\n100\n' > "$STUB_STATE/fpd"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "fpd lookup fails: exit status" 0 "$rc"
assert_eq  "fpd lookup fails: both files downloaded, no stop reason" "2|" "$(sig downloaded)|$(sig stopped)"
assert_eq  "fpd lookup fails: one line says it was not checked" 1 "$(grep -c '^  fileproviderd could not be looked up (pgrep failed with exit status 3); .* was not checked this time$' "$T/stderr")"
assert_eq  "fpd lookup fails: pgrep's own error is kept" 1 "$(grep -c 'illegal byte sequence' "$T/stderr")"
assert_lacks "fpd lookup fails: not called a change" "fileproviderd changed" "$(cat "$T/stderr")"
teardown

# spec-example: dropbox-local-files / a restart is seen at the next lookup that works
setup
for f in a b c; do mkfile $f.pdf 1000 dataless; done
printf '100\nerror\n200\n' > "$STUB_STATE/fpd"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "fpd restart after a failed lookup: exit status" 2 "$rc"
assert_eq  "fpd restart after a failed lookup: stopped after the second read" "fileproviderd_restarted|2" "$(sig stopped)|$(reads)"
teardown

# spec-example: dropbox-local-files / a pid lookup that fails at the start skips the check
setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
printf 'error 2\n100\n200\n' > "$STUB_STATE/fpd"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "fpd lookup fails at the start: exit status" 0 "$rc"
assert_eq  "fpd lookup fails at the start: both files downloaded, no stop reason" "2|" "$(sig downloaded)|$(sig stopped)"
assert_eq  "fpd lookup fails at the start: one line says a restart will not be noticed" 1 "$(grep -c '^fileproviderd could not be looked up (pgrep failed with exit status 2); .* will not be noticed$' "$T/stderr")"
assert_eq  "fpd lookup fails at the start: pgrep's own error is kept" 1 "$(grep -c 'illegal byte sequence' "$T/stderr")"
assert_eq  "fpd lookup fails at the start: not looked up again" "100 200" "$(tr '\n' ' ' < "$STUB_STATE/fpd" | sed 's/ $//')"
teardown

# spec-example: dropbox-local-files / fileproviderd is gone during the download
# pgrep exits 1: none runs, which is a change and not a lookup that failed.
setup
for f in a b c; do mkfile $f.pdf 1000 dataless; done
printf '100\nnone\n' > "$STUB_STATE/fpd"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "fpd gone: exit status" 2 "$rc"
assert_eq  "fpd gone: stopped after the first read" "fileproviderd_restarted|1" "$(sig stopped)|$(reads)"
assert_has "fpd gone: says that none runs" "fileproviderd changed (pid 100 -> none)" "$(cat "$T/stderr")"
assert_lacks "fpd gone: not called a failed lookup" "could not be looked up" "$(cat "$T/stderr")"
teardown

# spec-example: dropbox-local-files / no fileproviderd at the start skips the check
setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
printf 'none\n100\n200\n' > "$STUB_STATE/fpd"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "no fpd at the start: exit status" 0 "$rc"
assert_eq  "no fpd at the start: both files downloaded, no stop reason" "2|" "$(sig downloaded)|$(sig stopped)"
assert_lacks "no fpd at the start: not called a failed lookup" "could not be looked up" "$(cat "$T/stderr")"
teardown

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

# --- verify round 3 of #33 ---

# spec-example: dropbox-local-files / find fails without a message
setup
mkfile a.pdf 1000 dataless
cat > "$T/bin/find" <<'EOF'
#!/bin/bash
/usr/bin/find "$@"
exit 1
EOF
chmod +x "$T/bin/find"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"
assert_eq "find fails silently: scan_errors" 1 "$(sig scan_errors)"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "find fails silently: download exit status" 7 "$rc"
assert_eq "find fails silently: no file read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / the listing counts as one error
setup
mkfile a.pdf 1000 dataless
mkfile locked1/x.pdf 10 ""
mkfile locked2/y.pdf 10 ""
chmod 000 "$DBX/locked1" "$DBX/locked2"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"
chmod 755 "$DBX/locked1" "$DBX/locked2"
assert_eq "two unreadable folders: one error" 1 "$(sig scan_errors)"
teardown

# spec-example: dropbox-local-files / a lone dash is a folder
setup
mkfile -/a.pdf 1000 dataless
OUT="$(cd "$DBX" && /bin/bash "$SCRIPT" local-status - 2>/dev/null)"; rc=$?
assert_eq "dash folder: exit status" 0 "$rc"
assert_eq "dash folder: files" 1 "$(sig files)"
assert_eq "dash folder: online_only" 1 "$(sig online_only)"
teardown

# spec-example: dropbox-local-files / a restart outranks fast failures
setup
for f in a b c d; do mkfile "$f.pdf" 1000 dataless; echo "$f.pdf" >> "$STUB_STATE/refuse"; done
echo on > "$STUB_STATE/policy"
printf '100\n100\n100\n200\n' > "$STUB_STATE/fpd"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq  "restart and fast failures: exit status" 2 "$rc"
assert_has "restart and fast failures: restart wins" "stopped=fileproviderd_restarted" "$OUT"
assert_eq  "restart and fast failures: three reads" 3 "$(reads)"
teardown

# spec-example: dropbox-local-files / a second run waits before its first read
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=2 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_eq "pause across runs: first run" 0 "$(cat "$RUN/exit_code" 2>/dev/null)"
last="$(cat "$(runs_dir)/last-read" 2>/dev/null)"
case "$last" in "mac-dropbox-pace 1 "*" done") ok "pause across runs: the read is recorded as done" ;; *) bad "pause across runs: the read is recorded as done" "[$last]" ;; esac
mkfile b.pdf 1000 dataless
OUT="$(DROPBOX_FIX_PAUSE=4 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
t0="$(date +%s)"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_eq  "pause across runs: second run" 0 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "pause across runs: says so" "since the last read of an earlier run" "$(cat "$RUN/messages" 2>/dev/null)"
tb="$(awk '$2 == "b.pdf" { print $1; exit }' "$STUB_STATE/read_at")"
if [ -n "$tb" ] && [ $((tb - t0)) -ge 2 ]; then ok "pause across runs: waited before the first read ($((tb - t0))s)"
else bad "pause across runs: waited before the first read" "t0=$t0 read at [$tb]"; fi
assert_eq "pause across runs: no list left in TMPDIR" "" "$(ls -A "$TMPDIR")"
teardown

# spec-example: dropbox-local-files / a restart while waiting for the pause
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=2 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
DROPBOX_FIX_RUN_DIR="$RUN" "$DROPBOX_FIX_TOOL" pace mark done
printf '100\n200\n' > "$STUB_STATE/fpd"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_eq  "restart while waiting: exit_code" 2 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "restart while waiting: stopped" "stopped=fileproviderd_restarted" "$(cat "$RUN/output" 2>/dev/null)"
assert_eq  "restart while waiting: no read" 0 "$(reads)"
teardown

# A pause with a leading zero is read as decimal and handed over without it.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=08 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "leading zero: launcher exit status" 0 "$rc"
RUN="$(runs_dir)/$(run_id_of)"
assert_eq "leading zero: pause handed over" 8 "$(cat "$RUN/pause" 2>/dev/null)"
teardown

# spec-example: dropbox-local-files / a folder in place of the record is not written into
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=1 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
mkdir "$(runs_dir)/last-read"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_has "folder record: full pause" "pausing 1s since the last read of an earlier run" "$(cat "$RUN/messages" 2>/dev/null)"
assert_has "folder record: says so" "could not be recorded" "$(cat "$RUN/messages" 2>/dev/null)"
assert_eq  "folder record: exit_code" 1 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_eq  "folder record: nothing written into it" "" "$(ls -A "$(runs_dir)/last-read")"
assert_eq  "folder record: no read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / a second Terminal download is refused while the lock is held
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
hold_lock "held0001 123"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq    "lock held: exit status" 9 "$rc"
assert_has   "lock held: names the run" "held0001" "$(cat "$T/stderr")"
assert_has   "lock held: released when they end" "releases the lock when they end" "$(cat "$T/stderr")"
assert_lacks "lock held: no rm advice" "rm " "$(cat "$T/stderr")"
assert_eq    "lock held: no Terminal call" 0 "$(terminal_calls)"
assert_eq    "lock held: only the lock" "lock" "$(ls -A "$(runs_dir)")"
stop_lock
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq    "lock held: accepted once it ends" 0 "$rc"
teardown

# spec-example: dropbox-local-files / a read left behind keeps the lock
# The dd stub records its own pid and its parent's (the download's shell) once it is
# blocking. The runner and the download's shell are then ended, and so is everything else
# the shell started (the sleep of its polling loop holds the lock as well): the refusal is
# tested only once the read is the one holder left (round 2, item 14).
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
echo a.pdf > "$STUB_STATE/block"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
( cd / && exec "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1 &
RP=$!
# Ready when the stub has written both pids as whole lines (read fails on a partial line).
dp=""; pp=""; n=0
while [ "$n" -lt 100 ]; do
  if [ -s "$STUB_STATE/dd_parents" ] && IFS= read -r pp < "$STUB_STATE/dd_parents" && IFS= read -r dp < "$STUB_STATE/hang_pids"; then break; fi
  dp=""; pp=""
  sleep 0.1; n=$((n + 1))
done
case "$dp$pp" in ''|*[!0-9]*) bad "read left behind: the read and its shell are known" "read [$dp] shell [$pp]" ;; *) ok "read left behind: the read and its shell are known" ;; esac
# End the runner and the download's shell, then everything else in the download's process
# group (its leader is that shell) that is neither the read nor a child of the read. The
# shell is not stopped first: a stopped member of a group that loses its parent gets HUP,
# and so would the read.
# The listing of the group is what finds the other holders: it must see the read, which is
# known to be alive, or an empty answer would mean nothing.
case " $(pids_of -g "$pp")" in
  *" $dp "*) ok "read left behind: the listing of the download's group sees the read" ;;
  *) bad "read left behind: the listing of the download's group sees the read" "group of $pp: [$(pids_of -g "$pp")], read $dp" ;;
esac
kill -9 "$RP" 2>/dev/null; wait "$RP" 2>/dev/null
kill -9 "$pp" 2>/dev/null
n=0
while [ "$n" -lt 50 ]; do
  alive=""
  kill -0 "$RP" 2>/dev/null && alive="$alive $RP"
  for o in $(pids_of -g "$pp"); do
    [ "$o" = "$dp" ] && continue
    [ "$(ps -o ppid= -p "$o" 2>/dev/null | tr -d ' ')" = "$dp" ] && continue
    alive="$alive $o"
    kill -9 "$o" 2>/dev/null
  done
  [ -z "$alive" ] && break
  sleep 0.1; n=$((n + 1))
done
assert_eq "read left behind: the runner, the download's shell and what else it started are gone" "" "$alive"
kill -0 "$dp" 2>/dev/null && ok "read left behind: the read is still running" || bad "read left behind: the read is still running" "pid $dp is gone"
mkfile b.pdf 1000 dataless
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX/b.pdf" 2>"$T/stderr")"; rc=$?
assert_eq "read left behind: refused while only the read lives" 9 "$rc"
kill -0 "$dp" 2>/dev/null && ok "read left behind: the read was running when it was refused" || bad "read left behind: the read was running when it was refused" "pid $dp is gone"
assert_eq "read left behind: no Terminal call for the refused one" 1 "$(terminal_calls)"
touch "$STUB_STATE/release"
rc=9; n=0
while [ "$rc" -eq 9 ] && [ "$n" -lt 30 ]; do
  sleep 0.5
  OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX/b.pdf" 2>/dev/null)"; rc=$?
  n=$((n + 1))
done
assert_eq "read left behind: accepted once it ends" 0 "$rc"
kill -0 "$dp" 2>/dev/null && { bad "read left behind: the read had ended when it was accepted" "pid $dp alive"; kill -9 "$dp"; } || ok "read left behind: the read had ended when it was accepted"
teardown

# spec-example: dropbox-local-files / an interrupt reaches the download
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
echo a.pdf > "$STUB_STATE/hang"
export DROPBOX_FIX_READ_WAIT=60
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
t0=$SECONDS
( cd / && exec "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1 &
RP=$!
n=0; while [ ! -s "$STUB_STATE/hang_pids" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
kill -INT "$RP"
wait "$RP"
took=$((SECONDS - t0))
[ "$took" -le 10 ] && ok "interrupt: the runner ends within 10 seconds ($took)" || bad "interrupt: the runner ends within 10 seconds" "took $took"
code="$(cat "$RUN/exit_code" 2>/dev/null)"
case "$code" in ''|0) bad "interrupt: exit_code is not 0" "[$code]" ;; *) ok "interrupt: exit_code is not 0 ($code)" ;; esac
alive=""; while read -r pid; do [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && { alive="$alive $pid"; kill -9 "$pid"; }; done < "$STUB_STATE/hang_pids"
assert_eq "interrupt: no read left running" "" "$alive"
teardown

# A finished run leaves the lock free for the next launch.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
ID="$(run_id_of)"
RUN="$(runs_dir)/$ID"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_eq "lock release: exit_code" 0 "$(cat "$RUN/exit_code" 2>/dev/null)"
mkfile b.pdf 1000 dataless
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "lock release: the next launch is accepted" 0 "$rc"
teardown

# spec-example: dropbox-local-files / a lock taken during the scan is seen before Terminal
setup
mkfile a.pdf 1000 dataless
cat > "$T/bin/find" <<'EOF'
#!/bin/bash
if [ ! -e "$STUB_STATE/locker" ]; then
  perl -MFcntl=:flock -e 'open(my $f, ">>", $ARGV[0]) or die; flock($f, LOCK_EX) or die;
    open(my $r, ">", $ARGV[1]); close($r); sleep 30' \
    "$HOME/.local/state/mac-dropbox/runs/lock" "$STUB_STATE/locked" </dev/null >/dev/null 2>&1 &
  echo $! > "$STUB_STATE/locker"
  n=0; while [ ! -e "$STUB_STATE/locked" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
fi
exec /usr/bin/find "$@"
EOF
chmod +x "$T/bin/find"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "lock during scan: exit status" 9 "$rc"
assert_eq  "lock during scan: no Terminal call" 0 "$(terminal_calls)"
assert_eq  "lock during scan: no run left" "lock" "$(ls -A "$(runs_dir)")"
kill "$(cat "$STUB_STATE/locker" 2>/dev/null)" 2>/dev/null
teardown

# spec-example: dropbox-local-files / the runner refuses while another holds the lock
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
hold_lock "other001 1"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_eq  "runner, lock held: exit_code" 9 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "runner, lock held: reason" "another Terminal download" "$(cat "$RUN/output" 2>/dev/null)"
assert_eq  "runner, lock held: no read" 0 "$(reads)"
stop_lock
teardown

# spec-example: dropbox-local-files / a lookup creates nothing
setup
OUT="$(/bin/bash "$SCRIPT" terminal-result zzzz9999 2>/dev/null)"; rc=$?
assert_eq "lookup without a runs folder: exit status" 1 "$rc"
[ -e "$HOME/.local" ] && bad "lookup without a runs folder: nothing created" "$HOME/.local exists" || ok "lookup without a runs folder: nothing created"
OUT="$(/bin/bash "$SCRIPT" terminal-cancel zzzz9999 2>/dev/null)"; rc=$?
assert_eq "cancel without a runs folder: exit status" 1 "$rc"
[ -e "$HOME/.local" ] && bad "cancel without a runs folder: nothing created" "$HOME/.local exists" || ok "cancel without a runs folder: nothing created"
teardown

# spec-example: dropbox-local-files / an open runs folder is refused and left as it is
setup
mkfile a.pdf 1000 dataless
mkdir -p "$HOME/.local/state/mac-dropbox/runs"
chmod 755 "$HOME/.local/state/mac-dropbox/runs"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "runs folder 755: exit status" 1 "$rc"
assert_eq  "runs folder 755: mode unchanged" 755 "$(mode_of "$HOME/.local/state/mac-dropbox/runs")"
assert_eq  "runs folder 755: no Terminal call" 0 "$(terminal_calls)"
OUT="$(/bin/bash "$SCRIPT" terminal-result zzzz9999 2>/dev/null)"
assert_eq  "runs folder 755: lookup leaves the mode" 755 "$(mode_of "$HOME/.local/state/mac-dropbox/runs")"
teardown

# spec-example: dropbox-local-files / any ACL entry on the runs folder is refused
setup
mkfile a.pdf 1000 dataless
mkdir -p "$HOME/.local/state/mac-dropbox/runs"
chmod 700 "$HOME/.local/state/mac-dropbox/runs"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
ID="$(run_id_of)"
if chmod +a "everyone deny delete" "$HOME/.local/state/mac-dropbox/runs" 2>/dev/null; then
  : > "$STUB_STATE/osa_calls"
  OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
  OUT2="$(/bin/bash "$SCRIPT" terminal-result "$ID" 2>/dev/null)"; rc2=$?
  chmod -N "$HOME/.local/state/mac-dropbox/runs"
  OUT3="$(/bin/bash "$SCRIPT" terminal-result "$ID" 2>/dev/null)"; rc3=$?
  assert_eq "any ACL: the run is found again without the ACL" 0 "$rc3"
  assert_eq "any ACL: exit status" 1 "$rc"
  assert_eq "any ACL: no Terminal call" 0 "$(terminal_calls)"
  assert_eq "any ACL: lookup exit status" 1 "$rc2"
else
  ok "any ACL: skipped (this volume does not take ACLs)"
fi
teardown

# spec-example: dropbox-local-files / a cancel whose cleanup fails stays cancelled
setup
mkrun
: > "$RUN/path"
chflags uchg "$RUN/path"
OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>"$T/stderr")"; rc=$?
assert_eq  "cancel, cleanup fails: exit status" 0 "$rc"
assert_eq  "cancel, cleanup fails: cancelled" yes "$(sig cancelled)"
assert_eq  "cancel, cleanup fails: claim kept" cancel "$(readlink "$RUN/claim" 2>/dev/null)"
[ -f "$RUN/mac-dropbox-run" ] && ok "cancel, cleanup fails: marker kept" || bad "cancel, cleanup fails: marker kept" "removed"
chflags nouchg "$RUN/path"
teardown

# spec-example: dropbox-local-files / a claim that is a folder
setup
mkrun
mkdir "$RUN/claim"
OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>/dev/null)"; rc=$?
assert_eq "claim folder: cancel exit status" 1 "$rc"
assert_eq "claim folder: not cancelled" "" "$(sig cancelled)"
assert_eq "claim folder: left untouched" "" "$(ls -A "$RUN/claim")"
teardown

# spec-example: dropbox-local-files / the runner does nothing when the claim is a folder
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
mkdir "$RUN/claim"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq "runner, claim folder: exit status" 0 "$rc"
assert_eq "runner, claim folder: no read" 0 "$(reads)"
assert_eq "runner, claim folder: left untouched" "" "$(ls -A "$RUN/claim")"
teardown

# spec-example: dropbox-local-files / runner refuses bad hand-off files
for kind in two_paths one_nul two_pause_lines; do
  setup
  mkfile a.pdf 1000 dataless
  echo on > "$STUB_STATE/policy"
  OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
  RUN="$(runs_dir)/$(run_id_of)"
  chmod 600 "$RUN/path" "$RUN/pause"
  case "$kind" in
    two_paths)       printf '%s\0' "$DBX" >> "$RUN/path"; want="exactly one path" ;;
    one_nul)         printf '\0' > "$RUN/path"; want="exactly one path" ;;
    two_pause_lines) printf '180\n0\n' > "$RUN/pause"; want="pause file" ;;
  esac
  ( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
  assert_eq  "runner, $kind: exit_code" 8 "$(cat "$RUN/exit_code" 2>/dev/null)"
  assert_has "runner, $kind: reason" "$want" "$(cat "$RUN/output" 2>/dev/null)"
  assert_eq  "runner, $kind: no read" 0 "$(reads)"
  teardown
done

# spec-example: dropbox-local-files / the runner keeps messages apart from the output
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
ID="$(run_id_of)"
RUN="$(runs_dir)/$ID"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_has  "runner messages: progress in messages" "pass 1, file 1/1" "$(cat "$RUN/messages" 2>/dev/null)"
assert_lacks "runner messages: no progress in output" "pass 1" "$(cat "$RUN/output" 2>/dev/null)"
OUT="$(/bin/bash "$SCRIPT" terminal-result "$ID" 2>/dev/null)"
assert_has "runner messages: separator" "--- download messages ---" "$OUT"
teardown

# spec-example: dropbox-local-files / the stop reason is reported before the output
setup
mkrun
ln -s runner "$RUN/claim"
echo 2 > "$RUN/exit_code"
printf 'stopped=fileproviderd_restarted\ndownloaded=1\nstill_online_only=1\nonline_only_file=b.pdf\n' > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"
assert_eq "stop reason: key" fileproviderd_restarted "$(printf '%s\n' "$OUT" | sed -n '1,/^--- download output ---$/s/^stopped=//p')"
teardown
setup
mkrun
ln -s runner "$RUN/claim"
echo 2 > "$RUN/exit_code"
printf 'stopped=something_else\n' > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"
assert_eq "stop reason: unknown value" unknown "$(printf '%s\n' "$OUT" | sed -n '1,/^--- download output ---$/s/^stopped=//p')"
teardown

# spec-example: dropbox-local-files / an interrupted run
setup
mkrun
ln -s runner "$RUN/claim"
sh -c 'exit 0' & dead=$!; wait "$dead"
echo "$dead" > "$RUN/pid"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "interrupted: exit status" 0 "$rc"
assert_eq "interrupted: started" yes "$(sig started)"
assert_eq "interrupted: interrupted" yes "$(sig interrupted)"
assert_eq "interrupted: finished" no "$(sig finished)"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>&1 >/dev/null)"
assert_lacks "interrupted: no rm advice" "rm " "$OUT"
teardown

# spec-example: dropbox-local-files / a run removed while waiting
setup
mkrun
runner_claim
# The folder goes three seconds in, so that terminal-result has found it before it goes.
( sleep 3; rm -rf "$RUN" ) &
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 8 2>"$T/stderr")"; rc=$?
wait
assert_eq  "removed while waiting: exit status" 1 "$rc"
assert_has "removed while waiting: reason" "removed while waiting" "$(cat "$T/stderr")"
teardown

# spec-example: dropbox-local-files / an empty stop reason is unknown
setup
mkrun
ln -s runner "$RUN/claim"
echo 2 > "$RUN/exit_code"
printf 'stopped=\ndownloaded=0\n' > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"
assert_eq "empty stop reason: unknown" unknown "$(printf '%s\n' "$OUT" | sed -n '1,/^--- download output ---$/s/^stopped=//p')"
teardown

# spec-example: dropbox-local-files / messages that are not a file are refused
setup
mkrun
ln -s runner "$RUN/claim"
echo 0 > "$RUN/exit_code"
: > "$RUN/output"
mkdir "$RUN/messages"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "messages folder: exit status" 1 "$rc"
assert_eq "messages folder: no result printed" "" "$(sig finished)"
[ -d "$RUN" ] && ok "messages folder: run kept" || bad "messages folder: run kept" "removed"
teardown

# spec-example: dropbox-local-files / sorting fails
setup
mkfile a.pdf 1000 dataless
cat > "$T/bin/sort" <<'EOF'
#!/bin/bash
cat >/dev/null
exit 1
EOF
chmod +x "$T/bin/sort"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"
assert_eq "sort fails: scan_errors" 1 "$(sig scan_errors)"
OUT="$(/bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "sort fails: download exit status" 7 "$rc"
teardown

# spec-example: dropbox-local-files / a group-writable folder on the way is refused
setup
mkfile a.pdf 1000 dataless
mkdir -p "$HOME/.local/state"
chmod 775 "$HOME/.local"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
chmod 755 "$HOME/.local"
assert_eq  "group-writable level: exit status" 1 "$rc"
assert_has "group-writable level: names it" "/.local can be changed by another account" "$(cat "$T/stderr")"
assert_eq  "group-writable level: no Terminal call" 0 "$(terminal_calls)"
assert_eq  "group-writable level: nothing created under it" "" "$(ls -A "$HOME/.local/state")"
teardown

# spec-example: dropbox-local-files / a linked level is refused
setup
mkfile a.pdf 1000 dataless
mkdir -p "$HOME/.local/state" "$T/elsewhere"
chmod 700 "$T/elsewhere"
ln -s "$T/elsewhere" "$HOME/.local/state/mac-dropbox"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "linked level: exit status" 1 "$rc"
assert_has "linked level: reason" "symbolic link" "$(cat "$T/stderr")"
assert_eq  "linked level: nothing created there" "" "$(ls -A "$T/elsewhere")"
assert_eq  "linked level: no Terminal call" 0 "$(terminal_calls)"
teardown

# spec-example: dropbox-local-files / a deny-only ACL on the home folder is accepted
setup
mkfile a.pdf 1000 dataless
if chmod +a "group:everyone deny delete" "$HOME" 2>/dev/null; then
  OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
  chmod -N "$HOME"
  assert_eq "deny-only ACL: exit status" 0 "$rc"
  assert_eq "deny-only ACL: one Terminal call" 1 "$(terminal_calls)"
  if chmod +a "everyone allow add_file" "$HOME" 2>/dev/null; then
    OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
    chmod -N "$HOME"
    assert_eq "allowing ACL on the way: exit status" 1 "$rc"
    assert_eq "allowing ACL on the way: no second Terminal call" 1 "$(terminal_calls)"
  else
    bad "allowing ACL on the way" "the allow entry could not be set although the deny entry could"
  fi
else
  ok "deny-only ACL: skipped (this volume does not take ACLs)"
fi
teardown

# spec-example: dropbox-local-files / the path handed to Terminal is physical
setup
mkfile a.pdf 1000 dataless
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
PHYS_RUNS="$(cd -P "$HOME/.local/state/mac-dropbox/runs" && pwd -P)"
[ "$PHYS_RUNS" != "$HOME/.local/state/mac-dropbox/runs" ] && ok "physical path: the fixture's path differs from its physical path" || bad "physical path: the fixture's path differs from its physical path" "same path"
assert_eq "physical path: run folder" "$PHYS_RUNS/$(run_id_of)" "$(sed -n 3p "$STUB_STATE/osa_args")"
teardown

# spec-example: dropbox-local-files / a runs folder with the sticky bit is refused
setup
mkfile a.pdf 1000 dataless
mkdir -p "$HOME/.local/state/mac-dropbox/runs"
chmod 1700 "$HOME/.local/state/mac-dropbox/runs"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "runs 1700: exit status" 1 "$rc"
assert_eq "runs 1700: no Terminal call" 0 "$(terminal_calls)"
teardown

# No record: the first read waits the whole pause.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=1 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_has "no record: full pause" "pausing 1s since the last read of an earlier run" "$(cat "$RUN/messages" 2>/dev/null)"
assert_eq  "no record: exit_code" 0 "$(cat "$RUN/exit_code" 2>/dev/null)"
teardown

# A done record of this boot whose time is ahead of the clock waits the whole pause.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=1 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
printf 'mac-dropbox-pace 1 %s 18000000000000000000 done\n' "$(sysctl -n kern.bootsessionuuid)" > "$(runs_dir)/last-read"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_has "future record: full pause" "pausing 1s since the last read of an earlier run" "$(cat "$RUN/messages" 2>/dev/null)"
teardown

# spec-example: dropbox-local-files / a record that cannot be written is removed
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
DROPBOX_FIX_RUN_DIR="$RUN" "$DROPBOX_FIX_TOOL" pace mark done
mkdir "$(runs_dir)/last-read.tmp"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_has "record not written: says so" "could not be recorded" "$(cat "$RUN/messages" 2>/dev/null)"
[ -e "$(runs_dir)/last-read" ] && bad "record not written: the old record is removed" "still there" || ok "record not written: the old record is removed"
teardown

# spec-example: dropbox-local-files / a list entry without its NUL is a scan error
setup
mkfile a.pdf 1000 dataless
cat > "$T/bin/sort" <<'EOF'
#!/bin/bash
cat
printf 'partial'
EOF
chmod +x "$T/bin/sort"
OUT="$(/bin/bash "$SCRIPT" local-status "$DBX" 2>/dev/null)"
case "$(sig scan_errors)" in ''|0) bad "partial entry: scan_errors" "[$(sig scan_errors)]" ;; *) ok "partial entry: scan_errors" ;; esac
teardown

# spec-example: dropbox-local-files / a result that cannot be written keeps the run
setup
mkrun
ln -s runner "$RUN/claim"
echo 0 > "$RUN/exit_code"
echo downloaded=1 > "$RUN/output"
/bin/bash "$SCRIPT" terminal-result test0001 >&- 2>/dev/null; rc=$?
assert_eq "result not written: exit status" 1 "$rc"
[ -d "$RUN" ] && ok "result not written: run kept" || bad "result not written: run kept" "removed"
teardown

# spec-example: dropbox-local-files / a run id that cannot be printed
setup
mkfile a.pdf 1000 dataless
/bin/bash "$SCRIPT" download-via-terminal "$DBX" >&- 2>"$T/stderr"; rc=$?
assert_eq  "run id not printed: exit status" 1 "$rc"
assert_has "run id not printed: id on stderr" "run_id=" "$(cat "$T/stderr")"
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

# --- the dropbox-run tool (#36) ---

# The runner wrote no pid after a cancel.
setup
mkfile a.pdf 1000 dataless
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
ln -s cancel "$RUN/claim"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
[ -e "$RUN/pid" ] && bad "runner after cancel: no pid" "pid written" || ok "runner after cancel: no pid"
teardown

# spec-example: dropbox-local-files / a cancel before the runner leaves no folder behind
setup
mkfile a.pdf 1000 dataless
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
ID="$(run_id_of)"
RUN="$(runs_dir)/$ID"
OUT="$(/bin/bash "$SCRIPT" terminal-cancel "$ID" 2>/dev/null)"
assert_eq "cancel then runner: cancelled" yes "$(sig cancelled)"
ERR="$( ( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) 2>&1 >/dev/null)"
assert_eq "cancel then runner: no error output" "" "$ERR"
[ -e "$RUN" ] && bad "cancel then runner: no folder left" "$(ls -A "$RUN")" || ok "cancel then runner: no folder left"
teardown

# spec-example: dropbox-local-files / a direct download calls no clock
setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
cat > "$T/bin/date" <<'EOF'
#!/bin/bash
echo date >> "$STUB_STATE/clock_calls"
exec /bin/date "$@"
EOF
cat > "$T/fake-tool" <<'EOF'
#!/bin/bash
echo tool >> "$STUB_STATE/clock_calls"
exit 0
EOF
chmod +x "$T/bin/date" "$T/fake-tool"
OUT="$(DROPBOX_FIX_TOOL="$T/fake-tool" DROPBOX_FIX_PAUSE=1 /bin/bash "$SCRIPT" download "$DBX" 2>/dev/null)"; rc=$?
assert_eq "direct download: exit status" 0 "$rc"
assert_eq "direct download: no clock or tool call" "" "$(cat "$STUB_STATE/clock_calls" 2>/dev/null)"
teardown

# A copy of the plugin, for the pin file cases.
plugin_copy() {
  mkdir -p "$T/plugin"
  cp -R "$REPO_ROOT/plugin/scripts" "$REPO_ROOT/plugin/data" "$T/plugin/"
  rm -f "$T/plugin/data/dropbox-run.pin"
  PSCRIPT="$T/plugin/scripts/dropbox-fix.sh"
}
digest() { shasum -a 256 "$1" | awk '{ print $1 }'; }
# The private copies of an installed tool that are left under the install folder
# (~/.local/share/mac-dropbox/tool.XXXXXX; before round 2 of #36 they were in TMPDIR).
tool_copies() { ls -A "$HOME/.local/share/mac-dropbox" 2>/dev/null | grep '^tool\.'; }

# spec-example: dropbox-local-files / no pin, exit 10
setup
plugin_copy
mkfile a.pdf 1000 dataless
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "no pin: download-via-terminal" 10 "$rc"
assert_has "no pin: says so" "pins no dropbox-run" "$(cat "$T/stderr")"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-result abcd1234 2>/dev/null)"; rc=$?
assert_eq  "no pin: terminal-result" 10 "$rc"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" install-tool 2>/dev/null)"; rc=$?
assert_eq  "no pin: install-tool" 10 "$rc"
assert_eq  "no pin: no Terminal call" 0 "$(terminal_calls)"
[ -e "$HOME/.local" ] && bad "no pin: nothing created" "$HOME/.local exists" || ok "no pin: nothing created"
teardown

# spec-example: dropbox-local-files / a binary that does not match the pin is not used
setup
plugin_copy
mkfile a.pdf 1000 dataless
printf 'good' > "$T/good"
printf 'version=1.0.0\nsha256=%s\n' "$(digest "$T/good")" > "$T/plugin/data/dropbox-run.pin"
mkdir -p "$HOME/.local/share/mac-dropbox/bin"
printf 'other' > "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
chmod 755 "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "pin mismatch: exit status" 10 "$rc"
assert_has "pin mismatch: says so" "does not match" "$(cat "$T/stderr")"
teardown

# A pinned, matching binary is used.
setup
plugin_copy
mkfile a.pdf 1000 ""
printf 'version=1.0.0\nsha256=%s\n' "$(digest "$TOOL_BIN")" > "$T/plugin/data/dropbox-run.pin"
mkdir -p "$HOME/.local/share/mac-dropbox/bin"
cp "$TOOL_BIN" "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "pin match: exit status" 0 "$rc"
assert_eq "pin match: output" "online_only=0" "$OUT"
teardown

# A malformed pin is no pin.
setup
plugin_copy
mkfile a.pdf 1000 dataless
printf 'version=1.0.0\nsha256=ABC\n' > "$T/plugin/data/dropbox-run.pin"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "malformed pin: exit status" 10 "$rc"
teardown

# spec-example: dropbox-local-files / install-tool checks the download
setup
plugin_copy
printf 'good' > "$T/good"
printf 'version=1.0.0\nsha256=%s\n' "$(digest "$T/good")" > "$T/plugin/data/dropbox-run.pin"
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; *) echo "$1" >> "$STUB_STATE/curl_args"; shift ;; esac; done
printf '%s' "$(cat "$STUB_STATE/curl_body")" > "$out"
EOF
chmod +x "$T/bin/curl"
printf 'bad' > "$STUB_STATE/curl_body"
BIN="$HOME/.local/share/mac-dropbox/bin"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" install-tool 2>/dev/null)"; rc=$?
assert_eq "install bad: exit status" 1 "$rc"
assert_eq "install bad: nothing left" "" "$(ls -A "$BIN" 2>/dev/null)"
printf 'good' > "$STUB_STATE/curl_body"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" install-tool 2>/dev/null)"; rc=$?
assert_eq  "install good: exit status" 0 "$rc"
assert_has "install good: prints installed=" "installed=" "$OUT"
assert_eq  "install good: content" good "$(cat "$BIN/dropbox-run-1.0.0" 2>/dev/null)"
assert_eq  "install good: mode" 755 "$(mode_of "$BIN/dropbox-run-1.0.0")"
assert_has "install good: release URL" "releases/download/v1.0.0/dropbox-run" "$(cat "$STUB_STATE/curl_args")"
teardown

# spec-example: dropbox-local-files / the CI steps
CI="$REPO_ROOT/.github/workflows/ci.yml"
bline="$(grep -n 'swift build' "$CI" | head -1 | cut -d: -f1)"
tline="$(grep -n 'swift test' "$CI" | head -1 | cut -d: -f1)"
shline="$(grep -n 'tests/test_' "$CI" | head -1 | cut -d: -f1)"
if [ -n "$bline" ] && [ -n "$tline" ] && [ -n "$shline" ] && [ "$bline" -lt "$tline" ] && [ "$tline" -lt "$shline" ]; then
  ok "CI: swift build, then swift test, then the bash suites"
else
  bad "CI: swift build, then swift test, then the bash suites" "build=$bline test=$tline bash=$shline"
fi
assert_has "CI: the bash suites get the tool" "DROPBOX_FIX_TOOL" "$(cat "$CI")"

# Round 7 of #33, item 3: pending is written before every read, not only the first.
setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
echo b.pdf > "$STUB_STATE/block"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
( cd / && exec "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1 &
RP=$!
n=0; while [ "$(reads b.pdf)" -lt 1 ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
assert_eq "pending per read: a.pdf was read first" 1 "$(reads a.pdf)"
case "$(cat "$(runs_dir)/last-read" 2>/dev/null)" in *" pending") ok "pending per read: pending during the second read" ;; *) bad "pending per read: pending during the second read" "[$(cat "$(runs_dir)/last-read" 2>/dev/null)]" ;; esac
touch "$STUB_STATE/release"
wait "$RP"
case "$(cat "$(runs_dir)/last-read" 2>/dev/null)" in *" done") ok "pending per read: done after it" ;; *) bad "pending per read: done after it" "[$(cat "$(runs_dir)/last-read" 2>/dev/null)]" ;; esac
teardown

# Round 7 of #33, item 10: a refusal whose reason cannot be written publishes no exit code.
setup
mkfile a.pdf 1000 dataless
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
chmod 600 "$RUN/pause"
printf 'x\n' > "$RUN/pause"
mkdir "$RUN/output"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq "refusal without output: exit status" 8 "$rc"
[ -e "$RUN/exit_code" ] && bad "refusal without output: no exit_code" "exit_code written" || ok "refusal without output: no exit_code"
assert_eq "refusal without output: no read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / the installed tool runs only as a checked copy
setup
plugin_copy
mkfile a.pdf 1000 ""
printf 'version=1.0.0\nsha256=%s\n' "$(digest "$TOOL_BIN")" > "$T/plugin/data/dropbox-run.pin"
mkdir -p "$HOME/.local/share/mac-dropbox/bin"
cp "$TOOL_BIN" "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
chmod 600 "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "checked copy: a non-executable installed file still runs, as a copy" 0 "$rc"
assert_eq "checked copy: output" "online_only=0" "$OUT"
assert_eq "checked copy: the private copy is removed" "" "$(tool_copies)"
# The same file with one byte changed is refused, wherever it was changed from.
printf 'x' >> "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "checked copy: changed bytes are refused" 10 "$rc"
assert_has "checked copy: says it does not match" "does not match" "$(cat "$T/stderr")"
assert_eq  "checked copy: no copy left after a refusal" "" "$(tool_copies)"
teardown

# DROPBOX_FIX_TOOL set but empty, or not an absolute path, is no tool (exit 10).
setup
mkfile a.pdf 1000 dataless
OUT="$(DROPBOX_FIX_TOOL= /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "tool seam: empty is exit 10" 10 "$rc"
OUT="$( cd "$(dirname "$TOOL_BIN")" && DROPBOX_FIX_TOOL=dropbox-run /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "tool seam: a relative name is exit 10" 10 "$rc"
assert_eq "tool seam: no Terminal call" 0 "$(terminal_calls)"
teardown

# install-tool does not move the download into a folder that sits at the destination.
setup
plugin_copy
printf 'good' > "$T/good"
printf 'version=1.0.0\nsha256=%s\n' "$(digest "$T/good")" > "$T/plugin/data/dropbox-run.pin"
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; *) shift ;; esac; done
printf 'good' > "$out"
EOF
chmod +x "$T/bin/curl"
BIN="$HOME/.local/share/mac-dropbox/bin"
mkdir -p "$BIN/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" install-tool 2>/dev/null)"; rc=$?
assert_eq "install onto a folder: exit status" 1 "$rc"
assert_eq "install onto a folder: the folder stays empty" "" "$(ls -A "$BIN/dropbox-run-1.0.0")"
assert_eq "install onto a folder: no temporary file left" "dropbox-run-1.0.0" "$(ls -A "$BIN")"
teardown

# spec-example: dropbox-local-files / a broken pipe on standard output
# The run id goes to stderr and the exit status is 1.
setup
mkfile a.pdf 1000 dataless
/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr" | { exec 0<&-; sleep 2; }
rc=${PIPESTATUS[0]}
assert_eq  "broken pipe: exit status" 1 "$rc"
assert_has "broken pipe: run id on stderr" "run_id=" "$(cat "$T/stderr")"
teardown

# spec-example: dropbox-local-files / the tool shortens the wait after a recent record
# pace wait, run as the tool is run, gives less than the pause after a recent done record.
setup
mkdir -p "$(runs_dir)/abcd1234"
chmod 700 "$HOME/.local" "$HOME/.local/state" "$HOME/.local/state/mac-dropbox" "$(runs_dir)" "$(runs_dir)/abcd1234"
DROPBOX_FIX_RUN_DIR="$(runs_dir)/abcd1234" "$DROPBOX_FIX_TOOL" pace mark done
sleep 2
left="$(DROPBOX_FIX_RUN_DIR="$(runs_dir)/abcd1234" "$DROPBOX_FIX_TOOL" pace wait 30)"
case "$left" in 2[6789]|30) [ "$left" -lt 30 ] && ok "pace wait: shorter than the pause ($left)" || bad "pace wait: shorter than the pause" "$left" ;; *) bad "pace wait: shorter than the pause" "[$left]" ;; esac
assert_eq "pace wait: a pending record waits the whole pause" 30 "$(DROPBOX_FIX_RUN_DIR="$(runs_dir)/abcd1234" "$DROPBOX_FIX_TOOL" pace mark pending; DROPBOX_FIX_RUN_DIR="$(runs_dir)/abcd1234" "$DROPBOX_FIX_TOOL" pace wait 30)"
teardown

# spec-example: dropbox-local-files / a restrictive umask
# A restrictive umask does not change the mode of the folders the tool creates.
setup
mkfile a.pdf 1000 dataless
# 0177 takes the owner's search bit away from new folders, which would leave them unusable.
OUT="$( umask 0177; /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "umask 0177: exit status" 0 "$rc"
assert_eq "umask 0177: .local is 700" 700 "$(mode_of "$HOME/.local")"
assert_eq "umask 0177: the run folder is 700" 700 "$(mode_of "$(runs_dir)/$(run_id_of)")"
teardown


# spec-example: dropbox-local-files / a FIFO or an oversized file at the install path
# The installed path is a FIFO: refused at once, nothing hangs.
setup
plugin_copy
mkfile a.pdf 1000 dataless
printf 'version=1.0.0\nsha256=%s\n' "$(digest "$TOOL_BIN")" > "$T/plugin/data/dropbox-run.pin"
mkdir -p "$HOME/.local/share/mac-dropbox/bin"
mkfifo "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
t0=$SECONDS
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "installed FIFO: exit 10" 10 "$rc"
[ $((SECONDS - t0)) -le 5 ] && ok "installed FIFO: does not hang" || bad "installed FIFO: does not hang" "took $((SECONDS - t0))s"
teardown

# The installed file is larger than the limit: refused, and its copy is removed.
setup
plugin_copy
mkfile a.pdf 1000 dataless
printf 'version=1.0.0\nsha256=%s\n' "$(digest "$TOOL_BIN")" > "$T/plugin/data/dropbox-run.pin"
mkdir -p "$HOME/.local/share/mac-dropbox/bin"
/bin/dd if=/dev/zero of="$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0" bs=1 count=1 seek=$((64 * 1024 * 1024 + 9)) 2>/dev/null
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "oversized tool: exit 10" 10 "$rc"
assert_has "oversized tool: says it is too large" "larger than" "$(cat "$T/stderr")"
assert_eq  "oversized tool: no copy left" "" "$(tool_copies)"
assert_eq  "oversized tool: no Terminal call" 0 "$(terminal_calls)"
teardown

# --- verify round 2 of #36 ---

# A pin for the built tool, and that tool installed for it.
install_pinned() {
  printf 'version=1.0.0\nsha256=%s\n' "$(digest "$TOOL_BIN")" > "$T/plugin/data/dropbox-run.pin"
  mkdir -p "$HOME/.local/share/mac-dropbox/bin"
  cp "$TOOL_BIN" "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
}

# spec-example: dropbox-local-files / the checked copy is made next to the installed file
# (round 2, item 1). TMPDIR is a folder of the test's; the find stub of the scan, which runs
# while the copy is in use, records what is in both places.
setup
plugin_copy
install_pinned
mkfile a.pdf 1000 dataless
cat > "$T/bin/find" <<'EOF'
#!/bin/bash
if [ ! -e "$STUB_STATE/copy_during" ]; then
  ls -A "$TMPDIR" > "$STUB_STATE/tmpdir_during"
  for d in "$HOME/.local/share/mac-dropbox"/tool.*; do
    [ -d "$d" ] && printf '%s %s\n' "$d" "$(/usr/bin/stat -f %Lp "$d")"
  done > "$STUB_STATE/copy_during"
fi
exec /usr/bin/find "$@"
EOF
chmod +x "$T/bin/find"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "copy location: exit status" 0 "$rc"
case "$(run_id_of)" in ????????) ok "copy location: run_id printed" ;; *) bad "copy location: run_id printed" "[$OUT]" ;; esac
assert_eq "copy location: nothing in TMPDIR while the tool runs" "" "$(cat "$STUB_STATE/tmpdir_during" 2>/dev/null)"
assert_eq "copy location: one private folder under the install folder while the tool runs" 1 "$(grep -c . "$STUB_STATE/copy_during" 2>/dev/null)"
case "$(cat "$STUB_STATE/copy_during" 2>/dev/null)" in
  "$HOME/.local/share/mac-dropbox/tool."??????" 700") ok "copy location: it is tool.XXXXXX, mode 700" ;;
  *) bad "copy location: it is tool.XXXXXX, mode 700" "[$(cat "$STUB_STATE/copy_during" 2>/dev/null)]" ;;
esac
assert_eq "copy location: removed afterwards" "" "$(tool_copies)"
assert_eq "copy location: nothing in TMPDIR afterwards" "" "$(ls -A "$TMPDIR")"
teardown

# spec-example: dropbox-local-files / an installed tool that cannot be prepared is exit 1
# (round 2, item 11).
setup
plugin_copy
install_pinned
mkfile a.pdf 1000 dataless
chmod 555 "$HOME/.local/share/mac-dropbox"
for sub in "download-via-terminal $DBX" "terminal-result abcd1234" "terminal-cancel abcd1234"; do
  # shellcheck disable=SC2086
  OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" $sub 2>"$T/stderr")"; rc=$?
  assert_eq  "tool not prepared, ${sub%% *}: exit status" 1 "$rc"
  assert_has "tool not prepared, ${sub%% *}: says it is installed" "is installed, but" "$(cat "$T/stderr")"
  assert_has "tool not prepared, ${sub%% *}: not install-tool, not Finder" "not a case for install-tool or for the Finder route" "$(cat "$T/stderr")"
  assert_eq  "tool not prepared, ${sub%% *}: nothing on stdout" "" "$OUT"
done
assert_eq "tool not prepared: no Terminal call" 0 "$(terminal_calls)"
chmod 755 "$HOME/.local/share/mac-dropbox"
# The installed file cannot be read: the same exit 1.
chmod 000 "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "tool not readable: exit status" 1 "$rc"
assert_has "tool not readable: not install-tool, not Finder" "not a case for install-tool or for the Finder route" "$(cat "$T/stderr")"
assert_eq  "tool not readable: no copy left" "" "$(tool_copies)"
chmod 755 "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
# Not installed, and installed with other bytes: exit 10, and stderr names install-tool.
rm -f "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "tool not installed: exit status" 10 "$rc"
assert_has "tool not installed: names install-tool" "run install-tool" "$(cat "$T/stderr")"
printf 'other' > "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq  "tool with other bytes: exit status" 10 "$rc"
assert_has "tool with other bytes: names install-tool" "run install-tool" "$(cat "$T/stderr")"
assert_eq  "tool with other bytes: no Terminal call" 0 "$(terminal_calls)"
teardown

# spec-example: dropbox-local-files / the wrapper becomes the tool
# (round 3). dropbox-fix.sh replaces itself with the tool (exec): the process that gets a
# signal sent to the wrapper's pid is the tool, and its exit status is the subcommand's.
# The tool here is a script that records its pid and the signal it gets.
fake_tool() {
  cat > "$T/fake-tool" <<'EOF'
#!/bin/bash
trap 'echo TERM >> "$STUB_STATE/tool_signals"; exit 7' TERM
trap 'echo HUP >> "$STUB_STATE/tool_signals"; exit 8' HUP
echo "$*" > "$STUB_STATE/tool_args"
echo $$ > "$STUB_STATE/tool_pid"
n=0; while [ "$n" -lt 150 ]; do sleep 0.1; n=$((n + 1)); done
echo "not signalled" >> "$STUB_STATE/tool_signals"
exit 0
EOF
  chmod +x "$T/fake-tool"
}
for sg in TERM HUP; do
  case "$sg" in TERM) want=7 ;; *) want=8 ;; esac
  setup
  fake_tool
  DROPBOX_FIX_TOOL="$T/fake-tool" /bin/bash "$SCRIPT" terminal-cancel abcd1234 >/dev/null 2>&1 &
  WP=$!
  n=0; while [ ! -s "$STUB_STATE/tool_pid" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
  assert_eq "wrapper becomes the tool ($sg): the tool has the wrapper's pid" "$WP" "$(cat "$STUB_STATE/tool_pid" 2>/dev/null)"
  assert_eq "wrapper becomes the tool ($sg): the tool got the subcommand" "cancel abcd1234" "$(cat "$STUB_STATE/tool_args" 2>/dev/null)"
  kill "-$sg" "$WP"
  wait "$WP"; rc=$?
  assert_eq "wrapper becomes the tool ($sg): the exit status is the tool's" "$want" "$rc"
  assert_eq "wrapper becomes the tool ($sg): the tool got the signal" "$sg" "$(cat "$STUB_STATE/tool_signals" 2>/dev/null)"
  assert_eq "wrapper becomes the tool ($sg): nothing of it is left" "" "$(pids_of -f "$T/fake-tool")"
  teardown
done

# spec-example: dropbox-local-files / an interrupt ends a wait for a result
# The wrapper is started in the background, where a shell without job control starts it
# with INT ignored: the tool sets INT back, so INT, TERM and HUP each end the wait.
for sg in INT TERM HUP; do
  case "$sg" in INT) want=130 ;; TERM) want=143 ;; *) want=129 ;; esac
  setup
  mkrun
  runner_claim
  t0=$SECONDS
  /bin/bash "$SCRIPT" terminal-result test0001 30 >"$T/stdout" 2>/dev/null &
  WP=$!
  sleep 1.5
  kill "-$sg" "$WP"
  wait "$WP"; rc=$?
  assert_eq "result interrupted ($sg): exit status" "$want" "$rc"
  [ $((SECONDS - t0)) -le 6 ] && ok "result interrupted ($sg): the wait ends at once" || bad "result interrupted ($sg): the wait ends at once" "took $((SECONDS - t0))s"
  assert_eq "result interrupted ($sg): nothing printed" "" "$(cat "$T/stdout")"
  [ -f "$RUN/mac-dropbox-run" ] && ok "result interrupted ($sg): the run is kept" || bad "result interrupted ($sg): the run is kept" "removed"
  teardown
done

# spec-example: dropbox-local-files / the tool removes its own checked copy
# The installed, pinned tool runs as a copy in tool.XXXXXX; no shell is left to remove it,
# so the tool does, when it ends by itself and when a signal ends it.
setup
plugin_copy
install_pinned
mkrun
runner_claim
env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-result test0001 30 >/dev/null 2>&1 &
WP=$!
n=0; while [ -z "$(tool_copies)" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
n=0; while ! /bin/ps -o command= -p "$WP" 2>/dev/null | grep -q '/tool\.[A-Za-z0-9]*/dropbox-run result test0001 30' && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
case "$(/bin/ps -o command= -p "$WP" 2>/dev/null)" in
  *"/.local/share/mac-dropbox/tool."*"/dropbox-run result test0001 30") ok "own copy: the wrapper's pid runs the checked copy" ;;
  *) bad "own copy: the wrapper's pid runs the checked copy" "[$(/bin/ps -o command= -p "$WP" 2>/dev/null)]" ;;
esac
assert_eq "own copy: one private folder while the tool runs" 1 "$(tool_copies | grep -c .)"
sleep 0.5
kill -TERM "$WP"
wait "$WP"; rc=$?
assert_eq "own copy: exit status after TERM" 143 "$rc"
assert_eq "own copy: removed after TERM" "" "$(tool_copies)"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "own copy: a result that ends by itself" 0 "$rc"
assert_eq "own copy: started" yes "$(sig started)"
assert_eq "own copy: removed after it ended by itself" "" "$(tool_copies)"
assert_eq "own copy: the installed file is still there" "$(digest "$TOOL_BIN")" "$(digest "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0")"
# DROPBOX_FIX_TOOL_COPY_DIR naming a folder the tool does not run from removes nothing.
mkdir "$HOME/.local/share/mac-dropbox/tool.other1"
: > "$HOME/.local/share/mac-dropbox/tool.other1/dropbox-run"
OUT="$(DROPBOX_FIX_TOOL_COPY_DIR="$HOME/.local/share/mac-dropbox/tool.other1" /bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"
[ -f "$HOME/.local/share/mac-dropbox/tool.other1/dropbox-run" ] && ok "own copy: a folder the tool does not run from is left alone" || bad "own copy: a folder the tool does not run from is left alone" "removed"
teardown

# spec-example: dropbox-local-files / a signal before the tool is started starts nothing
# The installed "tool" is a script that records that it ran, pinned by its own SHA-256.
# A DEBUG trap set through BASH_ENV sends TERM to the wrapper right before one command of
# run_tool: its first, and the exec itself. The script is run as it is.
for at in 'cleanup keep-copy' 'DROPBOX_FIX_TOOL_COPY_DIR="$TOOL_COPY_DIR" exec '; do
  case "$at" in cleanup*) label="TERM at the start of run_tool" ;; *) label="TERM right before the exec" ;; esac
  setup
  plugin_copy
  cat > "$T/recording-tool" <<'EOF'
#!/bin/bash
echo started >> "$STUB_STATE/tool_started"
exit 0
EOF
  printf 'version=1.0.0\nsha256=%s\n' "$(digest "$T/recording-tool")" > "$T/plugin/data/dropbox-run.pin"
  mkdir -p "$HOME/.local/share/mac-dropbox/bin"
  cp "$T/recording-tool" "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
  cat > "$T/hook.sh" <<'EOF'
set -T
hook_at() {
  case "$0" in */dropbox-fix.sh) ;; *) return 0 ;; esac
  [ -e "$STUB_STATE/hooked" ] && return 0
  case "$1" in
    "$HOOK_AT"*) : > "$STUB_STATE/hooked"; kill -TERM $$ ;;
  esac
  return 0
}
trap 'hook_at "$BASH_COMMAND"' DEBUG
EOF
  t0=$SECONDS
  env -u DROPBOX_FIX_TOOL BASH_ENV="$T/hook.sh" HOOK_AT="$at" /bin/bash "$PSCRIPT" terminal-cancel abcd1234 >/dev/null 2>&1; rc=$?
  [ $((SECONDS - t0)) -le 5 ] && ok "$label: ends at once" || bad "$label: ends at once" "took $((SECONDS - t0))s"
  [ -e "$STUB_STATE/hooked" ] && ok "$label: the signal was sent at that point" || bad "$label: the signal was sent at that point" "the hook never ran"
  assert_eq "$label: exit status" 143 "$rc"
  assert_eq "$label: the tool was not started" "" "$(cat "$STUB_STATE/tool_started" 2>/dev/null)"
  assert_eq "$label: the private copy is removed" "" "$(tool_copies)"
  # Without the signal the same fixture does start the tool, so the checks above mean something.
  OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-cancel abcd1234 2>/dev/null)"; rc=$?
  assert_eq "$label: without the signal the tool is started" started "$(cat "$STUB_STATE/tool_started" 2>/dev/null)"
  teardown
done

# spec-example: dropbox-local-files / a signal that is waiting outranks a held lock
# (round 2, item 3). launch is started with TERM blocked and already pending.
setup
mkfile a.pdf 1000 dataless
hold_lock "held0001 123"
perl -MPOSIX -e 'my $s = POSIX::SigSet->new(SIGTERM); sigprocmask(SIG_BLOCK, $s) or die; kill "TERM", $$; exec @ARGV or die' \
  "$DROPBOX_FIX_TOOL" launch --script "$SCRIPT" --iopolicy "$REPO_ROOT/plugin/scripts/iopolicy.js" --pause 0 --osa-wait 5 -- "$DBX" >/dev/null 2>"$T/stderr"; rc=$?
assert_eq "pending signal and a held lock: exit status" 143 "$rc"
assert_eq "pending signal and a held lock: no Terminal call" 0 "$(terminal_calls)"
assert_eq "pending signal and a held lock: only the lock" "lock" "$(ls -A "$(runs_dir)")"
stop_lock
teardown

# spec-example: dropbox-local-files / an entry that is not the run's keeps the whole run
# (round 2, items 5 and 6). terminal-cancel: the run stays cancelled and can be found.
setup
mkrun
: > "$RUN/path"
: > "$RUN/someone-elses"
OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>"$T/stderr")"; rc=$?
assert_eq  "cancel, foreign entry: exit status" 0 "$rc"
assert_eq  "cancel, foreign entry: cancelled" yes "$(sig cancelled)"
assert_has "cancel, foreign entry: says nothing was removed" "nothing of the run was removed" "$(cat "$T/stderr")"
assert_eq  "cancel, foreign entry: claim kept" cancel "$(readlink "$RUN/claim" 2>/dev/null)"
[ -f "$RUN/mac-dropbox-run" ] && ok "cancel, foreign entry: marker kept" || bad "cancel, foreign entry: marker kept" "removed"
[ -f "$RUN/path" ] && ok "cancel, foreign entry: the run's own file kept" || bad "cancel, foreign entry: the run's own file kept" "removed"
[ -f "$RUN/someone-elses" ] && ok "cancel, foreign entry: the other file kept" || bad "cancel, foreign entry: the other file kept" "removed"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq  "cancel, foreign entry: the run is still found" 0 "$rc"
assert_eq  "cancel, foreign entry: and reported as cancelled" yes "$(sig cancelled)"
# A runner that Terminal starts later does nothing.
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq  "cancel, foreign entry: a late runner exit status" 0 "$rc"
[ -e "$RUN/pid" ] && bad "cancel, foreign entry: a late runner writes nothing" "pid written" || ok "cancel, foreign entry: a late runner writes nothing"
teardown

# spec-example: dropbox-local-files / a result whose run cannot be removed can be read again
# terminal-result: the result is printed, the run stays whole and can be read again.
setup
mkrun
ln -s runner "$RUN/claim"
echo 0 > "$RUN/exit_code"
echo downloaded=1 > "$RUN/output"
echo "pass 1, file 1/1: a.pdf" > "$RUN/messages"
: > "$RUN/someone-elses"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>"$T/stderr")"; rc=$?
assert_eq  "result, foreign entry: exit status" 0 "$rc"
assert_eq  "result, foreign entry: finished" yes "$(sig finished)"
assert_has "result, foreign entry: says nothing was removed" "nothing of the run was removed" "$(cat "$T/stderr")"
assert_eq  "result, foreign entry: claim kept" runner "$(readlink "$RUN/claim" 2>/dev/null)"
assert_eq  "result, foreign entry: every entry kept" "claim exit_code mac-dropbox-run messages output someone-elses" "$(ls -A "$RUN" | tr '\n' ' ' | sed 's/ $//')"
OUT2="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq  "result, foreign entry: read again, exit status" 0 "$rc"
assert_eq  "result, foreign entry: read again, the same result" "$OUT" "$OUT2"
teardown

# spec-example: dropbox-local-files / a marker that cannot be removed keeps the claim
# (round 2, item 5).
setup
mkrun
: > "$RUN/path"
chflags uchg "$RUN/mac-dropbox-run"
OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>/dev/null)"; rc=$?
assert_eq "cancel, marker locked: exit status" 0 "$rc"
assert_eq "cancel, marker locked: cancelled" yes "$(sig cancelled)"
assert_eq "cancel, marker locked: claim kept" cancel "$(readlink "$RUN/claim" 2>/dev/null)"
[ -f "$RUN/path" ] && ok "cancel, marker locked: nothing removed" || bad "cancel, marker locked: nothing removed" "path removed"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_eq "cancel, marker locked: a late runner does not claim it" cancel "$(readlink "$RUN/claim" 2>/dev/null)"
[ -e "$RUN/pid" ] && bad "cancel, marker locked: a late runner writes nothing" "pid written" || ok "cancel, marker locked: a late runner writes nothing"
chflags nouchg "$RUN/mac-dropbox-run"
teardown

# spec-example: dropbox-local-files / a link where a file of the run belongs is not removed
# (round 2, item 5).
setup
mkrun
ln -s runner "$RUN/claim"
echo 0 > "$RUN/exit_code"
echo downloaded=1 > "$RUN/output"
echo kept > "$T/elsewhere"
ln -s "$T/elsewhere" "$RUN/path"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "result, linked file: exit status" 0 "$rc"
assert_eq "result, linked file: finished" yes "$(sig finished)"
[ -L "$RUN/path" ] && ok "result, linked file: the link is left" || bad "result, linked file: the link is left" "removed"
[ -f "$RUN/mac-dropbox-run" ] && [ -f "$RUN/exit_code" ] && ok "result, linked file: the run is kept whole" || bad "result, linked file: the run is kept whole" "$(ls -A "$RUN")"
teardown

# spec-example: dropbox-local-files / an exit status of any length is reported
# (round 2, item 12)
setup
mkrun
ln -s runner "$RUN/claim"
echo 123456 > "$RUN/exit_code"
echo downloaded=0 > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "long exit status: exit status" 0 "$rc"
assert_eq "long exit status: reported as written" 123456 "$(sig exit_code)"
teardown
setup
mkrun
ln -s runner "$RUN/claim"
printf '%0100d\n' 7 > "$RUN/exit_code"
echo downloaded=0 > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "100-digit exit status: exit status" 0 "$rc"
assert_eq "100-digit exit status: reported as written" "$(printf '%0100d' 7)" "$(sig exit_code)"
teardown
# A pid file that is not a pid is not taken for a runner that ended.
setup
mkrun
ln -s runner "$RUN/claim"
echo 99999999999 > "$RUN/pid"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"
assert_eq "pid out of range: not reported as interrupted" "" "$(sig interrupted)"
assert_eq "pid out of range: finished" no "$(sig finished)"
teardown

# spec-example: dropbox-local-files / a large result is printed byte for byte
# (round 2, item 16)
setup
mkrun
ln -s runner "$RUN/claim"
echo 2 > "$RUN/exit_code"
{ printf 'downloaded=0\nstill_online_only=1\n'; /usr/bin/head -c 3000000 /dev/zero | tr '\0' 'x'; printf 'stopped=timeouts'; } > "$RUN/output"
{ /usr/bin/head -c 2000000 /dev/zero | tr '\0' 'm'; printf '\n'; } > "$RUN/messages"
{ printf 'started=yes\nfinished=yes\nexit_code=2\n--- download output ---\n'; cat "$RUN/output"; printf '\n--- download messages ---\n'; cat "$RUN/messages"; } > "$T/want"
/bin/bash "$SCRIPT" terminal-result test0001 > "$T/got" 2>/dev/null; rc=$?
assert_eq "large result: exit status" 0 "$rc"
cmp -s "$T/want" "$T/got" && ok "large result: byte for byte, a stop line that starts no line is not one" || bad "large result: byte for byte" "differs ($(wc -c < "$T/got" | tr -d ' ') bytes, want $(wc -c < "$T/want" | tr -d ' '))"
[ -e "$RUN" ] && bad "large result: run removed" "still there" || ok "large result: run removed"
teardown

# spec-example: dropbox-local-files / a umask that takes the owner's bits away
# (round 2, item 7)
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$( umask 0700; /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
ID="$(run_id_of)"
RUN="$(runs_dir)/$ID"
assert_eq "umask 0700: exit status" 0 "$rc"
for d in "$HOME/.local" "$HOME/.local/state" "$HOME/.local/state/mac-dropbox" "$(runs_dir)" "$RUN"; do
  assert_eq "umask 0700: ${d#"$HOME"/} is 700" 700 "$(mode_of "$d")"
done
( umask 0700; cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
assert_eq "umask 0700: the lock is 600" 600 "$(mode_of "$(runs_dir)/lock")"
assert_eq "umask 0700: the output is 600" 600 "$(mode_of "$RUN/output")"
assert_eq "umask 0700: the messages are 600" 600 "$(mode_of "$RUN/messages")"
OUT="$( umask 0700; /bin/bash "$SCRIPT" terminal-result "$ID" 2>/dev/null)"; rc=$?
assert_eq  "umask 0700: the result is read back" 0 "$rc"
assert_eq  "umask 0700: exit_code" 0 "$(sig exit_code)"
assert_has "umask 0700: the output is read back" "downloaded=1" "$OUT"
assert_has "umask 0700: the messages are read back" "pass 1, file 1/1" "$OUT"
chmod -R u+rwx "$HOME/.local" 2>/dev/null
teardown
# A lock made under umask 0200 can be opened again.
setup
mkfile a.pdf 1000 dataless
OUT="$( umask 0200; /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq "umask 0200: first launch" 0 "$rc"
assert_eq "umask 0200: the lock is 600" 600 "$(mode_of "$(runs_dir)/lock")"
OUT="$( umask 0200; /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq "umask 0200: the lock opens again for a second launch" 0 "$rc"
chmod -R u+rwx "$HOME/.local" 2>/dev/null
teardown

# install-tool (round 2, items 8 and 9).
install_fixture() {
  plugin_copy
  printf 'good' > "$T/good"
  printf 'version=1.0.0\nsha256=%s\n' "$(digest "$T/good")" > "$T/plugin/data/dropbox-run.pin"
  BIN="$HOME/.local/share/mac-dropbox/bin"
}

# spec-example: dropbox-local-files / install-tool leaves one regular file and no download
setup
install_fixture
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; *) shift ;; esac; done
printf 'good' > "$out"
EOF
chmod +x "$T/bin/curl"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" install-tool 2>/dev/null)"; rc=$?
assert_eq "install: exit status" 0 "$rc"
assert_eq "install: prints the path" "installed=$BIN/dropbox-run-1.0.0" "$OUT"
[ -f "$BIN/dropbox-run-1.0.0" ] && [ ! -L "$BIN/dropbox-run-1.0.0" ] && ok "install: the destination is a regular file" || bad "install: the destination is a regular file" "$(ls -la "$BIN")"
assert_eq "install: content is the download" good "$(cat "$BIN/dropbox-run-1.0.0" 2>/dev/null)"
assert_eq "install: no download left beside it" "dropbox-run-1.0.0" "$(ls -A "$BIN")"
# Installing again over the installed file replaces it.
printf 'old' > "$BIN/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" install-tool 2>/dev/null)"; rc=$?
assert_eq "install over a file: exit status" 0 "$rc"
assert_eq "install over a file: content replaced" good "$(cat "$BIN/dropbox-run-1.0.0" 2>/dev/null)"
assert_eq "install over a file: no download left beside it" "dropbox-run-1.0.0" "$(ls -A "$BIN")"
teardown

# spec-example: dropbox-local-files / a folder that appears at the destination after the check
# (round 2, item 8). A DEBUG trap set through BASH_ENV makes the folder right before the
# download is made executable, which is after the check of the destination.
setup
install_fixture
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; *) shift ;; esac; done
printf 'good' > "$out"
EOF
chmod +x "$T/bin/curl"
cat > "$T/hook.sh" <<'EOF'
set -T
hook_at() {
  case "$0" in */dropbox-fix.sh) ;; *) return 0 ;; esac
  [ -e "$STUB_STATE/hooked" ] && return 0
  case "$1" in
    "/bin/chmod 755 "*) : > "$STUB_STATE/hooked"; /bin/mkdir "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0" ;;
  esac
  return 0
}
trap 'hook_at "$BASH_COMMAND"' DEBUG
EOF
OUT="$(env -u DROPBOX_FIX_TOOL BASH_ENV="$T/hook.sh" /bin/bash "$PSCRIPT" install-tool 2>"$T/stderr")"; rc=$?
[ -e "$STUB_STATE/hooked" ] && ok "folder after the check: the folder was made after the check" || bad "folder after the check: the folder was made after the check" "the hook never ran"
assert_eq  "folder after the check: exit status" 1 "$rc"
assert_eq  "folder after the check: no installed= line" "" "$OUT"
assert_has "folder after the check: says so" "could not install" "$(cat "$T/stderr")"
assert_eq  "folder after the check: the folder stays empty" "" "$(ls -A "$BIN/dropbox-run-1.0.0" 2>/dev/null)"
assert_eq  "folder after the check: no download left beside it" "dropbox-run-1.0.0" "$(ls -A "$BIN")"
teardown

# spec-example: dropbox-local-files / install-tool interrupted during the download
# (round 2, item 9; round 3). curl does not end by itself: it runs in the background and is
# waited for, so the trap runs at once, stops it and removes the download.
setup
install_fixture
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; --max-time) echo "$2" > "$STUB_STATE/curl_max_time"; shift 2 ;; *) shift ;; esac; done
printf 'go' > "$out"
echo "$out" > "$STUB_STATE/curl_out"
echo $$ > "$STUB_STATE/curl_pid"
exec /bin/sleep 60
EOF
chmod +x "$T/bin/curl"
env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" install-tool >"$T/stdout" 2>/dev/null &
IP=$!
n=0; while [ ! -s "$STUB_STATE/curl_pid" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
[ -f "$(cat "$STUB_STATE/curl_out" 2>/dev/null)" ] && ok "install interrupted: the download was in the bin folder" || bad "install interrupted: the download was in the bin folder" "[$(cat "$STUB_STATE/curl_out" 2>/dev/null)]"
assert_eq "install interrupted: curl is given a time limit" 300 "$(cat "$STUB_STATE/curl_max_time" 2>/dev/null)"
t0=$SECONDS
kill -TERM "$IP"
wait "$IP"; rc=$?
assert_eq "install interrupted: exit status" 143 "$rc"
[ $((SECONDS - t0)) -le 3 ] && ok "install interrupted: ends at once" || bad "install interrupted: ends at once" "took $((SECONDS - t0))s"
assert_eq "install interrupted: nothing printed" "" "$(cat "$T/stdout")"
assert_eq "install interrupted: nothing left in the bin folder" "" "$(ls -A "$BIN")"
sleep 0.3
CP="$(cat "$STUB_STATE/curl_pid" 2>/dev/null)"
if [ -n "$CP" ] && kill -0 "$CP" 2>/dev/null; then bad "install interrupted: curl was stopped" "pid $CP alive"; kill -9 "$CP"
else ok "install interrupted: curl was stopped"; fi
teardown

# The script itself: install_tool has no mv, and run_tool replaces the shell with the tool.
body_of() { sed -n "/^$1() {/,/^}/p" "$SCRIPT"; }
assert_eq "install_tool: no mv" "" "$(body_of install_tool | grep -v '^ *#' | grep -E '(^|[^a-z_])mv ')"
# run_tool starts the tool with exec and starts nothing in the background.
assert_eq "run_tool: nothing is started in the background" "" "$(body_of run_tool | grep -v '^ *#' | grep '&$')"
assert_eq "run_tool: the tool is started with exec, with and without a private copy" 2 "$(body_of run_tool | grep -v '^ *#' | grep -c 'exec "\$TOOL" "\$@"')"

# spec-example: dropbox-local-files / a pause cut short is exit 1
# (round 2, item 10)
# Before the first read: no record, so the runner's download waits the whole pause.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=20 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
t0=$SECONDS
( cd / && exec "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1 &
RP=$!
n=0; while ! grep -q 'pausing 20s since the last read of an earlier run' "$RUN/messages" 2>/dev/null && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
sleep 0.5
kill -TERM "$RP"
wait "$RP"
[ $((SECONDS - t0)) -le 15 ] && ok "pause cut short, first read: the runner ends at once" || bad "pause cut short, first read: the runner ends at once" "took $((SECONDS - t0))s"
assert_eq  "pause cut short, first read: exit_code" 1 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "pause cut short, first read: says so" "the pause was cut short" "$(cat "$RUN/messages" 2>/dev/null)"
assert_eq  "pause cut short, first read: no read" 0 "$(reads)"
assert_eq  "pause cut short, first read: no summary" "" "$(cat "$RUN/output" 2>/dev/null)"
teardown

# Between two files: a done record of this boot from long ago, so the first read does not wait.
setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=20 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
printf 'mac-dropbox-pace 1 %s 1 done\n' "$(sysctl -n kern.bootsessionuuid)" > "$(runs_dir)/last-read"
t0=$SECONDS
( cd / && exec "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1 &
RP=$!
n=0; while ! grep -qx '  pausing 20s' "$RUN/messages" 2>/dev/null && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
sleep 0.5
kill -TERM "$RP"
wait "$RP"
[ $((SECONDS - t0)) -le 15 ] && ok "pause cut short, between files: the runner ends at once" || bad "pause cut short, between files: the runner ends at once" "took $((SECONDS - t0))s"
assert_eq    "pause cut short, between files: exit_code" 1 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has   "pause cut short, between files: says so" "the pause was cut short" "$(cat "$RUN/messages" 2>/dev/null)"
assert_lacks "pause cut short, between files: the first read did not wait" "since the last read" "$(cat "$RUN/messages" 2>/dev/null)"
assert_eq    "pause cut short, between files: one read" 1 "$(reads)"
assert_eq    "pause cut short, between files: the second file was not read" 0 "$(reads b.pdf)"
teardown

# A download run directly: TERM to the shell alone is handled when the sleep ends, as a
# pause cut short.
setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
DROPBOX_FIX_PAUSE=3 /bin/bash "$SCRIPT" download "$DBX" >"$T/stdout" 2>"$T/stderr" &
DP=$!
n=0; while ! grep -qx '  pausing 3s' "$T/stderr" 2>/dev/null && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
sleep 0.5
kill -TERM "$DP"
wait "$DP"; rc=$?
assert_eq  "pause cut short, direct download: exit status" 1 "$rc"
assert_has "pause cut short, direct download: says so" "the pause was cut short" "$(cat "$T/stderr")"
assert_eq  "pause cut short, direct download: one read" 1 "$(reads)"
assert_eq  "pause cut short, direct download: no summary" "" "$(cat "$T/stdout")"
assert_no_reads_left "pause cut short, direct download"
teardown
# Outside a pause a signal is still 128 plus its number.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
echo a.pdf > "$STUB_STATE/hang"
/bin/bash "$SCRIPT" download "$DBX" >/dev/null 2>&1 &
DP=$!
n=0; while [ ! -s "$STUB_STATE/hang_pids" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
kill -TERM "$DP"
wait "$DP"; rc=$?
assert_eq "signal during a read: exit status" 143 "$rc"
assert_no_reads_left "signal during a read"
teardown

# spec-example: dropbox-local-files / a paced download with a pause of 0 still asks
# (round 2, item 10). The tool is a script that records how it is called.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
cat > "$T/fake-tool" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB_STATE/tool_calls"
case "$1 $2" in "pace wait") echo 0 ;; esac
exit 0
EOF
chmod +x "$T/fake-tool"
mkdir -p "$T/rundir"
OUT="$(DROPBOX_FIX_RUN_DIR="$T/rundir" DROPBOX_FIX_TOOL="$T/fake-tool" DROPBOX_FIX_PAUSE=0 /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr")"; rc=$?
assert_eq    "paced, pause 0: exit status" 0 "$rc"
assert_eq    "paced, pause 0: downloaded" 1 "$(sig downloaded)"
assert_eq    "paced, pause 0: pace wait 0 asked once" 1 "$(grep -cx 'pace wait 0' "$STUB_STATE/tool_calls" 2>/dev/null)"
assert_eq    "paced, pause 0: asked before the first mark" "pace wait 0" "$(head -1 "$STUB_STATE/tool_calls" 2>/dev/null)"
assert_lacks "paced, pause 0: nothing waited" "pausing" "$(cat "$T/stderr")"
teardown

# spec-example: dropbox-local-files / an interrupted scan leaves no process behind
# (round 2, item 13)
setup
mkfile a.pdf 1000 dataless
cat > "$T/bin/find" <<'EOF'
#!/bin/bash
echo $$ > "$STUB_STATE/find_pid"
exec /bin/sleep 60
EOF
chmod +x "$T/bin/find"
t0=$SECONDS
/bin/bash "$SCRIPT" download-via-terminal "$DBX" >"$T/stdout" 2>"$T/stderr" &
LP=$!
n=0; while [ ! -s "$STUB_STATE/find_pid" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
FP="$(cat "$STUB_STATE/find_pid" 2>/dev/null)"
[ -n "$FP" ] && kill -0 "$FP" 2>/dev/null && ok "interrupted scan: the scan's find was running" || bad "interrupted scan: the scan's find was running" "pid [$FP]"
kill -TERM "$LP"
wait "$LP"; rc=$?
took=$((SECONDS - t0))
assert_eq "interrupted scan: exit status" 143 "$rc"
[ "$took" -le 10 ] && ok "interrupted scan: ends within 10 seconds ($took)" || bad "interrupted scan: ends within 10 seconds" "took $took"
if [ -n "$FP" ] && kill -0 "$FP" 2>/dev/null; then bad "interrupted scan: no find left running" "pid $FP alive"; kill -9 "$FP"
else ok "interrupted scan: no find left running"; fi
assert_eq "interrupted scan: no Terminal call" 0 "$(terminal_calls)"
assert_eq "interrupted scan: no run left" "" "$(runs_left)"
assert_eq "interrupted scan: nothing printed" "" "$(cat "$T/stdout")"
assert_has "interrupted scan: says the run was removed" "interrupted; the run was removed" "$(cat "$T/stderr")"
teardown

# --- pace, run as the tool is run (round 2, items 14 and 17) ---
pace_fixture() {
  mkdir -p "$(runs_dir)/abcd1234"
  chmod 700 "$HOME/.local" "$HOME/.local/state" "$HOME/.local/state/mac-dropbox" "$(runs_dir)" "$(runs_dir)/abcd1234"
  PACE_RUN="$(runs_dir)/abcd1234"
  BOOT="$(sysctl -n kern.bootsessionuuid)"
}
pace() { DROPBOX_FIX_RUN_DIR="$PACE_RUN" "$DROPBOX_FIX_TOOL" pace "$@"; }

# spec-example: dropbox-local-files / the tool answers the whole pause for a record it cannot trust
setup
pace_fixture
assert_eq "pace wait: no record" 30 "$(pace wait 30)"
printf 'mac-dropbox-pace 1 %s 1 done\n' "$BOOT" > "$(runs_dir)/last-read"
assert_eq "pace wait: a done record of this boot from long ago" 0 "$(pace wait 30)"
printf 'mac-dropbox-pace 1 00000000-0000-0000-0000-000000000000 1 done\n' > "$(runs_dir)/last-read"
assert_eq "pace wait: a record of another boot" 30 "$(pace wait 30)"
printf 'mac-dropbox-pace 1 %s 1 done\nmac-dropbox-pace 1 %s 1 done\n' "$BOOT" "$BOOT" > "$(runs_dir)/last-read"
assert_eq "pace wait: a record with a second line" 30 "$(pace wait 30)"
printf 'mac-dropbox-pace 1 %s 1 done' "$BOOT" > "$(runs_dir)/last-read"
assert_eq "pace wait: a record without its newline" 30 "$(pace wait 30)"
printf 'mac-dropbox-pace 1 %s 1 pending\n' "$BOOT" > "$(runs_dir)/last-read"
assert_eq "pace wait: a pending record" 30 "$(pace wait 30)"
rm -f "$(runs_dir)/last-read"
mkdir "$(runs_dir)/last-read"
assert_eq "pace wait: a folder in place of the record" 30 "$(pace wait 30)"
assert_eq "pace wait: the folder is left alone" "" "$(ls -A "$(runs_dir)/last-read")"
rmdir "$(runs_dir)/last-read"
assert_eq "pace wait: a pause of 0" 0 "$(pace wait 0)"
# Outside a run folder that meets the contract the answer is the whole pause, with a
# record that gives 0 as long as the folder meets it.
printf 'mac-dropbox-pace 1 %s 1 done\n' "$BOOT" > "$(runs_dir)/last-read"
assert_eq "pace wait: the record gives 0 while the run folder meets the contract" 0 "$(pace wait 30)"
chmod 755 "$PACE_RUN"
assert_eq "pace wait: a run folder outside the contract" 30 "$(pace wait 30)"
teardown

# spec-example: dropbox-local-files / a FIFO in place of the record is removed, a folder is not
setup
pace_fixture
mkfifo "$(runs_dir)/last-read"
ERR="$(pace mark done 2>&1 >/dev/null)"; rc=$?
assert_eq  "pace mark, FIFO record: exit status" 0 "$rc"
assert_has "pace mark, FIFO record: the next run waits the full pause" "the next run will wait the full pause" "$ERR"
[ -e "$(runs_dir)/last-read" ] || [ -L "$(runs_dir)/last-read" ] && bad "pace mark, FIFO record: removed" "still there" || ok "pace mark, FIFO record: removed"
assert_eq  "pace mark, FIFO record: the next wait is the whole pause" 30 "$(pace wait 30)"
pace mark done 2>/dev/null; rc=$?
assert_eq  "pace mark, FIFO record: the next mark is written" 0 "$rc"
rec=""; [ -f "$(runs_dir)/last-read" ] && rec="$(cat "$(runs_dir)/last-read")"
case "$rec" in "mac-dropbox-pace 1 $BOOT "*" done") ok "pace mark, FIFO record: a record again" ;; *) bad "pace mark, FIFO record: a record again" "[$rec]" ;; esac
rm -f "$(runs_dir)/last-read"
mkdir "$(runs_dir)/last-read"
ERR="$(pace mark done 2>&1 >/dev/null)"; rc=$?
assert_eq  "pace mark, folder record: exit status" 1 "$rc"
assert_has "pace mark, folder record: says so" "could not be recorded nor the old record" "$ERR"
[ -d "$(runs_dir)/last-read" ] && ok "pace mark, folder record: the folder is left" || bad "pace mark, folder record: the folder is left" "gone"
teardown

# spec-example: dropbox-local-files / a closed window during a pause is exit 1
# Closing the Terminal window sends HUP to the runner, which passes it on to the download.
# Before the first read (no record, the whole pause), then between two files.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=20 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
t0=$SECONDS
( cd / && exec "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1 &
RP=$!
n=0; while ! grep -q 'pausing 20s since the last read of an earlier run' "$RUN/messages" 2>/dev/null && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
sleep 0.5
kill -HUP "$RP"
wait "$RP"
[ $((SECONDS - t0)) -le 15 ] && ok "HUP during the pause, first read: the runner ends at once" || bad "HUP during the pause, first read: the runner ends at once" "took $((SECONDS - t0))s"
assert_eq  "HUP during the pause, first read: exit_code" 1 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "HUP during the pause, first read: says so" "the pause was cut short" "$(cat "$RUN/messages" 2>/dev/null)"
assert_eq  "HUP during the pause, first read: no read" 0 "$(reads)"
[ -e "$RUN/work" ] && bad "HUP during the pause, first read: the work folder is removed" "still there" || ok "HUP during the pause, first read: the work folder is removed"
teardown

setup
mkfile a.pdf 1000 dataless
mkfile b.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(DROPBOX_FIX_PAUSE=20 /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
printf 'mac-dropbox-pace 1 %s 1 done\n' "$(sysctl -n kern.bootsessionuuid)" > "$(runs_dir)/last-read"
( cd / && exec "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1 &
RP=$!
n=0; while ! grep -qx '  pausing 20s' "$RUN/messages" 2>/dev/null && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
sleep 0.5
kill -HUP "$RP"
wait "$RP"
assert_eq  "HUP during the pause, between files: exit_code" 1 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "HUP during the pause, between files: says so" "the pause was cut short" "$(cat "$RUN/messages" 2>/dev/null)"
assert_eq  "HUP during the pause, between files: one read" 1 "$(reads)"
teardown

# Outside a pause HUP is still 128 plus its number, and the cleanup runs.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
echo a.pdf > "$STUB_STATE/hang"
/bin/bash "$SCRIPT" download "$DBX" >/dev/null 2>"$T/stderr" &
DP=$!
n=0; while [ ! -s "$STUB_STATE/hang_pids" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
kill -HUP "$DP"
wait "$DP"; rc=$?
assert_eq    "HUP during a read: exit status" 129 "$rc"
assert_lacks "HUP during a read: not a pause cut short" "the pause was cut short" "$(cat "$T/stderr")"
assert_no_reads_left "HUP during a read"
teardown

# --- verify round 3 of #36 ---

# spec-example: dropbox-local-files / an osascript on PATH is not the one that asks Terminal
# DROPBOX_FIX_OSASCRIPT is not set and PATH holds the recording stub. So that the real
# /usr/bin/osascript never reaches Terminal, the launch runs under a sandbox profile that
# forbids starting exactly that file: the hand-off fails, and the stub must not have run.
setup
mkfile a.pdf 1000 dataless
if /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny process-exec (literal "/usr/bin/osascript"))' /usr/bin/true 2>/dev/null; then
  OUT="$(env -u DROPBOX_FIX_OSASCRIPT /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny process-exec (literal "/usr/bin/osascript"))' \
    /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
  assert_eq  "osascript by full path: the stub on PATH was not run" 0 "$(terminal_calls)"
  assert_eq  "osascript by full path: exit status" 6 "$rc"
  assert_has "osascript by full path: Terminal was not asked" "Terminal was not asked" "$(cat "$T/stderr")"
  assert_eq  "osascript by full path: no run_id" "" "$(run_id_of)"
  assert_eq  "osascript by full path: no run left" "" "$(runs_left)"
  # A value that is not an absolute path is not used either.
  OUT="$(DROPBOX_FIX_OSASCRIPT=osascript /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny process-exec (literal "/usr/bin/osascript"))' \
    /bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
  assert_eq  "osascript by full path: a relative DROPBOX_FIX_OSASCRIPT is not used" 0 "$(terminal_calls)"
  assert_eq  "osascript by full path: a relative value, exit status" 6 "$rc"
else
  ok "osascript by full path: skipped (sandbox-exec cannot be used here)"
fi
teardown

# spec-example: dropbox-local-files / the result is removed last
# A work folder that can be listed but not changed passes the look and fails the removal:
# the result, the claim and the marker stay, and the result can be read again.
finished_run() {
  mkrun
  ln -s runner "$RUN/claim"
  echo 2 > "$RUN/exit_code"
  printf 'downloaded=0\nstill_online_only=1\nonline_only_file=b.pdf\n' > "$RUN/output"
  echo "pass 1, file 1/1: b.pdf" > "$RUN/messages"
}
setup
finished_run
: > "$RUN/path"
mkdir "$RUN/work"
: > "$RUN/work/todo"
chmod 500 "$RUN/work"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>"$T/stderr")"; rc=$?
assert_eq  "result, work folder cannot be emptied: exit status" 0 "$rc"
assert_eq  "result, work folder cannot be emptied: exit_code" 2 "$(sig exit_code)"
assert_has "result, work folder cannot be emptied: says the result is kept" "its result, claim and marker are kept" "$(cat "$T/stderr")"
assert_eq  "result, work folder cannot be emptied: what is left" "claim exit_code mac-dropbox-run messages output work" "$(ls -A "$RUN" | tr '\n' ' ' | sed 's/ $//')"
OUT2="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq  "result, work folder cannot be emptied: read again, exit status" 0 "$rc"
assert_eq  "result, work folder cannot be emptied: read again, the same result" "$OUT" "$OUT2"
chmod 700 "$RUN/work"
OUT3="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"
assert_eq  "result, work folder cannot be emptied: the same result once more" "$OUT" "$OUT3"
[ -e "$RUN" ] && bad "result, work folder cannot be emptied: removed once it can be" "still there" || ok "result, work folder cannot be emptied: removed once it can be"
teardown

# The same with a file of the run that an ACL entry forbids deleting.
setup
finished_run
: > "$RUN/path"
if chmod +a "everyone deny delete" "$RUN/path" 2>/dev/null; then
  OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
  assert_eq "result, a file that may not be deleted: exit status" 0 "$rc"
  assert_eq "result, a file that may not be deleted: what is left" "claim exit_code mac-dropbox-run messages output path" "$(ls -A "$RUN" | tr '\n' ' ' | sed 's/ $//')"
  OUT2="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"
  assert_eq "result, a file that may not be deleted: read again, the same result" "$OUT" "$OUT2"
  chmod -N "$RUN/path"
else
  ok "result, a file that may not be deleted: skipped (this volume does not take ACLs)"
fi
teardown

# spec-example: dropbox-local-files / a marker that cannot be unlinked keeps the claim
# The marker passes the look (no flag) and its unlink fails (an ACL entry): it is removed
# before the claim, so the claim is still there.
setup
mkrun
: > "$RUN/path"
if chmod +a "everyone deny delete" "$RUN/mac-dropbox-run" 2>/dev/null; then
  OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>"$T/stderr")"; rc=$?
  assert_eq  "cancel, marker unlink fails: exit status" 0 "$rc"
  assert_eq  "cancel, marker unlink fails: cancelled" yes "$(sig cancelled)"
  assert_eq  "cancel, marker unlink fails: claim kept" cancel "$(readlink "$RUN/claim" 2>/dev/null)"
  [ -f "$RUN/mac-dropbox-run" ] && ok "cancel, marker unlink fails: marker kept" || bad "cancel, marker unlink fails: marker kept" "removed"
  assert_has "cancel, marker unlink fails: says so" "the claim is kept" "$(cat "$T/stderr")"
  ( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1
  [ -e "$RUN/pid" ] && bad "cancel, marker unlink fails: a late runner writes nothing" "pid written" || ok "cancel, marker unlink fails: a late runner writes nothing"
  chmod -N "$RUN/mac-dropbox-run"
else
  ok "cancel, marker unlink fails: skipped (this volume does not take ACLs)"
fi
teardown

# spec-example: dropbox-local-files / a runs folder that forbids removal keeps the whole run
setup
finished_run
chflags uappnd "$(runs_dir)"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>"$T/stderr")"; rc=$?
assert_eq  "runs folder append-only: exit status" 0 "$rc"
assert_has "runs folder append-only: says nothing was removed" "nothing of the run was removed" "$(cat "$T/stderr")"
assert_eq  "runs folder append-only: every entry kept" "claim exit_code mac-dropbox-run messages output" "$(ls -A "$RUN" | tr '\n' ' ' | sed 's/ $//')"
OUT2="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq  "runs folder append-only: read again, exit status" 0 "$rc"
assert_eq  "runs folder append-only: read again, the same result" "$OUT" "$OUT2"
chflags nouappnd "$(runs_dir)"
teardown

# spec-example: dropbox-local-files / a finished run is read under the run lock
# A process holds flock on the run folder, as a result that is removing the run does, and
# removes the run as that result would. A second result must wait for it instead of
# reading; once the lock is free the run is gone, and it says so and prints no result.
# Its look at the exit status and the claim is under the same lock, so it never reports a
# half-removed run as unfinished.
setup
finished_run
rm -f "$T/locked"
perl -MFcntl=:flock -e 'open(my $d, "<", $ARGV[0]) or die; flock($d, LOCK_EX) or die;
  open(my $r, ">", $ARGV[1]); close($r); sleep 3;
  system("/bin/rm", "-rf", $ARGV[0]); sleep 1' "$RUN" "$T/locked" &
HP=$!
n=0; while [ ! -e "$T/locked" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
/bin/bash "$SCRIPT" terminal-result test0001 >"$T/stdout" 2>"$T/stderr" &
RP2=$!
sleep 1.5
assert_eq "result under the run lock: nothing printed while another holds the lock" "" "$(cat "$T/stdout")"
kill -0 "$RP2" 2>/dev/null && ok "result under the run lock: it waits" || bad "result under the run lock: it waits" "it has ended"
wait "$RP2"; rc=$?
wait "$HP" 2>/dev/null
assert_eq  "result under the run lock: exit status once the run is gone" 1 "$rc"
assert_eq  "result under the run lock: no result printed" "" "$(cat "$T/stdout")"
assert_has "result under the run lock: says the run was removed meanwhile" "removed by another result" "$(cat "$T/stderr")"
assert_lacks "result under the run lock: not reported as unfinished" "finished=no" "$(cat "$T/stdout")"
teardown
# Two results of one run at the same moment: each prints the whole result, or exits 1
# without output (never "not finished": the looks are under the run lock); one gets it.
setup
for round in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  rm -rf "$(runs_dir)/test0001"
  finished_run
  /bin/bash "$SCRIPT" terminal-result test0001 >"$T/out1" 2>/dev/null & P1=$!
  /bin/bash "$SCRIPT" terminal-result test0001 >"$T/out2" 2>/dev/null & P2=$!
  wait "$P1"; r1=$?
  wait "$P2"; r2=$?
  for k in 1 2; do
    eval "r=\$r$k"
    if [ "$r" -eq 0 ]; then
      grep -q '^pass 1, file 1/1: b.pdf$' "$T/out$k" && grep -q '^exit_code=2$' "$T/out$k" || { echo "round $round reader $k: exit 0 without the whole result" >> "$T/partial"; }
    else
      [ "$r" -eq 1 ] || echo "round $round reader $k: exit $r" >> "$T/partial"
      [ -s "$T/out$k" ] && echo "round $round reader $k: exit $r with output" >> "$T/partial"
    fi
  done
  grep -q '^finished=yes$' "$T/out1" "$T/out2" || echo "round $round: neither reader got the result" >> "$T/partial"
done
assert_eq "two results at once: each prints the whole result or exits 1 without output, and one gets it" "" "$(cat "$T/partial" 2>/dev/null)"
teardown

# spec-example: dropbox-local-files / a claimed run whose pid cannot be written is refused
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
ID="$(run_id_of)"
RUN="$(runs_dir)/$ID"
mkdir "$RUN/pid"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq  "runner, pid cannot be written: exit status" 8 "$rc"
assert_eq  "runner, pid cannot be written: exit_code published" 8 "$(cat "$RUN/exit_code" 2>/dev/null)"
assert_has "runner, pid cannot be written: reason" "could not record the runner's process id" "$(cat "$RUN/output" 2>/dev/null)"
assert_eq  "runner, pid cannot be written: no read" 0 "$(reads)"
OUT="$(/bin/bash "$SCRIPT" terminal-result "$ID" 2>/dev/null)"
assert_eq  "runner, pid cannot be written: reported as finished" yes "$(sig finished)"
assert_eq  "runner, pid cannot be written: with exit code 8" 8 "$(sig exit_code)"
teardown

# spec-example: dropbox-local-files / a scan that prints without end is stopped
# launch is given a script whose preflight prints for ever and starts a child that does too
# and that does not end when the pipe is closed.
setup
mkfile a.pdf 1000 dataless
cat > "$T/flood.sh" <<'EOF'
#!/bin/bash
case "${1:-}" in
  preflight)
    # The child ignores SIGPIPE: closing the pipe does not end it, only stopping the group does.
    # Neither of them prints anything before both pids are recorded.
    ( trap '' PIPE; while [ ! -s "$STUB_STATE/flood_pids" ]; do sleep 0.05; done
      while :; do echo "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" 2>/dev/null; done ) &
    echo "$$ $!" > "$STUB_STATE/flood_pids.tmp" && mv "$STUB_STATE/flood_pids.tmp" "$STUB_STATE/flood_pids"
    while :; do echo "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy"; done ;;
esac
EOF
t0=$SECONDS
"$DROPBOX_FIX_TOOL" launch --script "$T/flood.sh" --iopolicy "$REPO_ROOT/plugin/scripts/iopolicy.js" --pause 0 --osa-wait 5 -- "$DBX" >"$T/stdout" 2>"$T/stderr" &
LP=$!
n=0; while kill -0 "$LP" 2>/dev/null && [ "$n" -lt 150 ]; do sleep 0.1; n=$((n + 1)); done
if kill -0 "$LP" 2>/dev/null; then
  bad "flooding scan: launch ends within 15 seconds" "still running"
  kill -9 "$LP" 2>/dev/null
  wait "$LP" 2>/dev/null; rc=killed
else
  ok "flooding scan: launch ends within 15 seconds ($((SECONDS - t0)))"
  wait "$LP"; rc=$?
fi
assert_eq  "flooding scan: exit status" 1 "$rc"
assert_has "flooding scan: says so" "printed more than expected" "$(cat "$T/stderr")"
assert_eq  "flooding scan: nothing printed" "" "$(cat "$T/stdout")"
assert_eq  "flooding scan: no Terminal call" 0 "$(terminal_calls)"
assert_eq  "flooding scan: no run left" "" "$(runs_left)"
sleep 0.5
assert_eq  "flooding scan: the scan and its child were both recorded" 2 "$(wc -w < "$STUB_STATE/flood_pids" 2>/dev/null | tr -d ' ')"
alive=""
for p in $(cat "$STUB_STATE/flood_pids" 2>/dev/null); do kill -0 "$p" 2>/dev/null && { alive="$alive $p"; kill -9 "$p" 2>/dev/null; }; done
assert_eq  "flooding scan: neither the scan nor what it started is left" "" "$alive"
teardown

# spec-example: dropbox-local-files / an exit status of 5000 digits
setup
mkrun
ln -s runner "$RUN/claim"
printf '%05000d\n' 7 > "$RUN/exit_code"
echo downloaded=0 > "$RUN/output"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "5000-digit exit status: exit status" 0 "$rc"
assert_eq "5000-digit exit status: reported as written" "$(printf '%05000d' 7)" "$(sig exit_code)"
teardown
# A stop line with a value of several MB is unknown, and the rest is printed as it is.
setup
mkrun
ln -s runner "$RUN/claim"
echo 2 > "$RUN/exit_code"
{ printf 'stopped='; /usr/bin/head -c 3000000 /dev/zero | tr '\0' 'x'; printf '\ndownloaded=0\n'; } > "$RUN/output"
cp "$RUN/output" "$T/want_out"
/bin/bash "$SCRIPT" terminal-result test0001 > "$T/got" 2>/dev/null; rc=$?
assert_eq "long stop value: exit status" 0 "$rc"
assert_eq "long stop value: reported as unknown" "stopped=unknown" "$(sed -n 4p "$T/got")"
sed -n '6,7p' "$T/got" | cmp -s - "$T/want_out" && ok "long stop value: the output follows unchanged" || bad "long stop value: the output follows unchanged" "differs"
teardown

# spec-example: dropbox-local-files / the copy folder carries no inherited ACL
# The install folder has an ACL entry that new folders inherit. The installed "tool" is a
# script, pinned by its own SHA-256, that records the listing of the folder it runs from.
setup
plugin_copy
cat > "$T/recording-tool" <<'EOF'
#!/bin/bash
/bin/ls -lde "${0%/*}" > "$STUB_STATE/copy_listing"
/bin/ls -A "${0%/*}" > "$STUB_STATE/copy_content"
exit 0
EOF
printf 'version=1.0.0\nsha256=%s\n' "$(digest "$T/recording-tool")" > "$T/plugin/data/dropbox-run.pin"
mkdir -p "$HOME/.local/share/mac-dropbox/bin"
cp "$T/recording-tool" "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
if chmod +a "everyone allow add_file,delete_child,search,list,file_inherit,directory_inherit" "$HOME/.local/share/mac-dropbox" 2>/dev/null; then
  # The fixture does what it is meant to: a folder made there by hand inherits the entry.
  mkdir "$HOME/.local/share/mac-dropbox/probe"
  assert_has "copy folder ACL: a folder made in the install folder inherits the entry" "everyone" "$(/bin/ls -lde "$HOME/.local/share/mac-dropbox/probe")"
  rmdir "$HOME/.local/share/mac-dropbox/probe"
  OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-cancel abcd1234 2>/dev/null)"; rc=$?
  assert_eq    "copy folder ACL: the tool ran" 0 "$rc"
  case "$(sed -n 1p "$STUB_STATE/copy_listing" 2>/dev/null)" in
    "drwx------ "*|"drwx------@ "*) ok "copy folder ACL: mode 700 and no ACL mark" ;;
    *) bad "copy folder ACL: mode 700 and no ACL mark" "[$(sed -n 1p "$STUB_STATE/copy_listing" 2>/dev/null)]" ;;
  esac
  assert_eq    "copy folder ACL: no entry listed" 1 "$(grep -c . "$STUB_STATE/copy_listing" 2>/dev/null)"
  assert_eq    "copy folder ACL: the folder holds the copy and nothing else" "dropbox-run" "$(cat "$STUB_STATE/copy_content" 2>/dev/null)"
  chmod -N "$HOME/.local/share/mac-dropbox"
else
  ok "copy folder ACL: skipped (this volume does not take ACLs)"
fi
rm -rf "$HOME/.local/share/mac-dropbox"/tool.*
teardown

# spec-example: dropbox-local-files / the read of the installed file ends with the wrapper
# The installed path becomes a FIFO after the check that it is a regular file: a DEBUG trap
# set through BASH_ENV swaps it right before the read starts, in the subshell that runs it.
# The read then blocks. First the wrapper gets TERM; then it is left to its time limit.
fifo_swap_fixture() {
  plugin_copy
  install_pinned
  cat > "$T/hook.sh" <<'EOF'
set -T
hook_at() {
  case "$0" in */dropbox-fix.sh) ;; *) return 0 ;; esac
  [ -e "$STUB_STATE/hooked" ] && return 0
  case "$1" in
    "umask 077"*)
      case "${TOOL_COPY_DIR:-}" in */tool.*) ;; *) return 0 ;; esac
      : > "$STUB_STATE/hooked"
      /bin/rm -f "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
      /usr/bin/mkfifo "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0" ;;
  esac
  return 0
}
trap 'hook_at "$BASH_COMMAND"' DEBUG
EOF
}
readers_left() { pids_of -f "head -c .* $HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"; }
# Whether one runs; false also when the lookup failed.
reader_runs() { LC_ALL=C /usr/bin/pgrep -f "head -c .* $HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0" >/dev/null; }
setup
fifo_swap_fixture
mkfile a.pdf 1000 dataless
env -u DROPBOX_FIX_TOOL BASH_ENV="$T/hook.sh" /bin/bash "$PSCRIPT" download-via-terminal "$DBX" >/dev/null 2>&1 &
WP=$!
n=0; while ! reader_runs && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
[ -e "$STUB_STATE/hooked" ] && reader_runs && ok "blocked read, TERM: the read is blocked on the FIFO" || bad "blocked read, TERM: the read is blocked on the FIFO" "hooked=$([ -e "$STUB_STATE/hooked" ] && echo yes || echo no) readers=[$(readers_left)]"
t0=$SECONDS
kill -TERM "$WP"
wait "$WP"; rc=$?
assert_eq "blocked read, TERM: exit status" 143 "$rc"
[ $((SECONDS - t0)) -le 3 ] && ok "blocked read, TERM: the wrapper ends at once" || bad "blocked read, TERM: the wrapper ends at once" "took $((SECONDS - t0))s"
sleep 0.3
left="$(readers_left)"
assert_eq "blocked read, TERM: no reader left" "" "$left"
[ -z "$left" ] || kill -9 $left 2>/dev/null
assert_eq "blocked read, TERM: no copy left" "" "$(tool_copies)"
assert_eq "blocked read, TERM: no Terminal call" 0 "$(terminal_calls)"
teardown

setup
fifo_swap_fixture
mkfile a.pdf 1000 dataless
t0=$SECONDS
OUT="$(env -u DROPBOX_FIX_TOOL BASH_ENV="$T/hook.sh" /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
took=$((SECONDS - t0))
[ -e "$STUB_STATE/hooked" ] && ok "blocked read, time limit: the file became a FIFO after the check" || bad "blocked read, time limit: the file became a FIFO after the check" "the hook never ran"
assert_eq  "blocked read, time limit: exit status" 10 "$rc"
assert_has "blocked read, time limit: says the read did not finish" "did not finish within 20s" "$(cat "$T/stderr")"
[ "$took" -ge 19 ] && [ "$took" -le 30 ] && ok "blocked read, time limit: ends after about 20 seconds ($took)" || bad "blocked read, time limit: ends after about 20 seconds" "took $took"
sleep 0.3
left="$(readers_left)"
assert_eq  "blocked read, time limit: no reader left" "" "$left"
[ -z "$left" ] || kill -9 $left 2>/dev/null
assert_eq  "blocked read, time limit: no copy left" "" "$(tool_copies)"
assert_eq  "blocked read, time limit: no Terminal call" 0 "$(terminal_calls)"
teardown

# spec-example: dropbox-local-files / a home folder whose path holds a line break
setup
install_fixture
NLHOME="$T/ho"$'\n'"me"
mkdir -p "$NLHOME"
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
echo called >> "$STUB_STATE/curl_calls"
exit 1
EOF
chmod +x "$T/bin/curl"
OUT="$(HOME="$NLHOME" env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" install-tool 2>"$T/stderr")"; rc=$?
assert_eq  "install, line break in the home path: exit status" 1 "$rc"
assert_eq  "install, line break in the home path: nothing printed" "" "$OUT"
assert_has "install, line break in the home path: says so" "holds a line break" "$(cat "$T/stderr")"
assert_eq  "install, line break in the home path: nothing downloaded" "" "$(cat "$STUB_STATE/curl_calls" 2>/dev/null)"
[ -e "$NLHOME/.local" ] && bad "install, line break in the home path: nothing created" "$NLHOME/.local exists" || ok "install, line break in the home path: nothing created"
teardown

# spec-example: dropbox-local-files / an installed tool that cannot be prepared is exit 1
# (its size and digest cases, round 3). /usr/bin/stat and /usr/bin/shasum are run by their full paths, so no stand-in
# on PATH replaces them: each is made to fail by a sandbox profile that forbids starting it.
deny_exec() { # program, then the command to run
  local prog="$1"; shift
  /usr/bin/sandbox-exec -p "(version 1)(allow default)(deny process-exec (literal \"$prog\"))" "$@"
}
setup
plugin_copy
install_pinned
if deny_exec /usr/bin/shasum /usr/bin/true 2>/dev/null; then
  OUT="$(deny_exec /usr/bin/shasum env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-cancel abcd1234 2>"$T/stderr")"; rc=$?
  assert_eq  "digest cannot be taken: exit status" 1 "$rc"
  assert_has "digest cannot be taken: says so" "the SHA-256 of its checked copy could not be taken" "$(cat "$T/stderr")"
  assert_has "digest cannot be taken: not install-tool, not Finder" "not a case for install-tool or for the Finder route" "$(cat "$T/stderr")"
  assert_eq  "digest cannot be taken: no copy left" "" "$(tool_copies)"
  OUT="$(deny_exec /usr/bin/stat env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-cancel abcd1234 2>"$T/stderr")"; rc=$?
  assert_eq  "size cannot be read: exit status" 1 "$rc"
  assert_has "size cannot be read: says so" "the size of its checked copy could not be read" "$(cat "$T/stderr")"
  assert_has "size cannot be read: not install-tool, not Finder" "not a case for install-tool or for the Finder route" "$(cat "$T/stderr")"
  assert_eq  "size cannot be read: no copy left" "" "$(tool_copies)"
  # The same tool without the profile is found and run: the fixture is a valid install.
  OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-cancel abcd1234 2>"$T/stderr")"; rc=$?
  assert_has "digest and size: the same install runs without the profile" "no run abcd1234" "$(cat "$T/stderr")"
  # install-tool: a digest of the download that cannot be taken installs nothing.
  printf 'good' > "$T/good"
  printf 'version=1.0.0\nsha256=%s\n' "$(digest "$T/good")" > "$T/plugin/data/dropbox-run.pin"
  rm -f "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
  cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; --max-time) shift 2 ;; *) shift ;; esac; done
printf 'good' > "$out"
EOF
  chmod +x "$T/bin/curl"
  OUT="$(deny_exec /usr/bin/shasum env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" install-tool 2>"$T/stderr")"; rc=$?
  assert_eq  "install, digest cannot be taken: exit status" 1 "$rc"
  assert_has "install, digest cannot be taken: says so" "the SHA-256 of the downloaded dropbox-run could not be taken" "$(cat "$T/stderr")"
  assert_eq  "install, digest cannot be taken: nothing printed" "" "$OUT"
  assert_eq  "install, digest cannot be taken: nothing left in the bin folder" "" "$(ls -A "$HOME/.local/share/mac-dropbox/bin")"
else
  ok "digest and size: skipped (sandbox-exec cannot be used here)"
fi
teardown

# spec-example: dropbox-local-files / without the tool a run is not sent to Finder
# terminal-result and terminal-cancel have a run id: the run may still start or be reading.
# Their exit 10 says not to download the same files in Finder; download-via-terminal's
# exit 10 names the Finder route as before.
setup
plugin_copy
mkfile a.pdf 1000 dataless
for state in "no pin" "not installed" "other bytes"; do
  case "$state" in
    "no pin") end="Report this message"; launch_end="use the Finder route" ;;
    "not installed")
      printf 'good' > "$T/good"
      printf 'version=1.0.0\nsha256=%s\n' "$(digest "$T/good")" > "$T/plugin/data/dropbox-run.pin"
      end="Run install-tool, then ask again"; launch_end="run install-tool, or use the Finder route" ;;
    "other bytes")
      mkdir -p "$HOME/.local/share/mac-dropbox/bin"
      printf 'other' > "$HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0"
      end="Run install-tool, then ask again"; launch_end="run install-tool, or use the Finder route" ;;
  esac
  for sub in terminal-result terminal-cancel; do
    OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" "$sub" abcd1234 2>"$T/stderr")"; rc=$?
    ERR="$(cat "$T/stderr")"
    assert_eq    "no tool for a run, $state, $sub: exit status" 10 "$rc"
    assert_has   "no tool for a run, $state, $sub: not Finder" "do not download the same files in Finder" "$ERR"
    assert_lacks "no tool for a run, $state, $sub: no Finder route" "use the Finder route" "$ERR"
    case "$ERR" in *"$end") ok "no tool for a run, $state, $sub: ends with the next step" ;; *) bad "no tool for a run, $state, $sub: ends with the next step" "[$ERR]" ;; esac
    assert_eq    "no tool for a run, $state, $sub: nothing on stdout" "" "$OUT"
  done
  OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
  ERR="$(cat "$T/stderr")"
  assert_eq    "no tool for a launch, $state: exit status" 10 "$rc"
  case "$ERR" in *"$launch_end") ok "no tool for a launch, $state: names the Finder route as before" ;; *) bad "no tool for a launch, $state: names the Finder route as before" "[$ERR]" ;; esac
  assert_lacks "no tool for a launch, $state: says nothing about a run" "this run cannot be read" "$ERR"
done
# An unusable DROPBOX_FIX_TOOL: the same split.
ERR="$(DROPBOX_FIX_TOOL=dropbox-run /bin/bash "$PSCRIPT" terminal-result abcd1234 2>&1 >/dev/null)"; rc=$?
assert_eq    "no tool for a run, unusable DROPBOX_FIX_TOOL: exit status" 10 "$rc"
assert_has   "no tool for a run, unusable DROPBOX_FIX_TOOL: not Finder" "do not download the same files in Finder. Report this message" "$ERR"
ERR="$(DROPBOX_FIX_TOOL=dropbox-run /bin/bash "$PSCRIPT" download-via-terminal "$DBX" 2>&1 >/dev/null)"
assert_has   "no tool for a launch, unusable DROPBOX_FIX_TOOL: the Finder route" "use the Finder route" "$ERR"
assert_eq    "no tool: no Terminal call" 0 "$(terminal_calls)"
teardown

# --- verify round 4 of #36 ---

# Holds flock on a run folder, as a terminal-result that is reading or removing it does,
# until stopped (at most 45 seconds). Sets RUN_LOCKER.
hold_run_lock() { # run folder
  rm -f "$T/run_locked"
  perl -MFcntl=:flock -e 'open(my $d, "<", $ARGV[0]) or die; flock($d, LOCK_EX) or die;
    open(my $r, ">", $ARGV[1]); close($r); sleep 45' "$1" "$T/run_locked" &
  RUN_LOCKER=$!
  local n=0
  while [ ! -e "$T/run_locked" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
}
stop_run_lock() { kill "$RUN_LOCKER" 2>/dev/null; wait "$RUN_LOCKER" 2>/dev/null; }

# spec-example: dropbox-local-files / a held run lock is waited for ten seconds and no longer
# terminal-result with no SECONDS, while another process holds the run lock: a signal ends
# the wait at once, and without one it gives up after about ten seconds.
setup
mkrun
runner_claim
hold_run_lock "$RUN"
for sg in TERM INT HUP; do
  case "$sg" in INT) want=130 ;; TERM) want=143 ;; *) want=129 ;; esac
  t0=$SECONDS
  /bin/bash "$SCRIPT" terminal-result test0001 >"$T/stdout" 2>"$T/stderr" &
  WP=$!
  sleep 1
  kill -0 "$WP" 2>/dev/null && ok "run lock held, result ($sg): it is waiting for the lock" || bad "run lock held, result ($sg): it is waiting for the lock" "it has ended: [$(cat "$T/stdout")] [$(cat "$T/stderr")]"
  kill "-$sg" "$WP" 2>/dev/null
  wait "$WP"; rc=$?
  assert_eq "run lock held, result ($sg): exit status" "$want" "$rc"
  [ $((SECONDS - t0)) -le 4 ] && ok "run lock held, result ($sg): the signal ends the wait at once" || bad "run lock held, result ($sg): the signal ends the wait at once" "took $((SECONDS - t0))s"
  assert_eq "run lock held, result ($sg): nothing printed" "" "$(cat "$T/stdout")"
done
t0=$SECONDS
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>"$T/stderr")"; rc=$?
took=$((SECONDS - t0))
assert_eq  "run lock held, result: exit status" 1 "$rc"
[ "$took" -ge 9 ] && [ "$took" -le 14 ] && ok "run lock held, result: gives up after about ten seconds ($took)" || bad "run lock held, result: gives up after about ten seconds" "took $took"
assert_has "run lock held, result: says who holds the lock" "is locked by another terminal-result or terminal-cancel" "$(cat "$T/stderr")"
# The skill picks its row by how stderr ends, so the ending itself is checked.
case "$(tail -n 1 "$T/stderr")" in
  *"; ask again") ok "run lock held, result: stderr ends with ask again" ;;
  *) bad "run lock held, result: stderr ends with ask again" "$(tail -n 1 "$T/stderr")" ;;
esac
assert_eq  "run lock held, result: nothing printed" "" "$OUT"
stop_run_lock
[ -f "$RUN/mac-dropbox-run" ] && [ "$(readlink "$RUN/claim")" = runner ] && ok "run lock held, result: the run is as it was" || bad "run lock held, result: the run is as it was" "$(ls -A "$RUN" 2>&1)"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq  "run lock held, result: read once the lock is free" "yes no" "$(sig started) $(sig finished)"
teardown

# spec-example: dropbox-local-files / an interrupted cancel changes nothing
# terminal-cancel waits for the run lock; TERM while it waits ends it, and it does not
# cancel once the lock is free.
setup
mkrun
hold_run_lock "$RUN"
t0=$SECONDS
/bin/bash "$SCRIPT" terminal-cancel test0001 >"$T/stdout" 2>"$T/stderr" &
WP=$!
sleep 1
kill -0 "$WP" 2>/dev/null && ok "run lock held, cancel: it is waiting for the lock" || bad "run lock held, cancel: it is waiting for the lock" "it has ended: [$(cat "$T/stdout")] [$(cat "$T/stderr")]"
kill -TERM "$WP" 2>/dev/null
wait "$WP"; rc=$?
assert_eq  "run lock held, cancel: exit status after TERM" 143 "$rc"
[ $((SECONDS - t0)) -le 4 ] && ok "run lock held, cancel: the signal ends the wait at once" || bad "run lock held, cancel: the signal ends the wait at once" "took $((SECONDS - t0))s"
assert_has "run lock held, cancel: says nothing was changed" "interrupted; nothing was changed" "$(cat "$T/stderr")"
assert_eq  "run lock held, cancel: nothing printed" "" "$(cat "$T/stdout")"
# Without a signal it gives up after about ten seconds, with nothing changed.
t0=$SECONDS
OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>"$T/stderr")"; rc=$?
took=$((SECONDS - t0))
assert_eq  "run lock held, cancel: exit status without a signal" 1 "$rc"
[ "$took" -ge 9 ] && [ "$took" -le 14 ] && ok "run lock held, cancel: gives up after about ten seconds ($took)" || bad "run lock held, cancel: gives up after about ten seconds" "took $took"
assert_has "run lock held, cancel: says to ask again" "nothing was changed, ask again" "$(cat "$T/stderr")"
assert_eq  "run lock held, cancel: no cancelled= line" "" "$OUT"
stop_run_lock
sleep 0.5
[ -e "$RUN/claim" ] || [ -L "$RUN/claim" ] && bad "run lock held, cancel: no claim once the lock is free" "$(readlink "$RUN/claim" 2>&1)" || ok "run lock held, cancel: no claim once the lock is free"
[ -f "$RUN/mac-dropbox-run" ] && ok "run lock held, cancel: the run is still there" || bad "run lock held, cancel: the run is still there" "removed"
teardown

# spec-example: dropbox-local-files / a runner that ended after publishing is finished
# The pid names a process that no longer exists and the status is there: finished, not
# interrupted.
setup
finished_run
sh -c 'exit 0' & dead=$!; wait "$dead"
echo "$dead" > "$RUN/pid"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "runner gone, status published: exit status" 0 "$rc"
assert_eq "runner gone, status published: finished" yes "$(sig finished)"
assert_eq "runner gone, status published: not interrupted" "" "$(sig interrupted)"
assert_eq "runner gone, status published: exit_code" 2 "$(sig exit_code)"
teardown

# spec-example: dropbox-local-files / a runner's claim without a pid and without a result
# Nothing is running such a run: terminal-result says so and exits 1, terminal-cancel
# removes what is left of it.
setup
mkrun
ln -s runner "$RUN/claim"
t0=$SECONDS
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 20 2>"$T/stderr")"; rc=$?
assert_eq  "claim without pid, result: exit status" 1 "$rc"
[ $((SECONDS - t0)) -le 3 ] && ok "claim without pid, result: does not wait" || bad "claim without pid, result: does not wait" "took $((SECONDS - t0))s"
assert_has "claim without pid, result: says nothing is running it" "nothing is running it" "$(cat "$T/stderr")"
assert_has "claim without pid, result: names terminal-cancel" "terminal-cancel removes what is left" "$(cat "$T/stderr")"
assert_eq  "claim without pid, result: nothing printed" "" "$OUT"
[ -f "$RUN/mac-dropbox-run" ] && ok "claim without pid, result: the run is left for terminal-cancel" || bad "claim without pid, result: the run is left for terminal-cancel" "removed"
OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>"$T/stderr")"; rc=$?
assert_eq  "claim without pid, cancel: exit status" 1 "$rc"
assert_has "claim without pid, cancel: says it was removed" "what was left of it was removed" "$(cat "$T/stderr")"
assert_eq  "claim without pid, cancel: no cancelled= line" "" "$OUT"
[ -e "$RUN" ] && bad "claim without pid, cancel: the folder is gone" "still there" || ok "claim without pid, cancel: the folder is gone"
teardown

# What is left cannot be removed (the marker may not be deleted): exit 1, and it says so.
setup
mkrun
ln -s runner "$RUN/claim"
if chmod +a "everyone deny delete" "$RUN/mac-dropbox-run" 2>/dev/null; then
  OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>"$T/stderr")"; rc=$?
  assert_eq  "claim without pid, cancel cannot remove: exit status" 1 "$rc"
  assert_has "claim without pid, cancel cannot remove: says so" "what is left of it could not be removed" "$(cat "$T/stderr")"
  assert_eq  "claim without pid, cancel cannot remove: no cancelled= line" "" "$OUT"
  [ -f "$RUN/mac-dropbox-run" ] && ok "claim without pid, cancel cannot remove: the run is still there" || bad "claim without pid, cancel cannot remove: the run is still there" "removed"
  chmod -N "$RUN/mac-dropbox-run"
else
  ok "claim without pid, cancel cannot remove: skipped (this volume does not take ACLs)"
fi
teardown

# spec-example: dropbox-local-files / a finished run whose removal stopped at the marker
# The first terminal-result prints the result; the marker cannot be unlinked, so the run
# stays with its marker and its runner's claim. The second does not report a run in progress.
setup
finished_run
echo "$$" > "$RUN/pid"
if chmod +a "everyone deny delete" "$RUN/mac-dropbox-run" 2>/dev/null; then
  OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
  assert_eq  "removal stopped at the marker: the first result, exit status" 0 "$rc"
  assert_eq  "removal stopped at the marker: the first result is printed" "yes 2" "$(sig finished) $(sig exit_code)"
  assert_eq  "removal stopped at the marker: what is left" "claim mac-dropbox-run" "$(ls -A "$RUN" | tr '\n' ' ' | sed 's/ $//')"
  OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 5 2>"$T/stderr")"; rc=$?
  assert_eq  "removal stopped at the marker: the second result, exit status" 1 "$rc"
  assert_eq  "removal stopped at the marker: the second prints nothing" "" "$OUT"
  assert_has "removal stopped at the marker: it says nothing is running the run" "nothing is running it" "$(cat "$T/stderr")"
  chmod -N "$RUN/mac-dropbox-run"
  OUT="$(/bin/bash "$SCRIPT" terminal-cancel test0001 2>/dev/null)"; rc=$?
  assert_eq  "removal stopped at the marker: terminal-cancel then removes it, exit status" 1 "$rc"
  [ -e "$RUN" ] && bad "removal stopped at the marker: terminal-cancel then removes it" "still there" || ok "removal stopped at the marker: terminal-cancel then removes it"
else
  ok "removal stopped at the marker: skipped (this volume does not take ACLs)"
fi
teardown

# spec-example: dropbox-local-files / a signal while a helper is being started
# A DEBUG trap set through BASH_ENV sends TERM to the wrapper right before the line that
# records the helper's pid, once the helper is running: the signal is kept until the pid is
# known, and the helper is stopped.
# The read of the installed file, blocked on a FIFO swapped in after the type check.
setup
fifo_swap_fixture
cat >> "$T/hook.sh" <<'EOF'
hook_pid() {
  case "$0" in */dropbox-fix.sh) ;; *) return 0 ;; esac
  [ -e "$STUB_STATE/hooked_pid" ] && return 0
  case "$1" in
    'COPY_PID=$!')
      n=0
      while ! LC_ALL=C /usr/bin/pgrep -f "head -c .* $HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0" >/dev/null && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
      LC_ALL=C /usr/bin/pgrep -f "head -c .* $HOME/.local/share/mac-dropbox/bin/dropbox-run-1.0.0" >/dev/null; n=$?
      echo "$n" > "$STUB_STATE/hook_lookup"; [ "$n" -eq 0 ] || return 0
      : > "$STUB_STATE/hooked_pid"
      kill -TERM $$ ;;
  esac
  return 0
}
trap 'hook_at "$BASH_COMMAND"; hook_pid "$BASH_COMMAND"' DEBUG
EOF
mkfile a.pdf 1000 dataless
t0=$SECONDS
env -u DROPBOX_FIX_TOOL BASH_ENV="$T/hook.sh" /bin/bash "$PSCRIPT" download-via-terminal "$DBX" >/dev/null 2>&1; rc=$?
[ -e "$STUB_STATE/hooked" ] && [ -e "$STUB_STATE/hooked_pid" ] && ok "TERM before the read's pid is recorded: the signal was sent at that point" || bad "TERM before the read's pid is recorded: the signal was sent at that point" "the hooks did not both run (last lookup of the reader: pgrep exited $(cat "$STUB_STATE/hook_lookup" 2>/dev/null || echo never))"
assert_eq "TERM before the read's pid is recorded: exit status" 143 "$rc"
[ $((SECONDS - t0)) -le 5 ] && ok "TERM before the read's pid is recorded: ends at once" || bad "TERM before the read's pid is recorded: ends at once" "took $((SECONDS - t0))s"
sleep 0.3
left="$(readers_left)"
assert_eq "TERM before the read's pid is recorded: no reader left" "" "$left"
[ -z "$left" ] || kill -9 $left 2>/dev/null
assert_eq "TERM before the read's pid is recorded: no copy left" "" "$(tool_copies)"
teardown

# curl, which writes its output file a second after it was started.
setup
install_fixture
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; --max-time) shift 2 ;; *) shift ;; esac; done
echo $$ > "$STUB_STATE/curl_pid"
sleep 1
printf 'go' > "$out"
echo written > "$STUB_STATE/curl_wrote"
exec /bin/sleep 60
EOF
chmod +x "$T/bin/curl"
cat > "$T/hook.sh" <<'EOF'
set -T
hook_pid() {
  case "$0" in */dropbox-fix.sh) ;; *) return 0 ;; esac
  [ -e "$STUB_STATE/hooked_pid" ] && return 0
  case "$1" in
    'CURL_PID=$!')
      n=0; while [ ! -s "$STUB_STATE/curl_pid" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
      # Only with the stub running: a signal sent with no curl started would prove nothing.
      [ -s "$STUB_STATE/curl_pid" ] || return 0
      : > "$STUB_STATE/hooked_pid"
      kill -TERM $$ ;;
  esac
  return 0
}
trap 'hook_pid "$BASH_COMMAND"' DEBUG
EOF
env -u DROPBOX_FIX_TOOL BASH_ENV="$T/hook.sh" /bin/bash "$PSCRIPT" install-tool >"$T/stdout" 2>/dev/null; rc=$?
[ -e "$STUB_STATE/hooked_pid" ] && ok "TERM before curl's pid is recorded: sent while curl was running" || bad "TERM before curl's pid is recorded: sent while curl was running" "curl never started or the hook never ran"
assert_eq "TERM before curl's pid is recorded: exit status" 143 "$rc"
sleep 1.5
CP="$(cat "$STUB_STATE/curl_pid" 2>/dev/null)"
if [ -z "$CP" ]; then bad "TERM before curl's pid is recorded: curl was stopped" "curl never recorded its pid"
elif kill -0 "$CP" 2>/dev/null; then bad "TERM before curl's pid is recorded: curl was stopped" "pid $CP alive"; kill -9 "$CP"
else ok "TERM before curl's pid is recorded: curl was stopped"; fi
assert_eq "TERM before curl's pid is recorded: curl did not write after the cleanup" "" "$(cat "$STUB_STATE/curl_wrote" 2>/dev/null)"
assert_eq "TERM before curl's pid is recorded: nothing left in the bin folder" "" "$(ls -A "$BIN")"
assert_eq "TERM before curl's pid is recorded: nothing printed" "" "$(cat "$T/stdout")"
teardown

# spec-example: dropbox-local-files / a scan whose leader has ended leaves nothing behind
# The preflight starts a child that keeps the pipe open without writing. The child stops
# the launcher (SIGSTOP) and says so; only then does the leader end. The child waits until
# the leader is a zombie (ended and not yet reaped), sends TERM to the launcher and lets it
# go on.
#
# What a pass shows: with TERM waiting and the leader ended but not reaped, nothing the scan
# started is left. It does not show which of the launcher's two branches did it. The
# launcher sleeps 50 ms in each turn of its loop and is between "the leader is still
# running" and "is a signal waiting" for a few instructions; when SIGSTOP lands exactly
# there, the older branch (stop the group of a leader taken for running) handles the signal,
# and the test passes without the branch after the reap. On the tree before the branch
# after the reap existed this test failed every time it was run.
setup
mkfile a.pdf 1000 dataless
cat > "$T/leave.sh" <<'EOF'
#!/bin/bash
case "${1:-}" in
  preflight)
    /bin/sh -c 'echo $$ > "$STUB_STATE/left_pid"
      kill -STOP "$1"
      : > "$STUB_STATE/launcher_stopped"
      n=0
      while [ "$n" -lt 200 ]; do
        case "$(/bin/ps -o stat= -p "$2" 2>/dev/null)" in Z*) break ;; esac
        sleep 0.05; n=$((n + 1))
      done
      /bin/ps -o stat= -p "$2" > "$STUB_STATE/leader_state" 2>/dev/null
      kill -TERM "$1"
      kill -CONT "$1"
      exec /bin/sleep 60' sh "$PPID" "$$" &
    # Not before the launcher is stopped: it must not reap this shell first.
    n=0; while [ ! -e "$STUB_STATE/launcher_stopped" ] && [ "$n" -lt 400 ]; do sleep 0.05; n=$((n + 1)); done
    exit 0 ;;
esac
EOF
"$DROPBOX_FIX_TOOL" launch --script "$T/leave.sh" --iopolicy "$REPO_ROOT/plugin/scripts/iopolicy.js" --pause 0 --osa-wait 5 -- "$DBX" >"$T/stdout" 2>"$T/stderr"; rc=$?
CH="$(cat "$STUB_STATE/left_pid" 2>/dev/null)"
case "$CH" in ''|*[!0-9]*) bad "scan leader gone: the child's pid was recorded" "[$CH]" ;; *) ok "scan leader gone: the child's pid was recorded" ;; esac
case "$(cat "$STUB_STATE/leader_state" 2>/dev/null)" in Z*) ok "scan leader gone: the leader had ended and was not yet reaped when TERM was sent" ;; *) bad "scan leader gone: the leader had ended and was not yet reaped when TERM was sent" "[$(cat "$STUB_STATE/leader_state" 2>/dev/null)]" ;; esac
assert_eq  "scan leader gone: exit status" 143 "$rc"
assert_has "scan leader gone: says the run was removed" "interrupted; the run was removed" "$(cat "$T/stderr")"
sleep 0.3
if [ -z "$CH" ]; then bad "scan leader gone: what it started is ended" "no pid recorded"
elif kill -0 "$CH" 2>/dev/null; then bad "scan leader gone: what it started is ended" "pid $CH alive"; kill -9 "$CH"
else ok "scan leader gone: what it started is ended"; fi
assert_eq  "scan leader gone: no Terminal call" 0 "$(terminal_calls)"
assert_eq  "scan leader gone: no run left" "" "$(runs_left)"
teardown

# spec-example: dropbox-local-files / an interrupted launch says what happened to the run
# The runs folder is append-only: a run can be made in it and not removed. The scan's find
# sends TERM to the launcher (the parent of the scan's shell) and stays.
setup
mkfile a.pdf 1000 dataless
mkdir -p "$(runs_dir)"
chmod 700 "$HOME/.local" "$HOME/.local/state" "$HOME/.local/state/mac-dropbox" "$(runs_dir)"
cat > "$T/bin/find" <<'EOF'
#!/bin/bash
launcher="$(/bin/ps -o ppid= -p "$PPID" | tr -d ' ')"
echo "$launcher" > "$STUB_STATE/launcher_pid"
kill -TERM "$launcher"
exec /bin/sleep 60
EOF
chmod +x "$T/bin/find"
chflags uappnd "$(runs_dir)"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>"$T/stderr")"; rc=$?
chflags nouappnd "$(runs_dir)"
ERR="$(cat "$T/stderr")"
[ -s "$STUB_STATE/launcher_pid" ] && ok "interrupted, run not removed: the signal was sent from the scan" || bad "interrupted, run not removed: the signal was sent from the scan" "no pid recorded"
assert_eq    "interrupted, run not removed: exit status" 143 "$rc"
assert_has   "interrupted, run not removed: says the folder could not be removed" "Terminal was not asked, and the run folder could not be removed" "$ERR"
assert_lacks "interrupted, run not removed: does not say it was removed" "interrupted; the run was removed" "$ERR"
[ -n "$(runs_left)" ] && ok "interrupted, run not removed: the run folder is still there" || bad "interrupted, run not removed: the run folder is still there" "gone"
assert_eq    "interrupted, run not removed: no Terminal call" 0 "$(terminal_calls)"
assert_eq    "interrupted, run not removed: nothing printed" "" "$OUT"
teardown

# spec-example: dropbox-local-files / a path that does not exist is named on one line
setup
ERR="$(/bin/bash "$SCRIPT" local-status "$DBX/no"$'\n'"stopped=timeouts" 2>&1 >/dev/null)"; rc=$?
assert_eq  "missing path with a line break: exit status" 1 "$rc"
assert_eq  "missing path with a line break: one line on stderr" 1 "$(printf '%s\n' "$ERR" | grep -c '')"
assert_has "missing path with a line break: the break is replaced" "no?stopped=timeouts" "$ERR"
teardown

# spec-example: dropbox-local-files / a copy folder left behind is removed a day later
setup
plugin_copy
install_pinned
BASE="$HOME/.local/share/mac-dropbox"
mkdir "$BASE/tool.old001" "$BASE/tool.new001" "$BASE/other.old1"
: > "$BASE/tool.old001/dropbox-run"
: > "$BASE/tool.oldfile"
touch -t 202001010000 "$BASE/tool.old001" "$BASE/other.old1" "$BASE/tool.oldfile"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-cancel abcd1234 2>/dev/null)"; rc=$?
assert_eq "old copy folders: the tool ran" 1 "$rc"
[ -e "$BASE/tool.old001" ] && bad "old copy folders: a tool. folder older than a day is removed" "still there" || ok "old copy folders: a tool. folder older than a day is removed"
[ -d "$BASE/tool.new001" ] && ok "old copy folders: one from today is left" || bad "old copy folders: one from today is left" "removed"
[ -d "$BASE/other.old1" ] && ok "old copy folders: an old folder of another name is left" || bad "old copy folders: an old folder of another name is left" "removed"
[ -f "$BASE/tool.oldfile" ] && ok "old copy folders: an old file named tool. is left" || bad "old copy folders: an old file named tool. is left" "removed"
assert_eq "old copy folders: this run's own copy is removed as before" "tool.new001 tool.oldfile" "$(tool_copies | tr '\n' ' ' | sed 's/ $//')"
teardown

# spec-example: dropbox-local-files / a link named tool. to a build folder is not a private copy
# DROPBOX_FIX_TOOL names a tool in a build folder, and the environment still holds
# DROPBOX_FIX_TOOL_COPY_DIR, naming a link tool.dev to that folder. The build folder is
# itself named tool.build, so that only the check of the link keeps it.
setup
mkdir "$T/tool.build"
cp "$TOOL_BIN" "$T/tool.build/dropbox-run"
ln -s "$T/tool.build" "$T/tool.dev"
OUT="$(DROPBOX_FIX_TOOL="$T/tool.build/dropbox-run" DROPBOX_FIX_TOOL_COPY_DIR="$T/tool.dev" /bin/bash "$SCRIPT" terminal-cancel abcd1234 2>/dev/null)"; rc=$?
assert_eq "tool.dev link: the tool ran" 1 "$rc"
[ -f "$T/tool.build/dropbox-run" ] && ok "tool.dev link: the development binary is still there after the wrapper" || bad "tool.dev link: the development binary is still there after the wrapper" "removed"
cp "$TOOL_BIN" "$T/tool.build/dropbox-run"
# The tool itself, started without the wrapper, does not take the link for a copy either,
# with or without a slash at its end.
for given in "$T/tool.dev" "$T/tool.dev/"; do
  case "$given" in */) label="with a trailing slash" ;; *) label="as it is" ;; esac
  DROPBOX_FIX_TOOL_COPY_DIR="$given" "$T/tool.build/dropbox-run" cancel abcd1234 >/dev/null 2>&1
  [ -f "$T/tool.build/dropbox-run" ] && ok "tool.dev link: the tool leaves the linked folder alone, the link given $label" || bad "tool.dev link: the tool leaves the linked folder alone, the link given $label" "removed"
  cp "$TOOL_BIN" "$T/tool.build/dropbox-run"
done
# A real folder named tool. that holds the tool is its copy, and goes; given with a trailing
# slash it is left.
mkdir "$T/tool.real1"
cp "$TOOL_BIN" "$T/tool.real1/dropbox-run"
DROPBOX_FIX_TOOL_COPY_DIR="$T/tool.real1/" "$T/tool.real1/dropbox-run" cancel abcd1234 >/dev/null 2>&1
[ -f "$T/tool.real1/dropbox-run" ] && ok "tool.dev link: a path with a trailing slash is never removed" || bad "tool.dev link: a path with a trailing slash is never removed" "removed"
DROPBOX_FIX_TOOL_COPY_DIR="$T/tool.real1" "$T/tool.real1/dropbox-run" cancel abcd1234 >/dev/null 2>&1
[ -e "$T/tool.real1" ] && bad "tool.dev link: a real tool. folder of the tool is removed" "still there" || ok "tool.dev link: a real tool. folder of the tool is removed"
teardown

# --- verify round 5 of #36 ---

# spec-example: dropbox-local-files / a signal while waiting for a lock that is then let go leaves the result unread
# Another process holds the run lock of a finished run and lets go as soon as a marker file
# appears. terminal-result waits for the lock, gets TERM, and the marker is made right
# after. Whichever try notices the signal (one that still finds the lock held, or the one
# that takes it), the result is not printed and the run is not removed. This does not show
# that a try that took the lock looked for the signal: the Swift test of the run lock does.
setup
finished_run
rm -f "$T/run_locked" "$T/let_go"
perl -MFcntl=:flock -e 'open(my $d, "<", $ARGV[0]) or die; flock($d, LOCK_EX) or die;
  open(my $r, ">", $ARGV[1]); close($r);
  my $n = 0; while (!-e $ARGV[2] && $n++ < 20000) { select(undef, undef, undef, 0.002) }' "$RUN" "$T/run_locked" "$T/let_go" &
HP=$!
n=0; while [ ! -e "$T/run_locked" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
/bin/bash "$SCRIPT" terminal-result test0001 >"$T/stdout" 2>"$T/stderr" &
WP=$!
sleep 1
kill -0 "$WP" 2>/dev/null && ok "signal while waiting, then the lock is let go: it was waiting for the lock" || bad "signal while waiting, then the lock is let go: it was waiting for the lock" "it has ended"
kill -TERM "$WP"; : > "$T/let_go"
wait "$WP"; rc=$?
wait "$HP" 2>/dev/null
assert_eq "signal while waiting, then the lock is let go: exit status" 143 "$rc"
assert_eq "signal while waiting, then the lock is let go: nothing printed" "" "$(cat "$T/stdout")"
assert_eq "signal while waiting, then the lock is let go: the run is whole" "claim exit_code mac-dropbox-run messages output" "$(ls -A "$RUN" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "signal while waiting, then the lock is let go: the result can still be read" "0 yes 2" "$rc $(sig finished) $(sig exit_code)"
teardown

# spec-example: dropbox-local-files / a runner that can write neither its pid nor a refusal takes its claim back
# pid and output are both taken by folders: the claim is taken back under the run lock, and
# the run can be cancelled like one no runner ever came to.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
ID="$(run_id_of)"
RUN="$(runs_dir)/$ID"
mkdir "$RUN/pid" "$RUN/output"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq "runner, neither pid nor refusal: exit status" 8 "$rc"
[ -e "$RUN/claim" ] || [ -L "$RUN/claim" ] && bad "runner, neither pid nor refusal: the claim is taken back" "$(readlink "$RUN/claim" 2>&1)" || ok "runner, neither pid nor refusal: the claim is taken back"
[ -e "$RUN/exit_code" ] || [ -e "$RUN/messages" ] && bad "runner, neither pid nor refusal: no result is left half written" "$(ls -A "$RUN")" || ok "runner, neither pid nor refusal: no result is left half written"
assert_eq "runner, neither pid nor refusal: no read" 0 "$(reads)"
OUT="$(/bin/bash "$SCRIPT" terminal-result "$ID" 2>/dev/null)"; rc=$?
assert_eq "runner, neither pid nor refusal: reported as not started" "0 no no" "$rc $(sig started) $(sig finished)"
OUT="$(/bin/bash "$SCRIPT" terminal-cancel "$ID" 2>/dev/null)"; rc=$?
assert_eq "runner, neither pid nor refusal: terminal-cancel cancels it" "0 yes" "$rc $(sig cancelled)"
teardown

# spec-example: dropbox-local-files / old copy folders are removed only after the tool matched the pin
setup
plugin_copy
install_pinned
BASE="$HOME/.local/share/mac-dropbox"
mkdir "$BASE/tool.old001"
: > "$BASE/tool.old001/dropbox-run"
touch -t 202001010000 "$BASE/tool.old001"
printf 'x' >> "$BASE/bin/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-cancel abcd1234 2>/dev/null)"; rc=$?
assert_eq "old copy, tool does not match: exit status" 10 "$rc"
[ -f "$BASE/tool.old001/dropbox-run" ] && ok "old copy, tool does not match: the old folder is left" || bad "old copy, tool does not match: the old folder is left" "removed"
assert_eq "old copy, tool does not match: only the old folder is there" "tool.old001" "$(tool_copies | tr '\n' ' ' | sed 's/ $//')"
rm -f "$BASE/bin/dropbox-run-1.0.0"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-cancel abcd1234 2>/dev/null)"; rc=$?
assert_eq "old copy, tool not installed: exit status" 10 "$rc"
[ -d "$BASE/tool.old001" ] && ok "old copy, tool not installed: the old folder is left" || bad "old copy, tool not installed: the old folder is left" "removed"
# The install folder is a link to a folder elsewhere: the old copy is found through it.
cp "$TOOL_BIN" "$BASE/bin/dropbox-run-1.0.0"
mv "$BASE" "$T/moved-base"
ln -s "$T/moved-base" "$BASE"
mkdir -p "$BASE/tool.old001"
touch -t 202001010000 "$BASE/tool.old001"
OUT="$(env -u DROPBOX_FIX_TOOL /bin/bash "$PSCRIPT" terminal-cancel abcd1234 2>"$T/stderr")"; rc=$?
assert_eq  "old copy, linked install folder: the tool ran" 1 "$rc"
assert_has "old copy, linked install folder: the tool ran" "no run abcd1234" "$(cat "$T/stderr")"
[ -e "$T/moved-base/tool.old001" ] && bad "old copy, linked install folder: the old folder is removed" "still there" || ok "old copy, linked install folder: the old folder is removed"
assert_eq  "old copy, linked install folder: no copy left" "" "$(tool_copies)"
teardown

# spec-example: dropbox-local-files / a signal while a read is being started
# A DEBUG trap set through BASH_ENV sends TERM to a direct download right before the line
# that records the read's pid, once the read is running.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
echo a.pdf > "$STUB_STATE/hang"
cat > "$T/hook.sh" <<'EOF'
set -T
hook_pid() {
  case "$0" in */dropbox-fix.sh) ;; *) return 0 ;; esac
  [ -e "$STUB_STATE/hooked_pid" ] && return 0
  case "$1" in
    'READ_PID=$!')
      n=0; while [ ! -s "$STUB_STATE/hang_pids" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
      [ -s "$STUB_STATE/hang_pids" ] || return 0
      : > "$STUB_STATE/hooked_pid"
      kill -TERM $$ ;;
  esac
  return 0
}
trap 'hook_pid "$BASH_COMMAND"' DEBUG
EOF
t0=$SECONDS
BASH_ENV="$T/hook.sh" /bin/bash "$SCRIPT" download "$DBX" >"$T/stdout" 2>/dev/null; rc=$?
[ -e "$STUB_STATE/hooked_pid" ] && ok "TERM before the read's pid is recorded (download): sent while the read was running" || bad "TERM before the read's pid is recorded (download): sent while the read was running" "the read never started or the hook never ran"
assert_eq "TERM before the read's pid is recorded (download): exit status" 143 "$rc"
[ $((SECONDS - t0)) -le 8 ] && ok "TERM before the read's pid is recorded (download): ends at once" || bad "TERM before the read's pid is recorded (download): ends at once" "took $((SECONDS - t0))s"
assert_eq "TERM before the read's pid is recorded (download): no summary" "" "$(cat "$T/stdout")"
assert_no_reads_left "TERM before the read's pid is recorded (download)"
teardown

# spec-example: dropbox-local-files / pace ends on a signal
# pace wait writes to a pipe that is full and that nobody reads; TERM ends it.
setup
pace_fixture
perl -MFcntl -MPOSIX=:sys_wait_h -e '
  pipe(my $r, my $w) or die;
  my $fl = fcntl($w, F_GETFL, 0); fcntl($w, F_SETFL, $fl | O_NONBLOCK);
  1 while defined syswrite($w, "x" x 4096);
  fcntl($w, F_SETFL, $fl);
  my $pid = fork();
  if (!$pid) { open(STDOUT, ">&", $w) or die; exec @ARGV or die }
  sleep 1;
  exit 4 if waitpid($pid, WNOHANG) > 0;          # it was not blocked on the write
  kill "TERM", $pid;
  for (1 .. 30) { if (waitpid($pid, WNOHANG) > 0) { exit((($? & 127) == 15) ? 0 : 3) } select(undef, undef, undef, 0.1) }
  kill "KILL", $pid; waitpid($pid, 0); exit 1' \
  env DROPBOX_FIX_RUN_DIR="$PACE_RUN" "$DROPBOX_FIX_TOOL" pace wait 30; rc=$?
case "$rc" in
  0) ok "pace on a full pipe: TERM ends it" ;;
  1) bad "pace on a full pipe: TERM ends it" "still running three seconds after TERM" ;;
  4) bad "pace on a full pipe: TERM ends it" "the write did not block; the fixture does not test this" ;;
  *) bad "pace on a full pipe: TERM ends it" "ended, but not by TERM ($rc)" ;;
esac
teardown

# spec-example: dropbox-local-files / every refusal of a path is one line
setup
NL='
'
head -c 10 /dev/zero > "$DBX/real.pdf"
ln -s "$DBX/real.pdf" "$DBX/li${NL}stopped=timeouts"
mkdir -p "$HOME/Documents/out${NL}stopped=timeouts"
for p in "$DBX/li${NL}stopped=timeouts" "$HOME/Documents/out${NL}stopped=timeouts"; do
  case "$p" in "$DBX"/*) label="a link to a file"; want="refusing a symlink to a file" ;; *) label="a folder outside Dropbox"; want="not inside a Dropbox folder" ;; esac
  ERR="$(/bin/bash "$SCRIPT" local-status "$p" 2>&1 >/dev/null)"; rc=$?
  assert_eq  "path with a line break, $label: exit status" 1 "$rc"
  assert_has "path with a line break, $label: the reason" "$want" "$ERR"
  assert_eq  "path with a line break, $label: one line on stderr" 1 "$(printf '%s\n' "$ERR" | grep -c '')"
  assert_has "path with a line break, $label: the break is replaced" "?stopped=timeouts" "$ERR"
done
teardown

# spec-example: dropbox-local-files / an interrupted launch with nothing to download says what happened to the run
# Every file is local, so the scan answers online_only=0 and launch removes the run. The
# scan's find starts a process that holds the run lock, so launch waits there. TERM is sent
# only once the scan's shell has ended (launch reaps it before it goes on), so it is not
# the scan that is interrupted; then the lock is let go.
setup
mkfile a.pdf 1000 ""
cat > "$T/bin/find" <<'EOF'
#!/bin/bash
if [ ! -e "$STUB_STATE/run_locked" ]; then
  echo "$PPID" > "$STUB_STATE/scan_shell"
  perl -MFcntl=:flock -e 'open(my $d, "<", $ARGV[0]) or die; flock($d, LOCK_EX) or die;
    open(my $r, ">", $ARGV[1]); close($r);
    my $n = 0; while (!-e $ARGV[2] && $n++ < 60000) { select(undef, undef, undef, 0.002) }' \
    "$DROPBOX_FIX_RUN_DIR" "$STUB_STATE/run_locked" "$STUB_STATE/let_go" </dev/null >/dev/null 2>&1 &
  n=0; while [ ! -e "$STUB_STATE/run_locked" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
fi
exec /usr/bin/find "$@"
EOF
chmod +x "$T/bin/find"
/bin/bash "$SCRIPT" download-via-terminal "$DBX" >"$T/stdout" 2>"$T/stderr" &
LP=$!
n=0; while [ ! -e "$STUB_STATE/run_locked" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
[ -e "$STUB_STATE/run_locked" ] && ok "nothing online, interrupted: the run lock was held during the scan" || bad "nothing online, interrupted: the run lock was held during the scan" "no holder"
SS="$(cat "$STUB_STATE/scan_shell" 2>/dev/null)"
n=0; while [ -n "$SS" ] && kill -0 "$SS" 2>/dev/null && [ "$n" -lt 600 ]; do sleep 0.1; n=$((n + 1)); done
if [ -n "$SS" ] && ! kill -0 "$SS" 2>/dev/null; then ok "nothing online, interrupted: the scan had ended before TERM was sent"
else bad "nothing online, interrupted: the scan had ended before TERM was sent" "scan shell [$SS]"; fi
sleep 1
kill -0 "$LP" 2>/dev/null && ok "nothing online, interrupted: launch is waiting to remove the run" || bad "nothing online, interrupted: launch is waiting to remove the run" "it has ended: [$(cat "$T/stdout")] [$(cat "$T/stderr")]"
kill -TERM "$LP"; sleep 0.2; : > "$STUB_STATE/let_go"
wait "$LP"; rc=$?
assert_eq  "nothing online, interrupted: exit status" 143 "$rc"
assert_eq  "nothing online, interrupted: online_only=0 is not printed" "" "$(cat "$T/stdout")"
assert_has "nothing online, interrupted: says what happened to the run" "interrupted; the run was removed" "$(cat "$T/stderr")"
assert_eq  "nothing online, interrupted: no run left" "" "$(runs_left)"
assert_eq  "nothing online, interrupted: no Terminal call" 0 "$(terminal_calls)"
teardown

# --- verify round 6 of #36 ---

# spec-example: dropbox-local-files / a result is not written into a pipe nobody reads
# terminal-result of a finished run, with a full pipe that nobody reads as its standard
# output: TERM ends it before a byte of the result is written, and the run can be read after.
setup
finished_run
perl -MFcntl -MPOSIX=:sys_wait_h -e '
  pipe(my $r, my $w) or die;
  my $fl = fcntl($w, F_GETFL, 0); fcntl($w, F_SETFL, $fl | O_NONBLOCK);
  my $filled = 0; while (defined(my $n = syswrite($w, "x" x 4096))) { $filled += $n }
  fcntl($w, F_SETFL, $fl);
  my $pid = fork();
  if (!$pid) { open(STDOUT, ">&", $w) or die; exec @ARGV or die }
  close($w);
  sleep 1;
  exit 4 if waitpid($pid, WNOHANG) > 0;          # it did not wait for the pipe
  kill "TERM", $pid;
  my $status;
  for (1 .. 30) { if (waitpid($pid, WNOHANG) > 0) { $status = $?; last } select(undef, undef, undef, 0.1) }
  if (!defined $status) { kill "KILL", $pid; waitpid($pid, 0); exit 1 }
  exit 3 unless ($status & 127) == 15;           # ended by TERM itself, which a shell shows as 143
  # Everything in the pipe is what was put there before: no byte of a result.
  my $rf = fcntl($r, F_GETFL, 0); fcntl($r, F_SETFL, $rf | O_NONBLOCK);
  my ($got, $buf) = (0, "");
  while ((my $n = sysread($r, $buf, 65536)) > 0) { exit 5 if $buf =~ /[^x]/; $got += $n }
  exit($got == $filled ? 0 : 5)' \
  "$DROPBOX_FIX_TOOL" result test0001 2>/dev/null; rc=$?
case "$rc" in
  0) ok "result into a full pipe: TERM ends it with 143 and nothing of the result is written" ;;
  1) bad "result into a full pipe: TERM ends it with 143 and nothing of the result is written" "still running three seconds after TERM" ;;
  3) bad "result into a full pipe: TERM ends it with 143 and nothing of the result is written" "it ended with another status" ;;
  4) bad "result into a full pipe: TERM ends it with 143 and nothing of the result is written" "it did not wait for the pipe; the fixture does not test this" ;;
  *) bad "result into a full pipe: TERM ends it with 143 and nothing of the result is written" "bytes of the result were written ($rc)" ;;
esac
assert_eq "result into a full pipe: the run is whole" "claim exit_code mac-dropbox-run messages output" "$(ls -A "$RUN" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "result into a full pipe: the result is read afterwards" "0 yes 2" "$rc $(sig finished) $(sig exit_code)"
assert_has "result into a full pipe: with its messages" "pass 1, file 1/1: b.pdf" "$OUT"
teardown

# spec-example: dropbox-local-files / the runner takes back only what it made
# pid is taken by a folder and output is a file that was already there: the refusal cannot
# be written, the claim is taken back, and the file that was there is left as it was.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
ID="$(run_id_of)"
RUN="$(runs_dir)/$ID"
mkdir "$RUN/pid"
echo "a note that was here before" > "$RUN/output"
echo "another one" > "$RUN/messages"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq "runner, output already there: exit status" 8 "$rc"
assert_eq "runner, output already there: the file is as it was" "a note that was here before" "$(cat "$RUN/output" 2>/dev/null)"
assert_eq "runner, output already there: messages is as it was" "another one" "$(cat "$RUN/messages" 2>/dev/null)"
[ -e "$RUN/claim" ] || [ -L "$RUN/claim" ] && bad "runner, output already there: the claim is taken back" "$(readlink "$RUN/claim" 2>&1)" || ok "runner, output already there: the claim is taken back"
[ -e "$RUN/exit_code" ] && bad "runner, output already there: no exit status is published" "exit_code written" || ok "runner, output already there: no exit status is published"
assert_eq "runner, output already there: no read" 0 "$(reads)"
teardown

# spec-example: dropbox-local-files / a home folder whose path a shell may read differently is not handed to Terminal
setup
BSHOME="$T/ho\\me"
mkdir -p "$BSHOME/Library/CloudStorage/Dropbox"
head -c 100 /dev/zero > "$BSHOME/Library/CloudStorage/Dropbox/a.pdf"
printf '%s\t%s\n' "a.pdf" dataless >> "$STUB_STATE/flags"
OUT="$(HOME="$BSHOME" /bin/bash "$SCRIPT" download-via-terminal "$BSHOME/Library/CloudStorage/Dropbox" 2>"$T/stderr")"; rc=$?
assert_eq  "backslash in the home path: exit status" 1 "$rc"
assert_has "backslash in the home path: says so" "the home folder's path holds a backslash" "$(cat "$T/stderr")"
assert_has "backslash in the home path: Terminal was not asked" "Terminal was not asked" "$(cat "$T/stderr")"
assert_eq  "backslash in the home path: nothing printed" "" "$OUT"
assert_eq  "backslash in the home path: no Terminal call" 0 "$(terminal_calls)"
assert_eq  "backslash in the home path: no run left" "" "$(ls -A "$BSHOME/.local/state/mac-dropbox/runs" 2>/dev/null | grep -vx lock)"
# With nothing to download there is nothing to hand over, and the path does not matter.
: > "$STUB_STATE/flags"
OUT="$(HOME="$BSHOME" /bin/bash "$SCRIPT" download-via-terminal "$BSHOME/Library/CloudStorage/Dropbox" 2>/dev/null)"; rc=$?
assert_eq  "backslash in the home path: nothing to download is not refused" "0 online_only=0" "$rc $OUT"
# An exclamation mark, which an interactive tcsh reads inside single quotes.
EXHOME="$T/ho!me"
mkdir -p "$EXHOME/Library/CloudStorage/Dropbox"
head -c 100 /dev/zero > "$EXHOME/Library/CloudStorage/Dropbox/a.pdf"
printf '%s\t%s\n' "a.pdf" dataless >> "$STUB_STATE/flags"
OUT="$(HOME="$EXHOME" /bin/bash "$SCRIPT" download-via-terminal "$EXHOME/Library/CloudStorage/Dropbox" 2>"$T/stderr")"; rc=$?
assert_eq  "exclamation mark in the home path: refused, no Terminal call" "1 0" "$rc $(terminal_calls)"
assert_has "exclamation mark in the home path: says so" "an exclamation mark" "$(cat "$T/stderr")"
# The same folder under a home path without one is handed over: the fixture is otherwise fine.
mkfile a.pdf 100 ""
printf '%s\t%s\n' "b.pdf" dataless >> "$STUB_STATE/flags"
head -c 100 /dev/zero > "$DBX/b.pdf"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"; rc=$?
assert_eq  "backslash in the home path: without one the run is handed over" "0 1" "$rc $(terminal_calls)"
teardown

# spec-example: dropbox-local-files / a refusal stays one line with xpg_echo
# bash is started with xpg_echo set (through BASH_ENV), where echo turns a backslash and an
# n into a line break; the path that does not exist holds exactly those two characters.
setup
echo 'shopt -s xpg_echo' > "$T/xpg.sh"
ERR="$(BASH_ENV="$T/xpg.sh" /bin/bash "$SCRIPT" local-status "$DBX/no\\nstopped=timeouts" 2>&1 >/dev/null)"; rc=$?
assert_eq  "xpg_echo: exit status" 1 "$rc"
assert_eq  "xpg_echo: one line on stderr" 1 "$(printf '%s\n' "$ERR" | grep -c '')"
assert_has "xpg_echo: the two characters are printed as they are" 'no\nstopped=timeouts' "$ERR"
teardown

# --- verify round 7 of #36 ---

# spec-example: dropbox-local-files / an interruption while a result is being printed keeps the run
# The result is larger than a pipe holds and nobody reads it: the write stops halfway. TERM
# ends it there, and the run is as it was.
setup
finished_run
head -c 1000000 /dev/zero | tr '\0' 'y' > "$RUN/output"
cp "$RUN/output" "$T/output.before"
perl -MPOSIX=:sys_wait_h -e '
  $SIG{ALRM} = sub { exit 7 }; alarm 20;
  pipe(my $r, my $w) or die;
  my $pid = fork();
  if (!$pid) { close($r); open(STDOUT, ">&", $w) or die; exec @ARGV or die }
  close($w);
  # The start of the result has come through: it is printing. Nothing more is read.
  my $head = ""; while (length($head) < 12) { sysread($r, $head, 12 - length($head), length($head)) or exit 5 }
  exit 6 unless $head eq "started=yes\n";
  sleep 1;
  exit 4 if waitpid($pid, WNOHANG) > 0;
  kill "TERM", $pid;
  for (1 .. 30) { if (waitpid($pid, WNOHANG) > 0) { exit(($? & 127) == 15 ? 0 : 3) } select(undef, undef, undef, 0.1) }
  kill "KILL", $pid; waitpid($pid, 0); exit 1' \
  "$DROPBOX_FIX_TOOL" result test0001 2>/dev/null; rc=$?
assert_eq "interrupted while printing: it was printing, and TERM ends it" 0 "$rc"
assert_eq "interrupted while printing: the run is whole" "claim exit_code mac-dropbox-run messages output" "$(ls -A "$RUN" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
/bin/bash "$SCRIPT" terminal-result test0001 > "$T/stdout" 2>/dev/null; rc=$?
assert_eq "interrupted while printing: read again, exit status" 0 "$rc"
assert_eq "interrupted while printing: read again, the whole output" "$(shasum < "$T/output.before")" \
  "$(sed -n '/^--- download output ---$/,/^--- download messages ---$/p' "$T/stdout" | sed '1d;$d' | tr -d '\n' | shasum)"
teardown

# spec-example: dropbox-local-files / the runner takes back only what it made
# The temporary names the runner could use are taken as well: none of them is touched.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
RUN="$(runs_dir)/$(run_id_of)"
mkdir "$RUN/pid" "$RUN/exit_code"
echo "kept 1" > "$RUN/pid.tmp"
echo "kept 2" > "$RUN/exit_code.tmp"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq "runner, temporary names taken: exit status" 8 "$rc"
assert_eq "runner, temporary names taken: both files are as they were" "kept 1 kept 2" "$(cat "$RUN/pid.tmp" "$RUN/exit_code.tmp" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
assert_eq "runner, temporary names taken: nothing of its own is left" "no no no" \
  "$(for f in claim output messages; do { [ -e "$RUN/$f" ] || [ -L "$RUN/$f" ]; } && printf 'yes ' || printf 'no '; done | sed 's/ $//')"
teardown

# spec-example: dropbox-local-files / a runner that cannot open its files gives the run back
# messages is taken by a file that was already there: the download cannot be started and the
# refusal cannot be written. The claim and the process id are taken back, so that the run can
# still be cancelled.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
ID="$(run_id_of)"; RUN="$(runs_dir)/$ID"
echo "here before" > "$RUN/messages"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq "runner, messages taken: exit status" 8 "$rc"
assert_eq "runner, messages taken: the file is as it was" "here before" "$(cat "$RUN/messages" 2>/dev/null)"
assert_eq "runner, messages taken: no claim, process id, output or status is left" "no no no no" \
  "$(for f in claim pid output exit_code; do { [ -e "$RUN/$f" ] || [ -L "$RUN/$f" ]; } && printf 'yes ' || printf 'no '; done | sed 's/ $//')"
assert_eq "runner, messages taken: no read" 0 "$(reads)"
OUT="$(/bin/bash "$SCRIPT" terminal-result "$ID" 2>/dev/null)"; rc=$?
assert_eq "runner, messages taken: reported as not started" "0 no no" "$rc $(sig started) $(sig finished)"
OUT="$(/bin/bash "$SCRIPT" terminal-cancel "$ID" 2>/dev/null)"; rc=$?
assert_eq "runner, messages taken: it can be cancelled" "0 yes" "$rc $(sig cancelled)"
assert_eq "runner, messages taken: nothing is left" "" "$(runs_left)"
teardown

# spec-example: dropbox-local-files / progress stays one line per file with xpg_echo
setup
mkfile 'a\nb.pdf' 1000 dataless
echo on > "$STUB_STATE/policy"
echo 'shopt -s xpg_echo' > "$T/xpg.sh"
ERR="$(BASH_ENV="$T/xpg.sh" /bin/bash "$SCRIPT" download "$DBX" 2>&1 >/dev/null)"
assert_has "xpg_echo, progress: the name is printed as it is" 'pass 1, file 1/1: a\nb.pdf' "$ERR"
teardown

# spec-example: dropbox-local-files / a reader that has gone away is a result that cannot be written
# The pipe's reader has ended before the summary is written, and SIGPIPE has its default action.
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
perl -e '
  pipe(my $r, my $w) or die;
  $SIG{PIPE} = "DEFAULT";
  my $pid = fork();
  if (!$pid) { close($r); open(STDOUT, ">&", $w) or die; exec @ARGV or die }
  close($r); close($w); waitpid($pid, 0);
  exit(($? & 127) ? 128 + ($? & 127) : $? >> 8)' \
  /bin/bash "$SCRIPT" download "$DBX" 2>"$T/stderr"; rc=$?
assert_eq  "reader gone: exit status" 1 "$rc"
assert_has "reader gone: says the result is unknown" "could not write the result" "$(tail -n 1 "$T/stderr")"
teardown

# --- verify round 8 of #36 ---

# spec-example: dropbox-local-files / a refusal touches nothing that was there
setup
mkfile a.pdf 1000 dataless
echo on > "$STUB_STATE/policy"
OUT="$(/bin/bash "$SCRIPT" download-via-terminal "$DBX" 2>/dev/null)"
ID="$(run_id_of)"; RUN="$(runs_dir)/$ID"
chmod 600 "$RUN/pause"; echo "not a number" > "$RUN/pause"
mkdir "$RUN/exit_code"; echo "kept" > "$RUN/exit_code.tmp"
( cd / && "$DROPBOX_FIX_TOOL" run "$RUN" ) >/dev/null 2>&1; rc=$?
assert_eq "refusal, status name taken: exit status" 8 "$rc"
assert_eq "refusal, status name taken: the temporary file is as it was" "kept" "$(cat "$RUN/exit_code.tmp" 2>/dev/null)"
assert_eq "refusal, status name taken: the run is given back" "no no no no" \
  "$(for f in claim pid output messages; do { [ -e "$RUN/$f" ] || [ -L "$RUN/$f" ]; } && printf 'yes ' || printf 'no '; done | sed 's/ $//')"
teardown

# spec-example: dropbox-local-files / an empty process id is none
setup
mkrun
ln -s runner "$RUN/claim"
: > "$RUN/pid"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>"$T/stderr")"; rc=$?
assert_eq  "empty pid, result: exit status and output" "1 " "$rc $OUT"
assert_has "empty pid, result: nothing is running it" "nothing is running it" "$(cat "$T/stderr")"
/bin/bash "$SCRIPT" terminal-cancel test0001 >/dev/null 2>"$T/stderr"
assert_has "empty pid, cancel: what is left is removed" "was removed" "$(cat "$T/stderr")"
assert_eq  "empty pid, cancel: no run left" "" "$(runs_left)"
teardown

# spec-example: dropbox-local-files / a probe that is denied says nothing
# Process 1 belongs to root: kill -0 is denied, which does not say that the runner is gone.
setup
mkrun
ln -s runner "$RUN/claim"
echo 1 > "$RUN/pid"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "denied probe: not reported as interrupted" "0 yes  no" "$rc $(sig started) $(sig interrupted) $(sig finished)"
teardown

# spec-example: dropbox-local-files / an empty status is none
setup
mkrun
ln -s runner "$RUN/claim"
( exit 0 ) & GONE=$!; wait "$GONE"
echo "$GONE" > "$RUN/pid"
: > "$RUN/exit_code"
OUT="$(/bin/bash "$SCRIPT" terminal-result test0001 2>/dev/null)"; rc=$?
assert_eq "empty status: reported as interrupted" "0 yes yes no" "$rc $(sig started) $(sig interrupted) $(sig finished)"

# spec-example: dropbox-local-files / a state is not held by a full stderr
# The runner is gone. First with a standard output that is read: the state has come through,
# so what holds the tool is the note. Then with one whose reader has gone: the diagnostic.
for how in read gone; do
  perl -MFcntl -MPOSIX=:sys_wait_h -e '
    my $how = shift @ARGV;
    $SIG{ALRM} = sub { exit 7 }; alarm 20;
    pipe(my $r, my $w) or die; pipe(my $or, my $ow) or die;
    my $fl = fcntl($w, F_GETFL, 0); fcntl($w, F_SETFL, $fl | O_NONBLOCK);
    while (defined(syswrite($w, "x" x 4096))) { } fcntl($w, F_SETFL, $fl);
    if ($how eq "gone") { close($or) }
    my $pid = fork();
    if (!$pid) { open(STDERR, ">&", $w) or die; open(STDOUT, ">&", $ow) or die; exec @ARGV or die }
    close($w); close($ow);
    if ($how eq "read") { my $s = ""; while ($s !~ /finished=no\n/) { sysread($or, $s, 64, length($s)) or exit 5 } }
    sleep 1;
    exit 4 if waitpid($pid, WNOHANG) > 0;
    kill "TERM", $pid;
    for (1 .. 30) { if (waitpid($pid, WNOHANG) > 0) { exit(($? & 127) == 15 ? 0 : 3) } select(undef, undef, undef, 0.1) }
    kill "KILL", $pid; waitpid($pid, 0); exit 1' \
    "$how" "$DROPBOX_FIX_TOOL" result test0001; rc=$?
  assert_eq "full stderr, standard output $how: TERM ends it" 0 "$rc"
done
teardown

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
