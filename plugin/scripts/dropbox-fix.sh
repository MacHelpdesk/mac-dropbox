#!/bin/bash
# dropbox-fix — measure why Dropbox is not syncing on this Mac, and look the result up
# in a knowledge base of known problems; also check and download online-only files.
#
#   dropbox-fix.sh probe                   print what can be measured, one signal=value per line
#   dropbox-fix.sh match [SIGNALS_FILE]    known problems these signals fit, best first
#                                          (id, evidence status, title; tab separated).
#                                          Without a file it runs the probe. Exit 3: no match.
#   dropbox-fix.sh list                    every known problem
#   dropbox-fix.sh show ID                 one problem: symptoms, cause, fixes, what does not work
#   dropbox-fix.sh validate                check problems.json and the personal additions
#   dropbox-fix.sh restart-fileproviderd   restart this user's fileproviderd, see below
#   dropbox-fix.sh local-status PATH       files under PATH, how many are online-only, their
#                                          size, the free space and whether this process may
#                                          download (materialize_policy), one key=value per line
#   dropbox-fix.sh download PATH           read every online-only file under PATH so that
#                                          File Provider downloads it, see below
#   dropbox-fix.sh download-via-terminal PATH
#                                          run download PATH in a new Terminal.app window, one
#                                          file at a time with pauses; prints run_id=ID, see below
#   dropbox-fix.sh terminal-result RUN_ID [SECONDS]
#                                          whether that run started and finished, its exit code
#                                          and output; waits up to SECONDS (default 0)
#   dropbox-fix.sh terminal-cancel RUN_ID  cancel that run if it has not started
#
# probe, match, list, show, validate and local-status read; they change nothing. probe starts
# `fileproviderctl dump` for the Dropbox provider and stops it as soon as the fields it
# needs have been printed, because a healthy domain's dump runs to millions of lines.
# It reads one domain. With more than one Dropbox domain (two linked accounts) it says
# so and reports the domain's state as unknown.
#
# restart-fileproviderd sends TERM to this user's fileproviderd and waits for launchd
# to start a new one. Every cloud folder that daemon serves (iCloud Drive, Google
# Drive, OneDrive, Dropbox) reconnects. It touches no database file and no account.
# Whether to run it is decided in the dropbox-fix skill, not here.
#
# local-status and download accept only a path inside a Dropbox folder under
# ~/Library/CloudStorage. A file is online-only when stat lists the dataless flag; its
# size is never used for that, because online-only files report their full size.
# download reads each online-only file, one at a time, so that File Provider downloads
# it; it modifies, moves and deletes nothing. It reads nothing when this process may not
# make File Provider download a file (materialize_policy off or default, exit 5): such a read fails
# at once with "Resource deadlock avoided". It refuses to start when the free space is
# smaller than the online-only total (exit 4), gives each read DROPBOX_FIX_READ_WAIT
# seconds (default 300), retries only after a pass that made a file local (at most three
# passes), and stops at once after three reads in a row time out. Files still online-only
# at the end are listed (exit 2). Whether to run it is decided in the dropbox-use skill.
#
# download reads one file at a time and waits DROPBOX_FIX_PAUSE seconds (default 0) before
# each read after the first. It notes this user's fileproviderd before the first read and
# checks it after every read and pause; when the pid changes it stops the whole run
# (stopped=fileproviderd_restarted, exit 2): on 2026-12-05 fileproviderd exited on its own
# while reads were running back to back (#34). A read that cannot be stopped also stops the
# run (stopped=read_not_stopped, exit 2). These two outrank stopped=timeouts and
# stopped=fast_failures. A list it works from that cannot be written or read in full leaves
# the result unknown: no summary, exit 1.
#
# download-via-terminal exists because a shell in a Terminal.app window can have the policy
# on while the process running this script has it off. It checks PATH and free space like
# download (exit 1, 4, 7; nothing online-only prints online_only=0 and opens nothing). Its
# contract: everything it hands over, and everything the run writes, stays in a run folder
# ~/.local/state/mac-dropbox/runs/ID that it creates, inside the runs folder; both are folders
# of this user with mode 700 and no ACL entry at all. No level from the home folder down to
# the runs folder may be a symbolic link, the physical path is what is used and handed to
# Terminal, and every folder from / down to it must be owned by this user or root, not
# writable by group or others (unless sticky) and without an ACL entry that allows anything.
# Otherwise nothing is started (exit 1). Only other accounts are guarded against; processes
# of this user are trusted. The run folder holds
# a marker, the PATH, the pause (DROPBOX_FIX_PAUSE, default 180 here), copies of this script
# and iopolicy.js and a runner of fixed content, all read-only, and Terminal is asked through
# osascript to run the runner. The AppleScript is fixed text: the runner's path is its only
# argument, quoted with `quoted form of`. osascript failing or not ending within
# DROPBOX_FIX_OSA_WAIT seconds (default 60) is exit 6. One Terminal download runs at a time:
# the runner takes the lock folder runs/lock (holding its pid and run id) and releases it
# before it publishes its exit code; another download-via-terminal (checked before the run is
# made and again just before Terminal is asked) or runner meanwhile is refused (exit 9). A lock
# whose runner is no longer running was left behind; it is never removed automatically, and
# the refusal says how to check and remove it. The runner
# and terminal-cancel both try to create the symbolic link `claim`; whichever does first
# decides whether the run starts, and a cancel claim is removed only after everything else.
# The runner keeps its work lists in the run folder, and the time of its last read in
# runs/last-read, so that the next run waits the pause after it; with no trustworthy record
# the next run waits the full pause. terminal-result reads a run
# by its ID and removes it once it has finished.
#
# The knowledge base is ../data/problems.json. A person's own additions go in
# ~/.config/mac-dropbox/problems.local.json (before 0.7.0: ~/.config/mac-dropbox-fix/); see README.md.

set -u

case "$0" in */*) HERE="${0%/*}" ;; *) HERE=. ;; esac
HERE="$(CDPATH= cd -P -- "$HERE" && pwd -P && printf x)" || exit 1
HERE="${HERE%x}"
HERE="${HERE%$'\n'}"
KB="${DROPBOX_FIX_KB:-$HERE/../data/problems.json}"
if [ -n "${DROPBOX_FIX_LOCAL_KB:-}" ]; then
  LOCAL_KB="$DROPBOX_FIX_LOCAL_KB"
elif [ ! -e "$HOME/.config/mac-dropbox/problems.local.json" ] && [ -e "$HOME/.config/mac-dropbox-fix/problems.local.json" ]; then
  # the plugin was called mac-dropbox-fix before 0.7.0; read the old folder until it is moved
  LOCAL_KB="$HOME/.config/mac-dropbox-fix/problems.local.json"
else
  LOCAL_KB="$HOME/.config/mac-dropbox/problems.local.json"
fi
KBJS="$HERE/kb.js"
IOPOLICY_JS="$HERE/iopolicy.js"

PROVIDER="com.getdropbox.dropbox.fileprovider"
EXTENSION_PATTERN='DropboxFileProvider\.appex/Contents/MacOS/DropboxFileProvider'
DOMAINS_PLIST="${DROPBOX_FIX_DOMAINS_PLIST:-$HOME/Library/Application Support/FileProvider/$PROVIDER/Domains.plist}"
DUMP_WAIT="${DROPBOX_FIX_DUMP_WAIT:-20}"
RESTART_WAIT="${DROPBOX_FIX_RESTART_WAIT:-30}"
DUMP_LINES=400
READ_WAIT="${DROPBOX_FIX_READ_WAIT:-300}"
KILL_WAIT="${DROPBOX_FIX_KILL_WAIT:-5}"
OSA_WAIT="${DROPBOX_FIX_OSA_WAIT-60}"
SELF="$HERE/${0##*/}"
RUN_MARKER="mac-dropbox-run"
RUNS_REL=".local/state/mac-dropbox/runs"
SAFE_CHARS="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"

ME="$(id -u)"
TMPD=""
DUMP_PID=""
DUMP_RESULT=""
READ_PID=""
OSA_PID=""
LAUNCH_RUN=""
LAUNCH_ID=""

# DUMP_PID, READ_PID and TMPD are set in this shell, never in a subshell, so this sees them.
cleanup() {
  if [ -n "$DUMP_PID" ]; then kill "$DUMP_PID" 2>/dev/null; fi
  if [ -n "$READ_PID" ]; then kill -9 "$READ_PID" 2>/dev/null; fi
  if [ -n "$OSA_PID" ]; then kill -9 "$OSA_PID" 2>/dev/null; fi
  # Interrupted while asking Terminal: the Apple event may already be on its way. Cancel the
  # run when it has not started; otherwise print its id so that it can still be read.
  if [ -n "$LAUNCH_RUN" ]; then
    if claim_cancel "$LAUNCH_RUN"; then
      remove_run "$LAUNCH_RUN"
      echo "interrupted while asking Terminal; the run was cancelled" >&2
    else
      echo "run_id=$LAUNCH_ID"
      echo "interrupted while asking Terminal; the run may have started: read it with terminal-result" >&2
    fi
  fi
  if [ -n "$TMPD" ]; then rm -rf "$TMPD"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

need_tmpd() {
  [ -n "$TMPD" ] && return 0
  TMPD="$(mktemp -d)" || exit 1
}

# The header up to the end of the subcommand list: everything before its second
# comment line that holds only "#", so adding a subcommand needs no line numbers here.
usage() {
  awk 'NR == 1 { next } $0 == "#" { if (++n == 2) exit } { print }' "$0" \
    | sed 's/^# \{0,1\}//' >&2
  exit 64
}

kb() { # command [arg]
  osascript -l JavaScript "$KBJS" "$1" "$KB" "$LOCAL_KB" ${2+"$2"}
}

state_of() { # prints running or not_running for the pgrep arguments given
  if pgrep -u "$ME" "$@" >/dev/null 2>&1; then echo running; else echo not_running; fi
}

# True once the dump holds the fields the probe reads, in complete lines. A dump cut in
# the middle of a line (no newline at the end) is not complete yet.
dump_has_fields() {
  [ -s "$TMPD/dump.raw" ] || return 1
  [ -z "$(tail -c 1 "$TMPD/dump.raw")" ] || return 1
  LC_ALL=C grep -q -e 'total-indexable-count' -e '== CloudStorage xattrs ==' "$TMPD/dump.raw"
}

# Runs the dump in the background and ends it once the Dropbox domain has been
# printed. Piping the dump into a reader that exits early does not stop
# fileproviderctl, so it is ended explicitly. Leaves the text, without colour codes,
# in $TMPD/dump.txt and sets DUMP_RESULT:
#   ok           the dump got as far as the fields, and lists the Dropbox provider
#   no_provider  the dump got that far, and does not list the Dropbox provider
#   failed       the dump command exited with an error
#   timeout      the fields were not printed within DUMP_WAIT seconds, whatever else was
# Must be called directly, not in $(...): it sets DUMP_PID for cleanup.
read_dump() {
  local waited=0 ended="" status=0 esc
  fileproviderctl dump "$PROVIDER" > "$TMPD/dump.raw" 2>/dev/null &
  DUMP_PID=$!
  while :; do
    if dump_has_fields; then
      ended=fields
      break
    fi
    if ! kill -0 "$DUMP_PID" 2>/dev/null; then
      ended=exit
      break
    fi
    [ "$waited" -ge "$DUMP_WAIT" ] && break
    sleep 1
    waited=$((waited + 1))
  done
  if [ "$ended" = exit ]; then
    wait "$DUMP_PID" 2>/dev/null
    status=$?
  else
    kill "$DUMP_PID" 2>/dev/null
    wait "$DUMP_PID" 2>/dev/null
  fi
  DUMP_PID=""

  esc="$(printf '\033')"
  head -n "$DUMP_LINES" "$TMPD/dump.raw" 2>/dev/null | LC_ALL=C sed "s/${esc}\[[0-9;]*m//g" > "$TMPD/dump.txt"

  if [ -z "$ended" ]; then
    DUMP_RESULT=timeout
  elif [ "$ended" = exit ] && [ "$status" -ne 0 ]; then
    DUMP_RESULT=failed
  elif LC_ALL=C grep -q "^${PROVIDER}\$" "$TMPD/dump.txt"; then
    DUMP_RESULT=ok
  else
    DUMP_RESULT=no_provider
  fi
}

# How many domains Dropbox has registered: the top-level keys of its Domains.plist,
# leaving out the hidden default domain that every provider has. Prints nothing when
# the file cannot be read.
domain_count() {
  local tab n
  [ -r "$DOMAINS_PLIST" ] || return 0
  tab="$(printf '\t')"
  n="$(plutil -convert xml1 -o - "$DOMAINS_PLIST" 2>/dev/null | LC_ALL=C grep "^${tab}<key>" \
        | LC_ALL=C grep -vc '<key>NSFileProviderDomainDefaultIdentifier</key>')"
  case "$n" in
    ''|*[!0-9]*) ;;
    *) echo "$n" ;;
  esac
}

# The first domain that is not the hidden default one, up to the end of its indexer
# fields. Structural words in this dump (alive, unable to startup, needs-auth, ...)
# and the value of last-drop-reason are not translated. The descriptions inside
# NSError lines are, and are never parsed.
domain_section() {
  LC_ALL=C awk '
    /^== CloudStorage xattrs ==/ { exit }
    !inside && /^domain: / && !/\(default\)/ { inside = 1 }
    inside { print }
    inside && /total-indexable-count/ { exit }
  ' "$TMPD/dump.txt"
}

field() { # label, read from $TMPD/domain.txt
  LC_ALL=C sed -n "s/^ *$1: *//p" "$TMPD/domain.txt" | head -1
}

yes_no() {
  case "$1" in
    yes|no) echo "$1" ;;
    *)      echo unknown ;;
  esac
}

probe() {
  local state startup reason dropped pending total stray count

  need_tmpd

  echo "dropbox_app=$(state_of -x Dropbox)"
  echo "dropbox_extension=$(state_of -f "$EXTENSION_PATTERN")"
  echo "fileproviderd=$(state_of -x fileproviderd)"
  stray="$(pgrep -u "$ME" -f 'sqlite3.*nucleus\.sqlite3' 2>/dev/null | grep -c .)"
  echo "stray_sqlite3=${stray:-0}"

  count="$(domain_count)"
  [ -n "$count" ] && echo "domain_count=$count"

  read_dump
  echo "dump_result=$DUMP_RESULT"

  # From here on, a value that was not read is reported as unknown or left out.
  case "$DUMP_RESULT" in
    timeout|failed)
      echo "domain_state=unknown"
      return 0 ;;
  esac
  if [ -n "$count" ] && [ "$count" -gt 1 ]; then
    echo "domain_state=unknown"
    return 0
  fi

  domain_section > "$TMPD/domain.txt"
  if [ ! -s "$TMPD/domain.txt" ]; then
    echo "domain_state=absent"
    return 0
  fi

  if LC_ALL=C grep -q 'unable to startup' "$TMPD/domain.txt"; then
    state=startup_failed
  elif LC_ALL=C grep -q '^ *alive (' "$TMPD/domain.txt"; then
    state=alive
  elif LC_ALL=C grep -q 'no process observed' "$TMPD/domain.txt"; then
    state=no_process
  else
    state=unknown
  fi
  echo "domain_state=$state"

  case "$state" in
    startup_failed)
      if LC_ALL=C grep -q 'SqliteErrorDomain 5[^0-9]' "$TMPD/domain.txt"; then
        startup=sqlite_locked
      else
        startup=other
      fi
      echo "domain_startup_error=$startup" ;;
    alive|no_process)
      echo "domain_startup_error=none" ;;
  esac

  echo "needs_auth=$(yes_no "$(field needs-auth)")"
  echo "index_dropped=$(yes_no "$(field index-is-dropped)")"

  reason="$(field last-drop-reason)"
  if [ -z "$reason" ]; then
    echo "sync_anchor_drop=unknown"
  elif printf '%s' "$reason" | LC_ALL=C grep -qi 'sync anchor'; then
    echo "sync_anchor_drop=yes"
  else
    echo "sync_anchor_drop=no"
  fi
  [ -n "$reason" ] && echo "last_drop_reason=$reason"
  dropped="$(field last-drop-date)"
  [ -n "$dropped" ] && echo "last_drop_date=$dropped"

  pending="$(field pending-indexable-count | LC_ALL=C sed 's/^\([0-9][0-9]*\) .*/\1/')"
  total="$(field total-indexable-count | LC_ALL=C sed 's/^\([0-9][0-9]*\) .*/\1/')"
  case "$pending" in ''|*[!0-9]*) ;; *) echo "pending_indexable=$pending" ;; esac
  case "$total"   in ''|*[!0-9]*) ;; *) echo "total_indexable=$total" ;; esac
  return 0
}

# stat prints "SIZE FLAGS" for '%z %Sf'; FLAGS is "-" when a file has none. File
# Provider marks a file that is not on this Mac with the dataless flag, and such a file
# still reports its full size, so the size never decides whether a file is local.
dataless_in() { # stat line
  case ",${1#* }," in *,dataless,*) return 0 ;; esac
  return 1
}

# 0 online-only, 1 local, 2 the flags could not be read (counted as still online-only).
is_online() { # file
  local line
  line="$(stat -f '%z %Sf' "$1" 2>/dev/null)" || return 2
  dataless_in "$line"
}

# Counts the regular files under a path, sorted, and finds the online-only ones. Writes
# them NUL-separated to $TMPD/online and sets FILES, ONLINE and ONLINE_BYTES. find runs
# without -L, so a symlink inside the folder is not followed out of it.
# Must be called directly, not in $(...).
scan() { # path
  local f line size frc src listed
  FILES=0
  ONLINE=0
  ONLINE_BYTES=0
  SCAN_ERRORS=0
  # The scan is incomplete when listing fails in any way: find exits non-zero or prints
  # anything (one error for the whole listing, however many lines it printed), sorting
  # fails, a list file cannot be written or read in full, or a file's flags cannot be read
  # (one error per file). A partial scan is never reported as "nothing online-only" (#33).
  if ! : > "$TMPD/online"; then SCAN_ERRORS=1; return 0; fi
  find "$1" -type f -print0 >"$TMPD/files.raw" 2>"$TMPD/find.err"
  frc=$?
  if [ "$frc" -ne 0 ] || [ ! -f "$TMPD/find.err" ] || [ -s "$TMPD/find.err" ]; then
    SCAN_ERRORS=1
  fi
  LC_ALL=C sort -z -T "$TMPD" <"$TMPD/files.raw" >"$TMPD/files"
  src=$?
  if [ "$src" -ne 0 ]; then SCAN_ERRORS=$((SCAN_ERRORS + 1)); return 0; fi
  listed="$(count_entries "$TMPD/files")" || { SCAN_ERRORS=$((SCAN_ERRORS + 1)); return 0; }
  exec 3< "$TMPD/files" || { SCAN_ERRORS=$((SCAN_ERRORS + 1)); return 0; }
  f=""
  while IFS= read -r -d '' f <&3; do
    FILES=$((FILES + 1))
    line="$(stat -f '%z %Sf' "$f" 2>/dev/null)" || { SCAN_ERRORS=$((SCAN_ERRORS + 1)); continue; }
    dataless_in "$line" || continue
    size="${line%% *}"
    case "$size" in ''|*[!0-9]*) size=0 ;; esac
    ONLINE=$((ONLINE + 1))
    ONLINE_BYTES=$((ONLINE_BYTES + size))
    printf '%s\0' "$f" >> "$TMPD/online" || SCAN_ERRORS=$((SCAN_ERRORS + 1))
  done
  exec 3<&-
  # A read that stopped early looks like the end of the list: compare with the count, and
  # a last entry without its NUL is left in f.
  [ -z "$f" ] || SCAN_ERRORS=$((SCAN_ERRORS + 1))
  [ "$FILES" -eq "$listed" ] || SCAN_ERRORS=$((SCAN_ERRORS + 1))
  [ "$(count_entries "$TMPD/online" 2>/dev/null)" = "$ONLINE" ] || SCAN_ERRORS=$((SCAN_ERRORS + 1))
  return 0
}

# The number of NUL-terminated entries in a list file. Fails, printing nothing, when the
# file cannot be read or counted; every step's status is checked, not only the last one's.
count_entries() { # file
  local n
  [ -f "$1" ] && [ -r "$1" ] || return 1
  tr -cd '\000' < "$1" > "$1.nul" || { rm -f "$1.nul"; return 1; }
  n="$(wc -c < "$1.nul")" || { rm -f "$1.nul"; return 1; }
  rm -f "$1.nul"
  n="${n//[[:space:]]/}"
  case "$n" in ''|*[!0123456789]*) return 1 ;; esac
  printf '%s\n' "$n"
}

# Free space on the volume holding a path, in bytes: the Available column of df's
# single data line, in 1024-byte units. Prints nothing when it cannot be read.
free_bytes() { # path
  local kb
  kb="$(df -Pk "$1" 2>/dev/null | awk 'NR == 2 { print $4 }')"
  case "$kb" in ''|*[!0-9]*) return 0 ;; esac
  echo $((kb * 1024))
}

# Sets DBX_PHYS to the physical path (symlinks resolved) of a file or folder that lies inside a
# Dropbox folder under ~/Library/CloudStorage. Anything else is refused with one reason
# line on stderr and status 1, before anything under it is read. A file given directly
# must not be a symlink: reading it would read whatever it points to. No command
# substitution touches the path, so a name ending in a newline keeps it (#33).
physical_dir() { # folder: sets PHYS_DIR, keeping trailing newlines
  local d
  # cd treats a lone "-" as OLDPWD even after --, so a relative folder gets a ./ prefix.
  case "$1" in /*) d="$1" ;; *) d="./$1" ;; esac
  PHYS_DIR="$(CDPATH= cd -P -- "$d" 2>/dev/null && pwd -P && printf x)" || return 1
  PHYS_DIR="${PHYS_DIR%x}"
  PHYS_DIR="${PHYS_DIR%$'\n'}"
}

dropbox_path() { # path
  local p="$1" dir name root rest
  DBX_PHYS=""
  if [ -d "$p" ]; then
    physical_dir "$p" || { echo "cannot enter $p" >&2; return 1; }
    DBX_PHYS="$PHYS_DIR"
  elif [ -f "$p" ] && [ ! -L "$p" ]; then
    case "$p" in */*) dir="${p%/*}"; [ -n "$dir" ] || dir=/ ;; *) dir=. ;; esac
    name="${p##*/}"
    physical_dir "$dir" || { echo "cannot enter the folder of $p" >&2; return 1; }
    DBX_PHYS="${PHYS_DIR%/}/$name"
  elif [ -L "$p" ]; then
    echo "refusing a symlink to a file: $p" >&2; return 1
  else
    echo "no such file or folder: $p" >&2; return 1
  fi
  physical_dir "$HOME/Library/CloudStorage" \
    || { echo "there is no ~/Library/CloudStorage on this Mac" >&2; return 1; }
  root="$PHYS_DIR"
  case "$DBX_PHYS" in
    "$root"/*) ;;
    *) echo "not inside a Dropbox folder under ~/Library/CloudStorage: $p" >&2; return 1 ;;
  esac
  rest="${DBX_PHYS#"$root"/}"
  case "${rest%%/*}" in
    Dropbox*) ;;
    *) echo "not inside a Dropbox folder under ~/Library/CloudStorage: $p" >&2; return 1 ;;
  esac
  return 0
}

# Whether this process may make File Provider download a file: the value iopolicy.js
# prints (default, off, on). Anything else, or a failed run, is "unknown". The policy is
# inherited, so osascript reports the value of the shell running this script.
materialize_policy() {
  local v
  v="$(osascript -l JavaScript "$IOPOLICY_JS" 2>/dev/null)" || v=""
  case "$v" in
    default|off|on) printf '%s\n' "$v" ;;
    *) echo unknown ;;
  esac
}

local_status() { # path
  local free phys
  [ -n "${1:-}" ] || usage
  dropbox_path "$1" || exit 1
  phys="$DBX_PHYS"
  need_tmpd
  scan "$phys"
  free="$(free_bytes "$phys")"
  echo "files=$FILES"
  echo "online_only=$ONLINE"
  echo "online_only_bytes=$ONLINE_BYTES"
  [ "$SCAN_ERRORS" -gt 0 ] && echo "scan_errors=$SCAN_ERRORS"
  [ -n "$free" ] && echo "free_bytes=$free"
  echo "materialize_policy=$(materialize_policy)"
  return 0
}

# A file's path as printed in online_only_file= lines: relative to the PATH given, or
# its own name when PATH was that file. Control characters (0x01-0x1F, 0x7F) become
# "?", so a file name cannot add lines to the output; those bytes never occur inside a
# multi-byte UTF-8 character, so non-ASCII names print unchanged.
relative() { # file, physical path
  if [ "$1" = "$2" ]; then printf '%s' "${1##*/}"; else printf '%s' "${1#"$2"/}"; fi \
    | LC_ALL=C tr '\001-\037\177' '?'
}

# Ends the read in READ_PID: TERM, a bounded wait, then KILL. A read blocked on an
# online-only file may not end at once, so this never waits without a limit. Sets
# READ_STUCK to 1 when even KILL does not end it; the caller then reads no further file.
stop_read() {
  local n=0
  kill "$READ_PID" 2>/dev/null
  while kill -0 "$READ_PID" 2>/dev/null && [ "$n" -lt "$KILL_WAIT" ]; do
    sleep 1
    n=$((n + 1))
  done
  if kill -0 "$READ_PID" 2>/dev/null; then
    kill -9 "$READ_PID" 2>/dev/null
    sleep 1
  fi
  READ_STUCK=0
  if kill -0 "$READ_PID" 2>/dev/null; then
    echo "a read could not be stopped (pid $READ_PID); no further file will be read" >&2
    READ_STUCK=1
  else
    wait "$READ_PID" 2>/dev/null
  fi
  READ_PID=""
}

# Reads one file in the background so that File Provider downloads it, and stops the
# read after READ_WAIT seconds. Returns 0 when the read finished, 1 when it failed, 2 when
# it was stopped, and 3 when it could not be stopped. dd's standard output and error go to
# /dev/null, so a read left behind holds no pipe of the caller. Must be called directly,
# not in $(...): it sets READ_PID.
read_one() { # file
  local waited=0 status
  dd if="$1" of=/dev/null bs=1048576 </dev/null >/dev/null 2>&1 &
  READ_PID=$!
  while kill -0 "$READ_PID" 2>/dev/null; do
    if [ "$waited" -ge "$READ_WAIT" ]; then
      stop_read
      [ "$READ_STUCK" -eq 1 ] && return 3
      return 2
    fi
    sleep 1
    waited=$((waited + 1))
  done
  wait "$READ_PID" 2>/dev/null
  status=$?
  READ_PID=""
  [ "$status" -eq 0 ] || return 1
  return 0
}

# This user's fileproviderd pid, or nothing.
fpd_pid() {
  pgrep -u "$ME" -x fileproviderd 2>/dev/null | head -1
}

# Sets stopped to a reason unless a higher-ranked one is already set: a restart of
# fileproviderd outranks a read that could not be stopped, which outranks timeouts and
# fast failures. The skill stops the whole flow on the first two, never retries them.
stop_rank() {
  case "$1" in
    fileproviderd_restarted) echo 3 ;;
    read_not_stopped) echo 2 ;;
    '') echo 0 ;;
    *) echo 1 ;;
  esac
}
set_stopped() { # reason
  [ "$(stop_rank "$1")" -gt "$(stop_rank "${stopped:-}")" ] && stopped="$1"
  return 0
}

# Sets stopped=fileproviderd_restarted when fileproviderd's pid is no longer FPD0. Without
# a pid at the start there is nothing to compare, and this check does nothing.
fpd_check() {
  local now
  [ -n "$FPD0" ] || return 0
  now="$(fpd_pid)"
  if [ "$now" != "$FPD0" ]; then
    set_stopped fileproviderd_restarted
    echo "fileproviderd changed (pid $FPD0 -> ${now:-none}) during the download; stopped before reading another file. Check Dropbox before going on" >&2
  fi
}

# Only a download run by the Terminal runner keeps the time of its reads: the runner sets
# DROPBOX_FIX_RUN_DIR to its run folder, and the record goes to last-read in the runs folder
# that holds it, so a second run waits the pause after the first run's last read. Before its
# first read a run writes "pending" there and after every read the time; a run that ends in
# the middle therefore leaves "pending". Only a record that is a number not in the future is
# trusted: no record, "pending", anything else, or a clock that went back means the full
# pause. One second is added for the rounding of date +%s. A record that cannot be written
# is removed; when it cannot be removed either, the run stops (exit 1) before reading more.
LAST_READ=""
mark_last_read() { # value
  [ -n "$LAST_READ" ] || return 0
  if printf '%s\n' "$1" > "$LAST_READ.tmp" 2>/dev/null && mv -f "$LAST_READ.tmp" "$LAST_READ" 2>/dev/null; then
    return 0
  fi
  rm -f "$LAST_READ.tmp" "$LAST_READ" 2>/dev/null
  if [ -e "$LAST_READ" ] || [ -L "$LAST_READ" ]; then
    echo "could not record the time of the reads nor remove the old record ($LAST_READ); stopping, the result is unknown" >&2
    exit 1
  fi
  echo "could not record the time of the reads; the next run will wait the full pause" >&2
}
# Returns 0 when it waited, 1 when it did not.
wait_since_last_read() {
  local last="" now left
  [ -n "$LAST_READ" ] && [ "$PAUSE" -gt 0 ] || return 1
  left="$PAUSE"
  if [ -f "$LAST_READ" ] && [ ! -L "$LAST_READ" ]; then
    IFS= read -r last < "$LAST_READ" 2>/dev/null || last=""
  fi
  case "$last" in
    [0-9]*)
      case "$last" in *[!0123456789]*) ;; *)
        now="$(date +%s)"
        case "$now" in ''|*[!0123456789]*) ;; *)
          if [ "$now" -ge "$((10#$last))" ]; then
            left=$((10#$last + PAUSE + 1 - now))
            [ "$left" -gt "$PAUSE" ] && left="$PAUSE"
          fi ;;
        esac ;;
      esac ;;
  esac
  [ "$left" -gt 0 ] || return 1
  echo "  pausing ${left}s since the last read of an earlier run" >&2
  sleep "$left" || { echo "the pause was cut short; nothing more was read" >&2; exit 1; }
  return 0
}

# Prints one line of download's result; a line that cannot be written leaves the result
# unknown, which is exit 1.
say() {
  printf '%s\n' "$1" || { echo "could not write the result; the result is unknown, run local-status" >&2; exit 1; }
}

download() { # path
  local phys f remaining pass made free timeouts stopped="" n i seen t0 rc first o took
  local lines=""
  [ -n "${1:-}" ] || usage
  PAUSE="${DROPBOX_FIX_PAUSE-0}"
  case "$PAUSE" in
    [0-9]|[0-9][0-9]|[0-9][0-9][0-9]|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9][0-9][0-9]) PAUSE=$((10#$PAUSE)) ;;
    *) echo "DROPBOX_FIX_PAUSE must be a whole number of seconds (1 to 5 digits)" >&2; usage ;;
  esac
  dropbox_path "$1" || exit 1
  phys="$DBX_PHYS"
  if [ -n "${DROPBOX_FIX_RUN_DIR:-}" ]; then
    # Run by the Terminal runner: every working file stays in its run folder.
    TMPD="$DROPBOX_FIX_RUN_DIR/work"
    ( umask 077; /bin/mkdir -- "$TMPD" ) || { echo "could not create $TMPD" >&2; TMPD=""; exit 1; }
    LAST_READ="${DROPBOX_FIX_RUN_DIR%/*}/last-read"
  else
    need_tmpd
  fi
  scan "$phys"
  if [ "$SCAN_ERRORS" -gt 0 ]; then
    echo "could not read every file under the path ($SCAN_ERRORS error(s): a subfolder that cannot be listed, a list that could not be written or read, or a file whose flags cannot be read); nothing was read" >&2
    exit 7
  fi
  if [ "$ONLINE" -eq 0 ]; then
    say "online_only=0"
    return 0
  fi
  # With the policy off, the kernel refuses every read of an online-only file with
  # EDEADLK instead of asking File Provider for it, so reading would only fail. default
  # follows the system default, which man getiopolicy_np gives as off. This check runs
  # before the free-space check.
  policy="$(materialize_policy)"
  case "$policy" in
    off|default)
      say "materialize_policy=$policy"
      echo "this process may not make File Provider download a file (materialize_policy=$policy): with off, reading an online-only file fails with \"Resource deadlock avoided\"; default follows the system default, off; nothing was read" >&2
      exit 5
      ;;
  esac
  free="$(free_bytes "$phys")"
  if [ -z "$free" ]; then
    echo "could not read the free space on this volume; downloading anyway" >&2
  elif [ "$free" -lt "$ONLINE_BYTES" ]; then
    echo "not enough free space: free_bytes=$free, online_only_bytes=$ONLINE_BYTES; nothing was read" >&2
    exit 4
  fi
  # Another pass runs only while fewer than three have run and the last one made a
  # file local; otherwise it would repeat the same reads. Three timed-out reads in a
  # row look like an offline Mac: the run stops at once and the rest stays unread.
  # Three reads in a row that fail within two seconds without making the file local
  # mean the reads are being refused (#6): going on would only fail every file the same way.
  if ! cp "$TMPD/online" "$TMPD/todo"; then
    echo "could not write the list of files to read (1 error); nothing was read" >&2
    exit 7
  fi
  FPD0="$(fpd_pid)"
  if wait_since_last_read; then fpd_check; fi
  [ -n "$stopped" ] || mark_last_read pending
  first=1
  pass=0
  timeouts=0
  fast=0
  while [ "$pass" -lt 3 ]; do
    pass=$((pass + 1))
    made=0
    n="$(count_entries "$TMPD/todo")" || list_failed
    i=0
    seen=0
    : > "$TMPD/next" || list_failed
    exec 3< "$TMPD/todo" || list_failed
    f=""
    while IFS= read -r -d '' f <&3; do
      seen=$((seen + 1))
      if [ -n "$stopped" ]; then
        printf '%s\0' "$f" >> "$TMPD/next" || list_failed
        continue
      fi
      i=$((i + 1))
      if [ "$first" -eq 0 ] && [ "$PAUSE" -gt 0 ]; then
        echo "  pausing ${PAUSE}s" >&2
        sleep "$PAUSE" || { echo "the pause was cut short; nothing more was read" >&2; exit 1; }
        fpd_check
        if [ -n "$stopped" ]; then
          printf '%s\0' "$f" >> "$TMPD/next" || list_failed
          continue
        fi
      fi
      first=0
      echo "pass $pass, file $i/$n: $(relative "$f" "$phys")" >&2
      t0=$SECONDS
      read_one "$f"
      rc=$?
      took=$((SECONDS - t0))
      mark_last_read "$(date +%s)"
      case "$rc" in
        0) echo "  done in ${took}s" >&2 ;;
        2) echo "  stopped after ${READ_WAIT}s" >&2 ;;
        3) echo "  could not be stopped after ${READ_WAIT}s" >&2 ;;
        *) echo "  failed after ${took}s" >&2 ;;
      esac
      [ "$rc" -eq 3 ] && set_stopped read_not_stopped
      if [ "$rc" -eq 2 ]; then timeouts=$((timeouts + 1)); else timeouts=0; fi
      still=no
      is_online "$f"; o=$?
      if [ "$o" -ne 1 ]; then
        still=yes
        printf '%s\0' "$f" >> "$TMPD/next" || list_failed
      else
        made=$((made + 1))
      fi
      # SECONDS counts whole seconds and read_one polls once a second, so in practice
      # this catches reads that end within about three seconds.
      if [ "$rc" -eq 1 ] && [ "$took" -le 2 ] && [ "$still" = yes ]; then
        fast=$((fast + 1))
      else
        fast=0
      fi
      [ "$timeouts" -ge 3 ] && set_stopped timeouts
      if [ "$fast" -ge 3 ]; then
        set_stopped fast_failures
        echo "three reads in a row failed at once: the reads are being refused (they did not time out; the cause was not determined); check materialize_policy, then Dropbox itself, before trying again" >&2
      fi
      fpd_check
      f=""
    done
    exec 3<&-
    # A read of the list that stopped early looks like its end: compare with the count, and
    # a last entry without its NUL is left in f.
    [ -z "$f" ] && [ "$seen" -eq "$n" ] || list_failed
    mv "$TMPD/next" "$TMPD/todo" || list_failed
    [ -z "$stopped" ] || break
    [ -s "$TMPD/todo" ] || break
    [ "$made" -gt 0 ] || break
  done
  # The whole result is built and checked before any of it is printed.
  remaining="$(count_entries "$TMPD/todo")" || list_failed
  seen=0
  exec 3< "$TMPD/todo" || list_failed
  f=""
  while IFS= read -r -d '' f <&3; do
    seen=$((seen + 1))
    lines="${lines}online_only_file=$(relative "$f" "$phys")"$'\n' || list_failed
    f=""
  done
  exec 3<&-
  [ -z "$f" ] && [ "$seen" -eq "$remaining" ] || list_failed
  [ -n "$stopped" ] && say "stopped=$stopped"
  say "downloaded=$((ONLINE - remaining))"
  say "still_online_only=$remaining"
  [ -z "$lines" ] || printf '%s' "$lines" || { echo "could not write the result; the result is unknown, run local-status" >&2; exit 1; }
  [ "$remaining" -eq 0 ] || exit 2
  case "$stopped" in fileproviderd_restarted|read_not_stopped) exit 2 ;; esac
  return 0
}

# A list file of a running download could not be written or read: the result is unknown,
# so no summary is printed and the exit status is 1.
list_failed() {
  echo "the list of files being downloaded could not be written or read; the result is unknown, run local-status" >&2
  exit 1
}

# The AppleScript download-via-terminal sends on standard input. It never contains a path:
# the runner's path is item 1 of argv and reaches the shell through `quoted form of`.
APPLESCRIPT='on run argv
	tell application "Terminal"
		do script "/bin/bash " & quoted form of (item 1 of argv) & "; exit"
	end tell
end run'

# The contract of the Terminal route (#33). The runner reads and writes only in the run folder
# that download-via-terminal created for it and in the runs folder that holds it (the lock and
# last-read). Both are this user's, exactly mode 700, with no ACL entry at all. No level from
# the home folder down to the runs folder is a symbolic link, and every folder from / down to
# it is owned by this user or root, not writable by group or others unless sticky, and has no
# ACL entry that allows anything. Only other accounts are guarded against: a process of the
# same user could change these files at any time and is trusted.
#
# runner.sh, the same text for every run. It checks its folder and the runs folder before
# writing anything, claims the run (terminal-cancel may have claimed it first), takes the lock
# that keeps two Terminal downloads apart, checks the handoff files' content and runs the
# copies. It releases the lock before it publishes the exit code. When it is ended before
# that, the lock stays; it is never taken over automatically (see lock_state).
RUNNER='#!/bin/bash
# Written by dropbox-fix.sh download-via-terminal. Runs download in this Terminal window and
# records the result for dropbox-fix.sh terminal-result; file names go to the output files.
case "$0" in */*) dir="${0%/*}" ;; *) dir=. ;; esac
CDPATH= cd -P -- "$dir" 2>/dev/null || exit 1
mode_700() { local p; p="$(/usr/bin/stat -f %p "$1" 2>/dev/null)" || return 1; case "$p" in ""|*[!01234567]*) return 1 ;; esac; [ $(( 8#$p & 8#7777 )) -eq $(( 8#700 )) ]; }
no_acl() { local o; o="$(cd -P -- "$1" 2>/dev/null && /bin/ls -lde . 2>/dev/null)" || return 1; case "$o" in *"
"*) return 1 ;; esac; return 0; }
# The contract: this folder and the runs folder above it are this user'"'"'s, mode 700, without
# any ACL. Otherwise nothing is written here at all.
for d in . ..; do
  [ -O "$d" ] && mode_700 "$d" && no_acl "$d" || exit 8
done
{ [ -e claim ] || [ -L claim ]; } && exit 0
echo "$$" > pid || exit 8
ln -s runner claim 2>/dev/null || exit 0
t="$(readlink claim 2>/dev/null; printf x)"
[ "$t" = "runner
x" ] || exit 0
publish() { echo "$1" > exit_code.tmp && mv exit_code.tmp exit_code; }
refuse() { # code reason
  { printf "%s\n" "the runner did not start the download: $2" > output.tmp && mv output.tmp output && : > messages; } 2>/dev/null
  publish "$1"
  exit "$1"
}
lock=../lock
if ! /bin/mkdir "$lock" 2>/dev/null; then
  if [ -e "$lock" ] || [ -L "$lock" ]; then
    refuse 9 "another Terminal download is running, or its lock was left behind; dropbox-fix.sh download-via-terminal says which and how to clear it"
  fi
  refuse 8 "could not create the lock folder"
fi
release() { rm -f "$lock/pid" "$lock/run"; rmdir "$lock" 2>/dev/null; }
{ echo "$$" > "$lock/pid" && printf "%s\n" "${PWD##*/}" > "$lock/run"; } 2>/dev/null || { release; refuse 8 "could not record the holder of the lock"; }
if ! IFS= read -r -d "" target < path; then release; refuse 8 "the path file is incomplete"; fi
size="$(/usr/bin/stat -f %z path)"
if [ "$size" != "$(( $(printf "%s" "$target" | LC_ALL=C wc -c) + 1 ))" ]; then release; refuse 8 "the path file does not hold exactly one path"; fi
if ! IFS= read -r pause < pause; then release; refuse 8 "the pause file is incomplete"; fi
case "$pause" in [0-9]|[0-9][0-9]|[0-9][0-9][0-9]|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9][0-9][0-9]) ;; *) release; refuse 8 "the pause is not a number" ;; esac
DROPBOX_FIX_RUN_DIR="$PWD" DROPBOX_FIX_PAUSE="$pause" /bin/bash ./dropbox-fix.sh download "$target" > output 2> messages
status=$?
release
publish "$status"'

# Ends the osascript in OSA_PID: TERM, a short wait, KILL, a short wait. It never waits
# without a limit. Sets OSA_STOPPED to yes when the process is gone.
stop_osa() {
  local n=0
  kill "$OSA_PID" 2>/dev/null
  while kill -0 "$OSA_PID" 2>/dev/null && [ "$n" -lt 2 ]; do sleep 1; n=$((n + 1)); done
  if kill -0 "$OSA_PID" 2>/dev/null; then
    kill -9 "$OSA_PID" 2>/dev/null
    n=0
    while kill -0 "$OSA_PID" 2>/dev/null && [ "$n" -lt 2 ]; do sleep 1; n=$((n + 1)); done
  fi
  if kill -0 "$OSA_PID" 2>/dev/null; then
    OSA_STOPPED=no
  else
    wait "$OSA_PID" 2>/dev/null
    OSA_STOPPED=yes
  fi
  OSA_PID=""
}

# ls -lde of a folder, read from inside it so that its name, whatever characters it holds,
# is printed as ".". Fails when the folder cannot be entered or listed.
acl_listing() { # folder
  ( CDPATH= cd -P -- "$1" 2>/dev/null && /bin/ls -lde . 2>/dev/null )
}

# 0 when a folder shows no ACL entry at all. An ACL that cannot be read counts as one.
no_acl() { # folder
  local o
  o="$(acl_listing "$1")" || return 1
  case "$o" in *$'\n'*) return 1 ;; esac
  return 0
}

# 0 when every ACL entry of a folder only denies. Each entry line is "N: principal [inherited]
# deny|allow rights"; a line that does not parse this way counts as one that allows, and so
# does an ACL that cannot be read.
acl_deny_only() { # folder
  local o line idx principal kind more first=1
  o="$(acl_listing "$1")" || return 1
  while IFS= read -r line; do
    if [ "$first" -eq 1 ]; then first=0; continue; fi
    read -r idx principal kind more <<< "$line"
    case "$idx" in [0-9]*:) ;; *) return 1 ;; esac
    case "${idx%:}" in *[!0123456789]*) return 1 ;; esac
    [ "$kind" = inherited ] && read -r kind more <<< "$more"
    [ "$kind" = deny ] || return 1
  done <<< "$o"
  return 0
}

# 0 when a folder's whole mode (sticky and set-id bits included) is exactly 0700.
mode_700() { # folder
  local p
  p="$(/usr/bin/stat -f '%p' "$1" 2>/dev/null)" || return 1
  case "$p" in ''|*[!01234567]*) return 1 ;; esac
  [ $(( 8#$p & 8#7777 )) -eq $(( 8#700 )) ]
}

# 0 when a folder meets the contract for the runs folder and a run folder: a real folder (not
# a symbolic link) of this user, mode exactly 0700, with no ACL entry.
contract_dir() { # folder
  [ -d "$1" ] && [ ! -L "$1" ] && [ -O "$1" ] && mode_700 "$1" && no_acl "$1"
}

# 0 when a folder on the way to the runs folder cannot be changed by another account: a real
# folder owned (by user id) by this user or root, not writable by group or others unless the
# sticky bit is set, and with no ACL entry that allows anything. Entries that only deny are
# accepted: macOS commonly gives home folders "group:everyone deny delete".
ancestor_ok() { # folder
  local uid perm
  [ -d "$1" ] && [ ! -L "$1" ] || return 1
  uid="$(/usr/bin/stat -f '%u' "$1" 2>/dev/null)"
  [ "$uid" = "$ME" ] || [ "$uid" = 0 ] || return 1
  perm="$(/usr/bin/stat -f '%p' "$1" 2>/dev/null)"
  case "$perm" in ''|*[!01234567]*) return 1 ;; esac
  if [ $(( 8#$perm & 8#022 )) -ne 0 ] && [ $(( 8#$perm & 8#1000 )) -eq 0 ]; then return 1; fi
  acl_deny_only "$1"
}

# The runs folder, ~/.local/state/mac-dropbox/runs, checked from / down: each folder is
# checked before the next one is looked at or created, so nothing is created under a folder
# that fails. With "create" a missing level is made (mode 700); with "lookup" nothing is
# created or changed, and a missing level means there is no run. The home folder's physical
# path is walked from /; below it no level may be a symbolic link; the runs folder must meet
# the contract; and its physical path (cd -P) must be the path that was walked, which is the
# one used and handed to Terminal. An existing folder's mode is never changed. Sets RUN_ROOT.
run_root() { # create|lookup
  local cur="" rest part level next
  physical_dir "$HOME" || { echo "cannot enter the home folder" >&2; return 1; }
  rest="${PHYS_DIR#/}"
  rest="${rest%/}"
  if ! ancestor_ok /; then
    echo "/ can be changed by another account; Terminal was not asked" >&2; return 1
  fi
  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
    cur="$cur/$part"
    if ! ancestor_ok "$cur"; then
      echo "$cur can be changed by another account (owner, group or others write without the sticky bit, or an ACL entry that allows); Terminal was not asked" >&2
      return 1
    fi
  done
  for level in .local state mac-dropbox runs; do
    next="$cur/$level"
    if [ -L "$next" ]; then
      echo "$next is a symbolic link; the runs folder must be a real folder under the home folder. Terminal was not asked" >&2
      return 1
    fi
    if [ ! -e "$next" ]; then
      [ "$1" = create ] || { echo "there is no $next" >&2; return 1; }
      # Another launcher may create it at the same moment: then it exists, and is checked.
      ( umask 077; /bin/mkdir -- "$next" ) 2>/dev/null || [ -d "$next" ] \
        || { echo "could not create $next" >&2; return 1; }
    fi
    if [ "$level" = runs ]; then
      if ! contract_dir "$next"; then
        echo "$next is not a folder of this user with mode exactly 700 and no ACL (it is not changed); Terminal was not asked" >&2
        return 1
      fi
    elif ! ancestor_ok "$next"; then
      echo "$next can be changed by another account (owner, group or others write without the sticky bit, or an ACL entry that allows); Terminal was not asked" >&2
      return 1
    fi
    cur="$next"
  done
  physical_dir "$cur" || { echo "cannot enter $cur" >&2; return 1; }
  if [ "${PHYS_DIR%/}" != "$cur" ]; then
    echo "$cur resolves to another folder; Terminal was not asked" >&2
    return 1
  fi
  RUN_ROOT="$cur"
  return 0
}

# The state of the Terminal download lock: prints "free", or "held RUN PID" when the runner
# in it is still running, or "left RUN PID" when it is not (PID may be "-" when the lock has
# no readable pid). A lock is never removed here: a left-behind lock is cleared by the user.
lock_state() {
  local lock="$RUN_ROOT/lock" p="" run=""
  if [ ! -e "$lock" ] && [ ! -L "$lock" ]; then echo free; return 0; fi
  [ -f "$lock/run" ] && IFS= read -r run < "$lock/run" 2>/dev/null
  [ -f "$lock/pid" ] && IFS= read -r p < "$lock/pid" 2>/dev/null
  case "$run" in ????????) case "$run" in *[!"$SAFE_CHARS"]*) run="-" ;; esac ;; *) run="-" ;; esac
  case "$p" in
    ''|*[!0123456789]*) echo "left $run -" ;;
    *) if kill -0 "$p" 2>/dev/null; then echo "held $run $p"; else echo "left $run $p"; fi ;;
  esac
}

# Exits 9 with what to do when the lock is not free.
refuse_if_locked() {
  local state run p
  state="$(lock_state)"
  [ "$state" = free ] && return 0
  read -r state run p <<< "$state"
  if [ "$state" = held ]; then
    echo "another Terminal download is running (run $run, pid $p); Terminal was not asked. Wait for it, or read it with terminal-result $run" >&2
  else
    echo "a Terminal download lock was left behind (run $run; its runner, pid $p, is not running); Terminal was not asked. It is not removed automatically. Check that nothing of that run still reads: ps -p $p; pgrep -f $RUN_ROOT/$run/. Then remove it: rm -r $RUN_ROOT/lock" >&2
  fi
  return 9
}

download_via_terminal() { # path
  local phys free run id waited=0 status pause
  [ -n "${1:-}" ] || usage
  case "$OSA_WAIT" in
    [0-9]|[0-9][0-9]|[0-9][0-9][0-9]|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9][0-9][0-9]) ;;
    *) echo "DROPBOX_FIX_OSA_WAIT must be a whole number of seconds (1 to 5 digits)" >&2; usage ;;
  esac
  pause="${DROPBOX_FIX_PAUSE-180}"
  case "$pause" in
    [0-9]|[0-9][0-9]|[0-9][0-9][0-9]|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9][0-9][0-9]) ;;
    *) echo "DROPBOX_FIX_PAUSE must be a whole number of seconds (1 to 5 digits)" >&2; usage ;;
  esac
  dropbox_path "$1" || exit 1
  phys="$DBX_PHYS"
  run_root create || exit 1
  refuse_if_locked || exit 9
  run="$(umask 077; mktemp -d "$RUN_ROOT/XXXXXXXX")" || { echo "could not create a run folder under $RUN_ROOT" >&2; exit 1; }
  id="${run##*/}"
  # From here an interruption cancels the run (cleanup).
  LAUNCH_RUN="$run"
  LAUNCH_ID="$id"
  if ! contract_dir "$run"; then
    echo "the new run folder $run is not mode 700 without an ACL; Terminal was not asked" >&2
    LAUNCH_RUN=""; rm -rf "$run"; exit 1
  fi
  # The scan's file lists hold Dropbox paths: they stay in the run folder, not in $TMPDIR.
  TMPD="$run/scan"
  if ! ( umask 077; /bin/mkdir -- "$TMPD" ); then
    echo "could not create $TMPD; Terminal was not asked" >&2
    TMPD=""; LAUNCH_RUN=""; rm -rf "$run"; exit 1
  fi
  scan "$phys"
  if [ "$SCAN_ERRORS" -gt 0 ]; then
    echo "could not read every file under the path ($SCAN_ERRORS error(s): a subfolder that cannot be listed, a list that could not be written or read, or a file whose flags cannot be read); Terminal was not asked" >&2
    TMPD=""; LAUNCH_RUN=""; rm -rf "$run"
    exit 7
  fi
  if [ "$ONLINE" -eq 0 ]; then
    TMPD=""; LAUNCH_RUN=""; rm -rf "$run"
    echo "online_only=0"
    return 0
  fi
  free="$(free_bytes "$phys")"
  if [ -z "$free" ]; then
    echo "could not read the free space on this volume; downloading anyway" >&2
  elif [ "$free" -lt "$ONLINE_BYTES" ]; then
    echo "not enough free space: free_bytes=$free, online_only_bytes=$ONLINE_BYTES; Terminal was not asked" >&2
    TMPD=""; LAUNCH_RUN=""; rm -rf "$run"
    exit 4
  fi
  rm -rf "$TMPD"
  TMPD=""
  # The run gets its own copy of this script and of iopolicy.js. A copy taken while the
  # source was being rewritten may be cut short, so it must parse before Terminal is asked.
  if ! { : > "$run/$RUN_MARKER" && printf '%s\0' "$phys" > "$run/path" \
         && printf '%s\n' "$pause" > "$run/pause" \
         && /bin/cp -- "$SELF" "$run/dropbox-fix.sh" && /bin/cp -- "$IOPOLICY_JS" "$run/iopolicy.js" \
         && printf '%s\n' "$RUNNER" > "$run/runner.sh" \
         && /bin/chmod 400 "$run/$RUN_MARKER" "$run/path" "$run/pause" "$run/dropbox-fix.sh" "$run/iopolicy.js" \
         && /bin/chmod 500 "$run/runner.sh"; }; then
    echo "could not write the run folder $run; Terminal was not asked" >&2
    LAUNCH_RUN=""; rm -rf "$run"
    exit 1
  fi
  if ! /bin/bash -n "$run/dropbox-fix.sh" 2>/dev/null; then
    echo "the copy of dropbox-fix.sh does not parse (was the plugin being updated?); Terminal was not asked" >&2
    LAUNCH_RUN=""; rm -rf "$run"
    exit 1
  fi
  # The lock may have been taken while this run was being prepared.
  if ! refuse_if_locked; then
    LAUNCH_RUN=""; rm -rf "$run"
    exit 9
  fi
  printf '%s\n' "$APPLESCRIPT" | osascript - "$run/runner.sh" > /dev/null 2> "$run/osa.err" &
  OSA_PID=$!
  while kill -0 "$OSA_PID" 2>/dev/null; do
    if [ "$waited" -ge "$OSA_WAIT" ]; then
      stop_osa
      if [ "$OSA_STOPPED" = yes ]; then
        echo "osascript did not return within ${OSA_WAIT}s (an Automation permission prompt may be waiting); stopped it. Terminal may still start the run: check it with terminal-result, cancel it with terminal-cancel" >&2
      else
        echo "osascript did not return within ${OSA_WAIT}s and could not be stopped. Terminal may still start the run: check it with terminal-result, cancel it with terminal-cancel" >&2
      fi
      print_run_id "$id"
      exit 6
    fi
    sleep 1
    waited=$((waited + 1))
  done
  wait "$OSA_PID"
  status=$?
  OSA_PID=""
  if [ "$status" -ne 0 ]; then
    claim_cancel "$run"
    case $? in
      0)
        LAUNCH_RUN=""
        echo "osascript could not ask Terminal to run the download (exit $status): $(head -c 300 "$run/osa.err" 2>/dev/null | tr '\n' ' '); the run was cancelled" >&2
        remove_run "$run" || true
        exit 6 ;;
      1)
        echo "osascript reported an error (exit $status), but the run has already started" >&2 ;;
      *)
        echo "osascript reported an error (exit $status) and the run's claim is neither runner nor cancel; check it with terminal-result" >&2
        print_run_id "$id"
        exit 6 ;;
    esac
  fi
  print_run_id "$id"
  return 0
}

# Prints run_id= and only then gives up the cleanup duty for the run. When the line cannot be
# written, the id goes to stderr and the exit status is 1: the run may start, so it is not a
# case for the Finder step.
print_run_id() { # id
  if echo "run_id=$1"; then
    LAUNCH_RUN=""
    return 0
  fi
  LAUNCH_RUN=""
  echo "could not print the run id; the run may start: run_id=$1" >&2
  exit 1
}

# The entries a run folder may hold. terminal-result and terminal-cancel remove these, then
# the claim, then the marker, and then the folder with rmdir, so a folder holding anything
# else is left in place.
RUN_FILES="path pause dropbox-fix.sh iopolicy.js runner.sh pid osa.err output output.tmp messages exit_code exit_code.tmp"
RUN_DIRS="scan work"

# Sets RUN to the run folder of a run id, or exits 1 (64 for a malformed id). The runs folder
# is checked as for download-via-terminal; nothing is created or changed.
locate_run() { # run id
  local id="$1"
  case "$id" in
    ????????) ;;
    *) echo "a run id is 8 letters or digits" >&2; usage ;;
  esac
  case "$id" in *[!"$SAFE_CHARS"]*) echo "a run id is 8 letters or digits" >&2; usage ;; esac
  run_root lookup || { echo "no run $id" >&2; exit 1; }
  RUN="$RUN_ROOT/$id"
  if ! contract_dir "$RUN" || [ -L "$RUN/$RUN_MARKER" ] || [ ! -f "$RUN/$RUN_MARKER" ]; then
    echo "no run $id under $RUN_ROOT" >&2
    exit 1
  fi
}

claim_of() { # run folder: prints runner, cancel, other or nothing
  local t
  if [ -L "$1/claim" ]; then
    t="$(readlink "$1/claim" 2>/dev/null; printf x)"
    case "$t" in
      $'runner\nx') echo runner ;;
      $'cancel\nx') echo cancel ;;
      *) echo other ;;
    esac
  elif [ -e "$1/claim" ]; then
    echo other
  fi
}

# Claims a run for cancelling. Returns 0 when the claim is cancel (now or before), 1 when the
# runner has it, 2 when it is something else. An existing claim, whatever it is, is never
# written through: ln is run only when there is no claim at all.
claim_cancel() { # run folder
  if [ ! -e "$1/claim" ] && [ ! -L "$1/claim" ]; then
    ln -s cancel "$1/claim" 2>/dev/null
  fi
  case "$(claim_of "$1")" in
    cancel) return 0 ;;
    runner) return 1 ;;
    *) return 2 ;;
  esac
}

# Removes a run's own entries, then the claim, then the marker, then the folder. When an entry
# cannot be removed (or a file name is taken by something else), the claim and the marker are
# kept, so a cancelled run stays cancelled and can still be found by its id. When the claim
# cannot be removed, the marker is kept. Returns 1 when something is left.
remove_run() { # run folder
  local f left=0
  for f in $RUN_FILES; do
    if [ -L "$1/$f" ] || [ -f "$1/$f" ]; then
      rm -f "$1/$f" || { echo "could not remove $1/$f" >&2; left=1; }
    elif [ -e "$1/$f" ]; then
      echo "$1/$f is not a file; the run is kept" >&2; left=1
    fi
  done
  for f in $RUN_DIRS; do
    if [ -d "$1/$f" ] && [ ! -L "$1/$f" ]; then
      rm -rf "$1/$f" || { echo "could not remove $1/$f" >&2; left=1; }
    elif [ -e "$1/$f" ] || [ -L "$1/$f" ]; then
      echo "$1/$f is not a folder; the run is kept" >&2; left=1
    fi
  done
  if [ "$left" -ne 0 ]; then
    echo "the run folder was not fully removed; its claim and marker are kept: $1" >&2
    return 1
  fi
  if [ -L "$1/claim" ]; then rm -f "$1/claim" || { echo "could not remove $1/claim; the marker is kept" >&2; return 1; }; fi
  if [ -f "$1/$RUN_MARKER" ]; then rm -f "$1/$RUN_MARKER" || return 1; fi
  if ! rmdir "$1" 2>/dev/null; then
    echo "the run folder holds other entries and was left in place: $1" >&2
    return 1
  fi
  return 0
}

# Prints a file's content followed by x, so that $(...) keeps trailing newlines.
read_whole() { # file
  cat "$1" && printf x
}

terminal_result() { # run id [seconds]
  local wait=0 waited=0 code out msgs stop found=0 line pid
  [ -n "${1:-}" ] || usage
  if [ "$#" -ge 2 ]; then
    case "$2" in
      [0-9]|[0-9][0-9]|[0-9][0-9][0-9]|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9][0-9][0-9]) wait="$2" ;;
      *) echo "SECONDS must be a whole number of 1 to 5 digits" >&2; usage ;;
    esac
  fi
  locate_run "$1"
  while [ ! -e "$RUN/exit_code" ] && [ ! -L "$RUN/exit_code" ] && [ "$waited" -lt "$wait" ] \
        && [ "$(claim_of "$RUN")" != cancel ]; do
    sleep 1
    waited=$((waited + 1))
    if [ ! -d "$RUN" ]; then
      echo "run $1 was removed while waiting for it" >&2
      exit 1
    fi
  done
  if [ ! -e "$RUN/exit_code" ] && [ ! -L "$RUN/exit_code" ]; then
    case "$(claim_of "$RUN")" in
      runner)
        echo "started=yes"
        pid=""
        [ -f "$RUN/pid" ] && [ ! -L "$RUN/pid" ] && IFS= read -r pid < "$RUN/pid"
        case "$pid" in
          ''|*[!0123456789]*) ;;
          *) if ! kill -0 "$pid" 2>/dev/null; then
               echo "interrupted=yes"
               echo "the runner of run $1 is no longer running; its lock may be left behind (see download-via-terminal)" >&2
             fi ;;
        esac ;;
      cancel) echo "started=no"; echo "cancelled=yes" ;;
      *)      echo "started=no" ;;
    esac
    echo "finished=no"
    return 0
  fi
  if [ -L "$RUN/exit_code" ] || [ ! -f "$RUN/exit_code" ]; then
    echo "the exit status of run $1 is not a regular file; the run folder is kept" >&2
    exit 1
  fi
  code="$(cat "$RUN/exit_code" 2>/dev/null)" || { echo "cannot read the exit status of run $1; the run folder is kept" >&2; exit 1; }
  case "$code" in
    ''|*[!0123456789]*) echo "the exit status of run $1 is not a number; the run folder is kept" >&2; exit 1 ;;
  esac
  if [ -L "$RUN/output" ] || [ ! -f "$RUN/output" ]; then
    echo "the output of run $1 is missing; the run folder is kept" >&2
    exit 1
  fi
  out="$(read_whole "$RUN/output")" || { echo "could not read the output of run $1; the run folder is kept" >&2; exit 1; }
  out="${out%x}"
  msgs=""
  if [ -L "$RUN/messages" ] || { [ -e "$RUN/messages" ] && [ ! -f "$RUN/messages" ]; }; then
    echo "the messages of run $1 are not a regular file; the run folder is kept" >&2
    exit 1
  elif [ -f "$RUN/messages" ]; then
    msgs="$(read_whole "$RUN/messages")" || { echo "could not read the messages of run $1; the run folder is kept" >&2; exit 1; }
    msgs="${msgs%x}"
  fi
  # download prints stopped= on its own line before any file name, and file names in its
  # output have control characters replaced, so this line cannot come from a file name.
  stop=""
  while IFS= read -r line; do
    case "$line" in stopped=*) if [ "$found" -eq 0 ]; then found=1; stop="${line#stopped=}"; fi ;; esac
  done <<< "$out"
  if [ "$found" -eq 1 ]; then
    case "$stop" in
      timeouts|fast_failures|fileproviderd_restarted|read_not_stopped) ;;
      *) stop=unknown ;;
    esac
  fi
  if ! { echo "started=yes" && echo "finished=yes" && echo "exit_code=$code" \
         && { [ "$found" -eq 0 ] || echo "stopped=$stop"; } \
         && echo "--- download output ---" && printf '%s' "$out" \
         && { case "$out" in ''|*$'\n') true ;; *) echo ;; esac; } \
         && echo "--- download messages ---" && printf '%s' "$msgs"; }; then
    echo "could not write the result of run $1; the run folder is kept" >&2
    exit 1
  fi
  remove_run "$RUN" || true
  return 0
}

terminal_cancel() { # run id
  [ -n "${1:-}" ] || usage
  locate_run "$1"
  claim_cancel "$RUN"
  case $? in
    0) remove_run "$RUN" || true; echo "cancelled=yes" ;;
    1) echo "cancelled=no"; echo "started=yes" ;;
    *) echo "the run $1 has a claim that is not runner or cancel; nothing was changed" >&2; exit 1 ;;
  esac
  return 0
}

match() { # [signals file]
  local file="${1:-}" found
  if [ -z "$file" ]; then
    need_tmpd
    file="$TMPD/signals"
    probe > "$file"
  elif [ ! -r "$file" ]; then
    echo "cannot read $file" >&2
    exit 1
  fi
  found="$(kb match "$file")" || exit 1
  if [ -z "$found" ]; then
    echo "no known problem fits these signals" >&2
    exit 3
  fi
  printf '%s\n' "$found"
}

restart_fileproviderd() {
  local old new waited=0
  old="$(pgrep -u "$ME" -x fileproviderd 2>/dev/null | head -1)"
  if [ -z "$old" ]; then
    echo "fileproviderd is not running for this user; nothing to restart" >&2
    exit 1
  fi
  # `env kill`, not the shell builtin: /bin/kill is what a person would type, and the
  # tests replace it on PATH.
  if ! env kill -TERM "$old"; then
    echo "could not signal fileproviderd (pid $old)" >&2
    exit 1
  fi
  while [ "$waited" -lt "$RESTART_WAIT" ]; do
    new="$(pgrep -u "$ME" -x fileproviderd 2>/dev/null | head -1)"
    if [ -n "$new" ] && [ "$new" != "$old" ]; then
      echo "fileproviderd restarted: pid $old -> $new after ${waited}s"
      echo "the Dropbox domain needs a minute or two to start; then run: dropbox-fix.sh probe"
      exit 0
    fi
    sleep 1
    waited=$((waited + 1))
  done
  echo "fileproviderd (pid $old) was signalled but no new one appeared within ${RESTART_WAIT}s" >&2
  echo "open the Dropbox folder in Finder, which asks launchd for it, then run: dropbox-fix.sh probe" >&2
  exit 2
}

case "${1:-}" in
  probe)                 probe ;;
  match)                 match "${2:-}" ;;
  list)                  kb list ;;
  show)                  [ -n "${2:-}" ] || usage; kb show "$2" ;;
  validate)              kb validate ;;
  restart-fileproviderd) restart_fileproviderd ;;
  local-status)          local_status "${2:-}" ;;
  download)              download "${2:-}" ;;
  download-via-terminal) download_via_terminal "${2:-}" ;;
  terminal-result)       shift; terminal_result "$@" ;;
  terminal-cancel)       terminal_cancel "${2:-}" ;;
  *)                     usage ;;
esac
