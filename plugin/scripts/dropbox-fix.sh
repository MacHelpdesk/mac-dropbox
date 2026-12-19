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
#   dropbox-fix.sh install-tool            download the dropbox-run tool this plugin version
#                                          pins (GitHub Release) and check its SHA-256
#   dropbox-fix.sh preflight PATH          internal: the scan and free-space check that
#                                          dropbox-run launch runs inside a run folder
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
# smaller than the online-only total (exit 4). While a read runs it reads the file's
# allocated blocks (stat %b, metadata only) once a second, and stops the read when
# DROPBOX_FIX_READ_WAIT seconds (default 300) pass without the blocks growing, or when
# DROPBOX_FIX_READ_MAX seconds (default 3600) pass since the read started; whether the blocks
# grow while a file is read is not measured, and without growth a read stops after
# DROPBOX_FIX_READ_WAIT seconds as before. It retries only after a pass that made a file local
# (at most three passes), and stops at once after three reads in a row time out. Files still
# online-only at the end are listed (exit 2), with the space they already take on this Mac
# (blocks x 512). Whether to run it is decided in the dropbox-use skill.
#
# download reads one file at a time and waits DROPBOX_FIX_PAUSE seconds (default 0) before
# each read after the first. It notes this user's fileproviderd before the first read and
# checks it after every read and pause; when the pid changes it stops the whole run
# (stopped=fileproviderd_restarted, exit 2): on 2026-12-05 fileproviderd exited on its own
# while reads were running back to back (#34). A lookup of the pid that fails is said on stderr
# and skips that one check, or, when it is the lookup that notes the pid, every check of the
# run (#68). A read that cannot be stopped also stops the
# run (stopped=read_not_stopped, exit 2). These two outrank stopped=timeouts and
# stopped=fast_failures. A list it works from that cannot be written or read in full leaves
# the result unknown: no summary, exit 1.
#
# download-via-terminal exists because a shell in a Terminal.app window can have the policy
# on while the process running this script has it off. It checks PATH like download (exit 1)
# and hands the rest to the dropbox-run tool (MacHelpdesk/mac-dropbox#36), found through
# DROPBOX_FIX_TOOL or the pin file ../data/dropbox-run.pin plus the installed binary whose
# SHA-256 matches; without one, download-via-terminal, terminal-result and terminal-cancel
# exit 10 and the skill takes the Finder route. dropbox-run checks the folders from / down by
# descriptor, keeps everything a run hands over and writes in a run folder
# ~/.local/state/mac-dropbox/runs/ID (both folders this user's, mode 700, no ACL entry; the
# folders on the way owned by this user or root, not writable by group or others unless
# sticky, with only deny ACL entries; only other accounts are guarded against), runs the
# copy of this script's preflight there (nothing online-only prints online_only=0; exit 4,
# 7), and asks Terminal through osascript, with a fixed AppleScript, to run its copy of
# itself on the run folder (osascript failing or not ending within DROPBOX_FIX_OSA_WAIT
# seconds, default 60, is exit 6). One Terminal download runs at a time: the runner holds
# flock on runs/lock, and the download and every read it starts inherit it, so the system
# releases it when the last of them ends; meanwhile download-via-terminal and another runner
# are refused (exit 9). The runner keeps the time of its reads in runs/last-read through
# dropbox-run pace, so that the next run waits the pause (DROPBOX_FIX_PAUSE, default 180
# here) after it; with no trustworthy record the next run waits the full pause.
# terminal-result reads a run by its ID and removes it once it has finished.
#
# The knowledge base is ../data/problems.json. A person's own additions go in
# ~/.config/mac-dropbox/problems.local.json (before 0.7.0: ~/.config/mac-dropbox-fix/); see README.md.

set -u
# With xpg_echo set (by the user's bash, through BASH_ENV), echo would turn a backslash and
# an n in a file name into a line break.
shopt -u xpg_echo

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
# The upper limit of one read however long its file keeps growing; download checks it.
READ_MAX="${DROPBOX_FIX_READ_MAX-3600}"
KILL_WAIT="${DROPBOX_FIX_KILL_WAIT:-5}"
OSA_WAIT="${DROPBOX_FIX_OSA_WAIT-60}"
SELF="$HERE/${0##*/}"
PIN_FILE="$HERE/../data/dropbox-run.pin"
TOOL=""
TOOL_COPY_DIR=""
INSTALL_TMP=""
COPY_PID=""
CURL_PID=""
PAUSING=no
# The installed dropbox-run is a few MB; anything larger than this is not it.
TOOL_MAX_BYTES=$((64 * 1024 * 1024))
TOOL_READ_WAIT=20
PIN_VERSION=""
PIN_SHA=""
SAFE_CHARS="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"

ME="$(id -u)"
TMPD=""
DUMP_PID=""
DUMP_RESULT=""
READ_PID=""

# DUMP_PID, READ_PID and TMPD are set in this shell, never in a subshell, so this sees them.
# With keep-copy the private copy of the tool stays: run_tool is about to start the tool
# from it.
cleanup() { # [keep-copy]
  if [ -n "$DUMP_PID" ]; then kill "$DUMP_PID" 2>/dev/null; fi
  if [ -n "$READ_PID" ]; then kill -9 "$READ_PID" 2>/dev/null; fi
  if [ -n "$TMPD" ]; then rm -rf "$TMPD"; fi
  if [ -n "$COPY_PID" ]; then kill -9 "$COPY_PID" 2>/dev/null; fi
  if [ -n "$CURL_PID" ]; then kill "$CURL_PID" 2>/dev/null; fi
  if [ -n "$TOOL_COPY_DIR" ] && [ "${1:-}" != keep-copy ]; then rm -rf "$TOOL_COPY_DIR"; fi
  if [ -n "$INSTALL_TMP" ]; then rm -f "$INSTALL_TMP"; fi
}
# INT, TERM or HUP (a closed Terminal window, passed on by the runner) that arrives while
# download is pausing ends it as a pause cut short (exit 1),
# whether the shell runs this trap first or sees the sleep fail first; anywhere else it is
# the usual 128 plus the signal.
#
# While a background helper is being started (HOLD=yes), a signal is kept and handled once
# the helper's pid is known to cleanup (release_hold): between `helper &` and `PID=$!` the
# shell would otherwise end without anything to stop.
HOLD=no
HELD=""
release_hold() {
  HOLD=no
  if [ -n "$HELD" ]; then on_signal "$HELD"; fi
}
on_signal() { # exit code
  if [ "$HOLD" = yes ]; then
    HELD="$1"
    return 0
  fi
  if [ "$PAUSING" = yes ]; then
    echo "the pause was cut short; nothing more was read" >&2
    exit 1
  fi
  exit "$1"
}
trap cleanup EXIT
trap 'on_signal 130' INT
trap 'on_signal 143' TERM
trap 'on_signal 129' HUP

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

# pgrep among this user's processes, with its exit status: 0 found, 1 none, anything else a
# failure, which is not "none"; its own error stays on stderr. LC_ALL=C, because in a UTF-8
# locale one process of this user can make pgrep print nothing and exit 3 (#68; macOS 27.4):
# with bytes that are not valid UTF-8 in any argument for -f, in argv[0] for -x as well. Every
# pattern here is ASCII.
pgrep_mine() { # pgrep arguments
  LC_ALL=C pgrep -u "$ME" "$@"
}

lookup_failed() { # signal, exit status, pgrep arguments
  local name=$1 rc=$2
  shift 2
  echo "$name is unknown: pgrep $* failed with exit status $rc" >&2
}

# Prints running, not_running or, when the lookup failed, unknown for the pgrep arguments given.
state_of() { # signal, pgrep arguments
  local name=$1 rc=0
  shift
  pgrep_mine "$@" >/dev/null || rc=$?
  case $rc in
    0) echo running ;;
    1) echo not_running ;;
    *) lookup_failed "$name" "$rc" "$@"; echo unknown ;;
  esac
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
  local state startup reason dropped pending total stray count rc=0

  need_tmpd

  echo "dropbox_app=$(state_of dropbox_app -x Dropbox)"
  echo "dropbox_extension=$(state_of dropbox_extension -f "$EXTENSION_PATTERN")"
  echo "fileproviderd=$(state_of fileproviderd -x fileproviderd)"
  stray="$(pgrep_mine -f 'sqlite3.*nucleus\.sqlite3')" || rc=$?
  if [ "$rc" -le 1 ]; then
    echo "stray_sqlite3=$(printf '%s' "$stray" | grep -c .)"
  else
    lookup_failed stray_sqlite3 "$rc" -f 'sqlite3.*nucleus\.sqlite3'
    echo "stray_sqlite3=unknown"
  fi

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

# A file's allocated blocks (stat %b, 512-byte units): how much of its data is on this Mac,
# metadata only, nothing is read. Prints nothing when the value is not a whole number.
# Whether the blocks equal the bytes downloaded is not measured (the files also carry the
# compressed flag), so the output calls them allocated.
blocks_of() { # file
  local b
  b="$(stat -f '%b' "$1" 2>/dev/null)" || return 0
  case "$b" in ''|*[!0-9]*) return 0 ;; esac
  printf '%s\n' "$((10#$b))"
}
allocated_bytes() { # file: blocks times 512, 0 when the blocks cannot be read
  local b
  b="$(blocks_of "$1")"
  echo $(( ${b:-0} * 512 ))
}

# 0 online-only, 1 local, 2 the flags could not be read (counted as still online-only).
is_online() { # file
  local line
  line="$(stat -f '%z %Sf' "$1" 2>/dev/null)" || return 2
  dataless_in "$line"
}

# Counts the regular files under a path, sorted, and finds the online-only ones. Writes
# them NUL-separated to $TMPD/online and sets FILES, ONLINE, ONLINE_BYTES and ONLINE_ALLOC
# (the allocated bytes of the online-only files). find runs without -L, so a symlink inside
# the folder is not followed out of it.
# Must be called directly, not in $(...).
scan() { # path
  local f line size frc src listed
  FILES=0
  ONLINE=0
  ONLINE_BYTES=0
  ONLINE_ALLOC=0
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
    ONLINE_ALLOC=$((ONLINE_ALLOC + $(allocated_bytes "$f")))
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

# A path as it is printed in a message: control characters replaced, so that a name with a
# line break stays on one line (the runner's messages are printed by terminal-result as
# they are). The messages are written with printf, not echo: with xpg_echo set, echo would
# turn a backslash and an n in a name into a line break.
one_line() { printf '%s' "$1" | LC_ALL=C tr '\001-\037\177' '?'; }

dropbox_path() { # path
  local p="$1" dir name root rest shown
  shown="$(one_line "$1")"
  DBX_PHYS=""
  if [ -d "$p" ]; then
    physical_dir "$p" || { printf '%s\n' "cannot enter $shown" >&2; return 1; }
    DBX_PHYS="$PHYS_DIR"
  elif [ -f "$p" ] && [ ! -L "$p" ]; then
    case "$p" in */*) dir="${p%/*}"; [ -n "$dir" ] || dir=/ ;; *) dir=. ;; esac
    name="${p##*/}"
    physical_dir "$dir" || { printf '%s\n' "cannot enter the folder of $shown" >&2; return 1; }
    DBX_PHYS="${PHYS_DIR%/}/$name"
  elif [ -L "$p" ]; then
    printf '%s\n' "refusing a symlink to a file: $shown" >&2; return 1
  else
    printf '%s\n' "no such file or folder: $shown" >&2; return 1
  fi
  physical_dir "$HOME/Library/CloudStorage" \
    || { echo "there is no ~/Library/CloudStorage on this Mac" >&2; return 1; }
  root="$PHYS_DIR"
  case "$DBX_PHYS" in
    "$root"/*) ;;
    *) printf '%s\n' "not inside a Dropbox folder under ~/Library/CloudStorage: $shown" >&2; return 1 ;;
  esac
  rest="${DBX_PHYS#"$root"/}"
  case "${rest%%/*}" in
    Dropbox*) ;;
    *) printf '%s\n' "not inside a Dropbox folder under ~/Library/CloudStorage: $shown" >&2; return 1 ;;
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
  echo "online_only_allocated_bytes=$ONLINE_ALLOC"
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

# Reads one file in the background so that File Provider downloads it. Once a second, while
# the read is still running, it reads the file's allocated blocks; it stops the read when READ_WAIT seconds have passed
# since the later of the start and the last time the blocks grew (READ_STOPPED_BY=no_growth),
# or when READ_MAX seconds have passed since the start (READ_STOPPED_BY=limit), whichever came
# first on the clock when both have passed by one check, and sets READ_TOOK to the seconds it ran. Blocks that cannot be read count as no growth, so such a
# read stops after READ_WAIT seconds. Both times are counted in polls and also on the shell's
# clock (SECONDS): each poll runs a stat, and a slow stat must not stretch a limit. The clock
# stops a read once it has passed a limit; with a fast stat the poll count gets there first.
# Returns 0 when the read finished, 1 when it failed, 2 when it was stopped, and 3 when it
# could not be stopped. dd's standard output and error go to /dev/null, so a read left behind
# holds no pipe of the caller. Must be called directly, not in $(...): it sets READ_PID.
read_one() { # file
  local waited=0 status since=0 last now t0 grew_at elapsed no_growth at_limit
  READ_STOPPED_BY=""
  READ_TOOK=0
  last="$(blocks_of "$1")"
  HOLD=yes
  dd if="$1" of=/dev/null bs=1048576 </dev/null >/dev/null 2>&1 &
  READ_PID=$!
  release_hold
  t0=$SECONDS
  grew_at=$t0
  while kill -0 "$READ_PID" 2>/dev/null; do
    elapsed=$((SECONDS - t0))
    no_growth=no
    at_limit=no
    if [ $((waited - since)) -ge "$READ_WAIT" ] || [ $((SECONDS - grew_at)) -gt "$READ_WAIT" ]; then no_growth=yes; fi
    if [ "$waited" -ge "$READ_MAX" ] || [ "$elapsed" -gt "$READ_MAX" ]; then at_limit=yes; fi
    if [ "$no_growth" = yes ] && [ "$at_limit" = yes ]; then
      # Both have passed by this check, which a slow stat can cause: count the one that came
      # first on the clock. The wait ends READ_WAIT seconds after the last growth, the upper
      # limit READ_MAX seconds after the start, and the same second counts as no growth. Only
      # plain digits go into $(( )): READ_WAIT is not validated (#60).
      READ_STOPPED_BY=no_growth
      case "$READ_WAIT$READ_MAX" in
        *[!0-9]*) ;;
        *) if [ $((grew_at - t0 + 10#$READ_WAIT)) -gt $((10#$READ_MAX)) ]; then READ_STOPPED_BY=limit; fi ;;
      esac
    elif [ "$no_growth" = yes ]; then
      READ_STOPPED_BY=no_growth
    elif [ "$at_limit" = yes ]; then
      READ_STOPPED_BY=limit
    fi
    if [ -n "$READ_STOPPED_BY" ]; then
      READ_TOOK=$waited
      if [ "$elapsed" -gt $((waited + 1)) ]; then READ_TOOK=$elapsed; fi
      stop_read
      [ "$READ_STUCK" -eq 1 ] && return 3
      return 2
    fi
    sleep 1
    waited=$((waited + 1))
    # A read that ended during the pause is not sampled again: a stat that hangs (#59) would
    # otherwise hold up a read that is already done.
    kill -0 "$READ_PID" 2>/dev/null || break
    now="$(blocks_of "$1")"
    if [ -n "$now" ]; then
      if [ -n "$last" ] && [ "$now" -gt "$last" ]; then since=$waited; grew_at=$SECONDS; fi
      last="$now"
    fi
  done
  READ_TOOK=$waited
  wait "$READ_PID" 2>/dev/null
  status=$?
  READ_PID=""
  [ "$status" -eq 0 ] || return 1
  return 0
}

# Prints this user's fileproviderd pid, or nothing. Returns pgrep's exit status: 1 when none is
# running, above 1 when the lookup failed, so that whether one is running is not known.
fpd_pid() {
  local pids rc=0
  pids="$(pgrep_mine -x fileproviderd)" || rc=$?
  [ "$rc" -ne 0 ] || printf '%s\n' "${pids%%$'\n'*}"
  return "$rc"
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
# a pid at the start there is nothing to compare, and this check does nothing. A lookup that
# failed says nothing about the pid: download goes on and compares again at the next check.
fpd_check() {
  local now rc=0
  [ -n "$FPD0" ] || return 0
  now="$(fpd_pid)" || rc=$?
  if [ "$rc" -gt 1 ]; then
    echo "  fileproviderd could not be looked up (pgrep failed with exit status $rc); whether it restarted was not checked this time" >&2
    return 0
  fi
  if [ "$now" != "$FPD0" ]; then
    set_stopped fileproviderd_restarted
    echo "fileproviderd changed (pid $FPD0 -> ${now:-none}) during the download; stopped before reading another file. Check Dropbox before going on" >&2
  fi
}

# Only a download run by the Terminal runner keeps the time of its reads: the runner sets
# DROPBOX_FIX_RUN_DIR to its run folder and DROPBOX_FIX_TOOL to its copy of dropbox-run, which
# keeps the record runs/last-read (#36). Before every read it marks pending and after every
# read that ended done; a read that could not be stopped leaves pending. Run outside the
# runner, download calls neither the tool nor the clock for this.
PACED=no
pace_mark() { # pending|done
  [ "$PACED" = yes ] || return 0
  "$DROPBOX_FIX_TOOL" pace mark "$1" || exit 1
}
# Waits before the first read for what the record leaves of the pause. Returns 0 when it
# waited, 1 when it did not.
pace_wait() {
  local left
  # Asked for every paced run, a pause of 0 included: the answer is then 0 and nothing waits.
  [ "$PACED" = yes ] || return 1
  left="$("$DROPBOX_FIX_TOOL" pace wait "$PAUSE" 2>/dev/null)" || left="$PAUSE"
  case "$left" in
    [0-9]|[0-9][0-9]|[0-9][0-9][0-9]|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9][0-9][0-9]) left=$((10#$left)) ;;
    *) left="$PAUSE" ;;
  esac
  [ "$left" -le "$PAUSE" ] || left="$PAUSE"
  [ "$left" -gt 0 ] || return 1
  echo "  pausing ${left}s since the last read of an earlier run" >&2
  PAUSING=yes
  sleep "$left" || { echo "the pause was cut short; nothing more was read" >&2; exit 1; }
  PAUSING=no
  return 0
}

# Prints one line of download's result; a line that cannot be written leaves the result
# unknown, which is exit 1.
say() {
  # A reader that has gone away makes the write fail, as any other write that cannot be done,
  # instead of ending this shell with SIGPIPE (141) and no word about the result.
  trap '' PIPE
  printf '%s\n' "$1" || { echo "could not write the result; the result is unknown, run local-status" >&2; exit 1; }
}

download() { # path
  local phys f remaining pass made free timeouts stopped="" n i seen t0 rc first o took why alloc
  local lines=""
  [ -n "${1:-}" ] || usage
  PAUSE="${DROPBOX_FIX_PAUSE-0}"
  case "$PAUSE" in
    [0-9]|[0-9][0-9]|[0-9][0-9][0-9]|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9][0-9][0-9]) PAUSE=$((10#$PAUSE)) ;;
    *) echo "DROPBOX_FIX_PAUSE must be a whole number of seconds (1 to 5 digits)" >&2; usage ;;
  esac
  case "$READ_MAX" in
    [0-9]|[0-9][0-9]|[0-9][0-9][0-9]|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9][0-9][0-9]) READ_MAX=$((10#$READ_MAX)) ;;
    *) echo "DROPBOX_FIX_READ_MAX must be a whole number of seconds (1 to 5 digits)" >&2; usage ;;
  esac
  # An upper limit below the wait counts as the wait. When READ_WAIT is not a number the test
  # fails and READ_MAX stays a number, so a read still has an upper limit.
  if [ "$READ_MAX" -lt "$READ_WAIT" ] 2>/dev/null; then READ_MAX="$READ_WAIT"; fi
  dropbox_path "$1" || exit 1
  phys="$DBX_PHYS"
  if [ -n "${DROPBOX_FIX_RUN_DIR:-}" ]; then
    # Run by the Terminal runner: every working file stays in its run folder.
    TMPD="$DROPBOX_FIX_RUN_DIR/work"
    ( umask 077; /bin/mkdir -- "$TMPD" ) || { echo "could not create $TMPD" >&2; TMPD=""; exit 1; }
    [ -n "${DROPBOX_FIX_TOOL:-}" ] && PACED=yes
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
  rc=0
  FPD0="$(fpd_pid)" || rc=$?
  [ "$rc" -le 1 ] || echo "fileproviderd could not be looked up (pgrep failed with exit status $rc); if it restarts during this download, that will not be noticed" >&2
  if pace_wait; then fpd_check; fi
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
        PAUSING=yes
        sleep "$PAUSE" || { echo "the pause was cut short; nothing more was read" >&2; exit 1; }
        PAUSING=no
        fpd_check
        if [ -n "$stopped" ]; then
          printf '%s\0' "$f" >> "$TMPD/next" || list_failed
          continue
        fi
      fi
      first=0
      echo "pass $pass, file $i/$n: $(relative "$f" "$phys")" >&2
      pace_mark pending
      t0=$SECONDS
      read_one "$f"
      rc=$?
      took=$((SECONDS - t0))
      [ "$rc" -eq 3 ] || pace_mark done
      case "$READ_STOPPED_BY" in
        limit) why="at the upper limit" ;;
        *) why="with no growth for ${READ_WAIT}s" ;;
      esac
      case "$rc" in
        0) echo "  done in ${took}s" >&2 ;;
        2) echo "  stopped after ${READ_TOOK}s $why ($(allocated_bytes "$f") of $(stat -f %z "$f" 2>/dev/null || echo '?') bytes allocated on this Mac)" >&2 ;;
        3) echo "  could not be stopped after ${READ_TOOK}s $why" >&2 ;;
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
  alloc=0
  exec 3< "$TMPD/todo" || list_failed
  f=""
  while IFS= read -r -d '' f <&3; do
    seen=$((seen + 1))
    lines="${lines}online_only_file=$(relative "$f" "$phys")"$'\n' || list_failed
    alloc=$((alloc + $(allocated_bytes "$f")))
    f=""
  done
  exec 3<&-
  [ -z "$f" ] && [ "$seen" -eq "$remaining" ] || list_failed
  [ -n "$stopped" ] && say "stopped=$stopped"
  say "downloaded=$((ONLINE - remaining))"
  say "still_online_only=$remaining"
  [ "$remaining" -eq 0 ] || say "still_online_only_allocated_bytes=$alloc"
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

# Reads ../data/dropbox-run.pin: exactly the two lines version=N[.N[.N]] and sha256=<64
# lowercase hex digits>. The release step writes it; without it there is no pinned tool.
read_pin() {
  local l1="" l2="" extra=""
  [ -f "$PIN_FILE" ] && [ ! -L "$PIN_FILE" ] || return 1
  { IFS= read -r l1 && IFS= read -r l2 && ! IFS= read -r extra && [ -z "$extra" ]; } < "$PIN_FILE" || return 1
  case "$l1" in version=[0-9]*) PIN_VERSION="${l1#version=}" ;; *) return 1 ;; esac
  case "$PIN_VERSION" in *[!0123456789.]*|*.|*..*|*.*.*.*) return 1 ;; esac
  case "$l2" in sha256=*) PIN_SHA="${l2#sha256=}" ;; *) return 1 ;; esac
  [ "${#PIN_SHA}" -eq 64 ] || return 1
  case "$PIN_SHA" in *[!0123456789abcdef]*) return 1 ;; esac
  return 0
}

# shasum by its full path: a folder on PATH that another account can write to has no say in
# the digest the pin is compared with. Returns 1 when the digest could not be taken, which
# is not the same as a digest that differs.
sha256_of() { # file: prints the lowercase hex digest
  local out
  # Through stdin: given a path with a backslash, shasum puts one before the digest.
  out="$(/usr/bin/shasum -a 256 2>/dev/null < "$1")" || return 1
  out="${out%% *}"
  [ "${#out}" -eq 64 ] || return 1
  printf '%s\n' "$out"
}

# Sets TOOL to the dropbox-run to use, or says why there is none. Only two sources:
# DROPBOX_FIX_TOOL, an absolute path set by the same user, who is trusted (development,
# tests, and the runner for pacing), or the binary installed for the pinned version. The
# installed binary is never run where it lies: it is read once into a new private folder,
# the SHA-256 is taken of that copy, and the copy is what runs. That folder is made next to
# the installed file, under ~/.local/share/mac-dropbox, not under $TMPDIR: the folders on
# the way to it are the ones the installed file already depends on (#36, the trust of the
# install path), so a $TMPDIR that another account can write to has no say in which file is
# started after the check.
#
# Returns 0 with TOOL set; 1 when there is no tool to use (stderr names the next step:
# install-tool, or the Finder route), which callers turn into exit 10; 2 when the pinned
# tool is installed but its checked copy could not be prepared here (stderr says so: this is
# neither a case for install-tool nor for the Finder route), which callers turn into exit 1.
# Says why there is no tool to use and what to do next. For download-via-terminal the next
# step is install-tool or the Finder route. For terminal-result and terminal-cancel
# (TOOL_USE=run) it is not: the run has an id and may still start or be reading, so
# downloading the same files in Finder is the one thing not to do.
TOOL_USE=launch
no_tool() { # what is wrong, install|none
  if [ "$TOOL_USE" = run ]; then
    if [ "$2" = install ]; then
      echo "$1; this run cannot be read or cancelled without the tool, and it may still start or be reading: do not download the same files in Finder. Run install-tool, then ask again" >&2
    else
      echo "$1; this run cannot be read or cancelled without the tool, and it may still start or be reading: do not download the same files in Finder. Report this message" >&2
    fi
  elif [ "$2" = install ]; then
    echo "$1; run install-tool, or use the Finder route" >&2
  else
    echo "$1; the Terminal route is not available here, use the Finder route" >&2
  fi
}

find_tool() {
  local bin actual copy base
  if [ -n "${DROPBOX_FIX_TOOL+set}" ]; then
    case "$DROPBOX_FIX_TOOL" in
      /*) ;;
      *) no_tool "DROPBOX_FIX_TOOL must be the absolute path of an executable file" none
         return 1 ;;
    esac
    if [ -f "$DROPBOX_FIX_TOOL" ] && [ -x "$DROPBOX_FIX_TOOL" ]; then
      TOOL="$DROPBOX_FIX_TOOL"
      return 0
    fi
    no_tool "DROPBOX_FIX_TOOL is not an executable file" none
    return 1
  fi
  if ! read_pin; then
    no_tool "this version of the plugin pins no dropbox-run tool" none
    return 1
  fi
  base="$HOME/.local/share/mac-dropbox"
  bin="$base/bin/dropbox-run-$PIN_VERSION"
  if [ ! -f "$bin" ] || [ -L "$bin" ]; then
    no_tool "dropbox-run $PIN_VERSION is not installed" install
    return 1
  fi
  TOOL_COPY_DIR="$(umask 077; mktemp -d "$base/tool.XXXXXX")" || {
    TOOL_COPY_DIR=""
    echo "dropbox-run $PIN_VERSION is installed, but a private folder for its checked copy could not be created under $base; nothing was run. This is not a case for install-tool or for the Finder route: report this message" >&2
    return 2; }
  # The new folder may have inherited ACL entries from the folder it was made in, and an
  # inherited entry could let another account put a file here or take one away after the
  # check. Every ACL entry is removed (chmod -N), and the folder must be this user's and
  # empty before the copy is made in it.
  if ! /bin/chmod -N "$TOOL_COPY_DIR" 2>/dev/null || [ ! -O "$TOOL_COPY_DIR" ] || [ -L "$TOOL_COPY_DIR" ] \
     || [ -n "$(/bin/ls -A "$TOOL_COPY_DIR" 2>/dev/null || echo x)" ]; then
    echo "dropbox-run $PIN_VERSION is installed, but the private folder for its checked copy could not be made this user's alone; nothing was run. This is not a case for install-tool or for the Finder route: report this message" >&2
    return 2
  fi
  copy="$TOOL_COPY_DIR/dropbox-run"
  # The type check above and this read are two lookups of the path, not one descriptor; a
  # file swapped in between is caught by the SHA-256 of the copy. What the read itself must
  # not do is hang (a FIFO) or fill the disk (a huge file): it reads at most one byte more
  # than TOOL_MAX_BYTES, runs in the background and is stopped after TOOL_READ_WAIT seconds.
  # The copy is created with noclobber, so it is a new file of this user. COPY_PID is known
  # to cleanup: a wrapper that ends while the read is blocked takes the read with it.
  HOLD=yes
  ( umask 077; set -C; exec /usr/bin/head -c "$((TOOL_MAX_BYTES + 1))" -- "$bin" > "$copy" ) 2>/dev/null &
  COPY_PID=$!
  release_hold
  local waited=0 rrc size
  while kill -0 "$COPY_PID" 2>/dev/null && [ "$waited" -lt "$((TOOL_READ_WAIT * 5))" ]; do
    sleep 0.2
    waited=$((waited + 1))
  done
  if kill -0 "$COPY_PID" 2>/dev/null; then
    # KILL, and no wait for it: a read stuck in the kernel must not hold this shell past
    # the limit. cleanup sends KILL once more on the way out.
    kill -9 "$COPY_PID" 2>/dev/null
    no_tool "reading the installed dropbox-run did not finish within ${TOOL_READ_WAIT}s (it is not a regular file)" install
    return 1
  fi
  wait "$COPY_PID"; rrc=$?
  COPY_PID=""
  if [ "$rrc" -ne 0 ]; then
    echo "dropbox-run $PIN_VERSION is installed, but it could not be read into its checked copy; nothing was run. This is not a case for install-tool or for the Finder route: report this message" >&2
    return 2
  fi
  # A size or a digest that could not be taken is not a size that is too large or a digest
  # that differs: only what was measured sends Claude to install-tool or to Finder.
  size="$(/usr/bin/stat -f %z "$copy" 2>/dev/null)" || size=""
  case "$size" in
    ''|*[!0123456789]*)
      echo "dropbox-run $PIN_VERSION is installed, but the size of its checked copy could not be read; nothing was run. This is not a case for install-tool or for the Finder route: report this message" >&2
      return 2 ;;
  esac
  if [ "$size" -gt "$TOOL_MAX_BYTES" ]; then
    rm -f "$copy"
    no_tool "the installed dropbox-run is larger than ${TOOL_MAX_BYTES} bytes; it is not used" install
    return 1
  fi
  if ! actual="$(sha256_of "$copy")"; then
    echo "dropbox-run $PIN_VERSION is installed, but the SHA-256 of its checked copy could not be taken; nothing was run. This is not a case for install-tool or for the Finder route: report this message" >&2
    return 2
  fi
  if [ "$actual" != "$PIN_SHA" ]; then
    no_tool "the installed dropbox-run does not match this plugin's pin" install
    return 1
  fi
  /bin/chmod 500 "$copy" || {
    echo "dropbox-run $PIN_VERSION is installed, but its checked copy could not be made runnable; nothing was run. This is not a case for install-tool or for the Finder route: report this message" >&2
    return 2; }
  # Only now, with a tool that matched the pin: a copy folder whose tool was ended before it
  # could remove it (KILL, or a signal while the executable was being loaded) is removed
  # once it is more than a day old. No subcommand runs that long from its copy (the runner
  # runs from the run folder's own). An invocation whose tool is not there or does not match
  # (exit 10), or whose copy could not be prepared (exit 1 from find_tool), never gets here
  # and removes nothing but its own copy folder; one whose tool matched has removed the old
  # folders by now, whatever the tool then exits with. The trailing slash lets find enter a
  # base that is a link to a folder.
  /usr/bin/find "$base/" -maxdepth 1 -type d -name 'tool.*' -user "$ME" -mtime +1 ! -path "$TOOL_COPY_DIR" -exec /bin/rm -rf {} + 2>/dev/null
  TOOL="$copy"
  return 0
}

# find_tool for a subcommand: exit 10 when there is no tool to use, exit 1 when the pinned
# tool is installed but could not be prepared.
need_tool() {
  find_tool
  case "$?" in
    0) return 0 ;;
    2) exit 1 ;;
    *) exit 10 ;;
  esac
}

# Replaces this shell with the tool (exec), so INT, TERM and HUP reach the tool itself and
# its exit status is the subcommand's: nothing is passed on and nothing is waited for. A
# shell that stays to pass signals on cannot tell when its child has become the tool (bash
# 3.2 does not hold signals back across a fork; measured on macOS 27.3: a signal sent right
# after the fork was lost more often than not), so it does not stay. The private copy of an
# installed tool is removed by the tool when it ends (DROPBOX_FIX_TOOL_COPY_DIR tells it
# which folder); a tool that is killed leaves that folder behind.
#
# Until the exec itself this shell keeps its traps and still knows the copy: a signal that
# arrives before the tool is started ends the shell through on_signal, the tool is not
# started, and the EXIT trap removes the copy. What else this shell holds (temporary files,
# children) is cleaned up first, because after a successful exec no trap of it runs. With
# execfail an exec that fails comes back here instead of ending the shell without a word.
run_tool() {
  cleanup keep-copy
  shopt -s execfail
  if [ -n "$TOOL_COPY_DIR" ]; then
    DROPBOX_FIX_TOOL_COPY_DIR="$TOOL_COPY_DIR" exec "$TOOL" "$@"
  else
    # DROPBOX_FIX_TOOL: nothing was copied, so the tool is told of no copy to remove,
    # whatever the caller's environment holds.
    unset DROPBOX_FIX_TOOL_COPY_DIR
    exec "$TOOL" "$@"
  fi
  echo "could not start dropbox-run" >&2
  exit 1
}

# rename(2) through JXA: unlike mv, it never moves the file into a folder that stands at the
# destination; it fails and the source stays. /usr/bin/osascript by its full path, not PATH.
rename_file() { # from to
  local out
  out="$(/usr/bin/osascript -l JavaScript -e 'function run(a){ObjC.import("stdio");return $.rename(a[0],a[1])===0?"renamed":"failed"}' "$1" "$2" 2>/dev/null)" || return 1
  [ "$out" = renamed ]
}

install_tool() {
  local dir url actual dest
  if ! read_pin; then
    echo "this version of the plugin pins no dropbox-run tool; nothing to install" >&2
    exit 10
  fi
  dir="$HOME/.local/share/mac-dropbox/bin"
  dest="$dir/dropbox-run-$PIN_VERSION"
  # installed=<path> is one line of the result: a home folder whose name holds a line break
  # cannot be reported that way.
  case "$dest" in *$'\n'*|*$'\r'*)
    echo "the home folder's path holds a line break; nothing was installed" >&2; exit 1 ;;
  esac
  ( umask 077; /bin/mkdir -p -- "$dir" ) || { echo "could not create $dir" >&2; exit 1; }
  # INSTALL_TMP is removed by cleanup on every way out, a signal during the download
  # included; it is cleared once the file has its final name.
  INSTALL_TMP="$(mktemp "$dir/.dropbox-run.XXXXXX")" || { INSTALL_TMP=""; echo "could not create a file in $dir" >&2; exit 1; }
  url="https://github.com/MacHelpdesk/mac-dropbox/releases/download/v$PIN_VERSION/dropbox-run"
  # In the background and waited for: a signal to this shell is handled at once (bash holds
  # a trap back while a foreground command runs), and cleanup stops curl and removes the
  # partial file. --max-time bounds a transfer that stalls.
  HOLD=yes
  curl -fsSL --proto '=https' --max-time 300 -o "$INSTALL_TMP" "$url" &
  CURL_PID=$!
  release_hold
  if ! wait "$CURL_PID"; then
    CURL_PID=""
    echo "could not download $url" >&2
    exit 1
  fi
  CURL_PID=""
  if ! actual="$(sha256_of "$INSTALL_TMP")"; then
    echo "the SHA-256 of the downloaded dropbox-run could not be taken; nothing was installed" >&2
    exit 1
  fi
  if [ "$actual" != "$PIN_SHA" ]; then
    echo "the downloaded dropbox-run does not match this plugin's pin; nothing was installed" >&2
    exit 1
  fi
  if [ -L "$dest" ] || { [ -e "$dest" ] && [ ! -f "$dest" ]; }; then
    echo "$dest is not a regular file; nothing was installed" >&2
    exit 1
  fi
  # rename_file, not mv: something that becomes a folder at the destination after the check
  # above makes the rename fail instead of taking the file in.
  if ! { /bin/chmod 755 "$INSTALL_TMP" && rename_file "$INSTALL_TMP" "$dest"; }; then
    echo "could not install $dest" >&2
    exit 1
  fi
  INSTALL_TMP=""
  echo "installed=$dest"
}

# A whole number of 1 to 5 digits.
is_seconds() {
  case "$1" in
    [0-9]|[0-9][0-9]|[0-9][0-9][0-9]|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9][0-9][0-9]) return 0 ;;
  esac
  return 1
}

download_via_terminal() { # path
  local pause
  [ -n "${1:-}" ] || usage
  is_seconds "$OSA_WAIT" || { echo "DROPBOX_FIX_OSA_WAIT must be a whole number of seconds (1 to 5 digits)" >&2; usage; }
  pause="${DROPBOX_FIX_PAUSE-180}"
  is_seconds "$pause" || { echo "DROPBOX_FIX_PAUSE must be a whole number of seconds (1 to 5 digits)" >&2; usage; }
  dropbox_path "$1" || exit 1
  need_tool
  run_tool launch --script "$SELF" --iopolicy "$IOPOLICY_JS" --pause "$((10#$pause))" \
    --osa-wait "$((10#$OSA_WAIT))" -- "$DBX_PHYS"
}

# Run by dropbox-run launch with the copy of this script inside a run folder: the scan's
# file lists stay in that folder (scan, removed on exit), and the result is one line,
# online_only=N, or an exit code (1, 4, 7).
preflight() { # path
  local free
  [ -n "${1:-}" ] || usage
  if [ -z "${DROPBOX_FIX_RUN_DIR:-}" ]; then
    echo "preflight runs only inside a run folder, started by dropbox-run launch" >&2
    exit 64
  fi
  dropbox_path "$1" || exit 1
  TMPD="$DROPBOX_FIX_RUN_DIR/scan"
  ( umask 077; /bin/mkdir -- "$TMPD" ) || { echo "could not create $TMPD; Terminal was not asked" >&2; TMPD=""; exit 1; }
  scan "$DBX_PHYS"
  if [ "$SCAN_ERRORS" -gt 0 ]; then
    echo "could not read every file under the path ($SCAN_ERRORS error(s): a subfolder that cannot be listed, a list that could not be written or read, or a file whose flags cannot be read); Terminal was not asked" >&2
    exit 7
  fi
  if [ "$ONLINE" -eq 0 ]; then
    say "online_only=0"
    return 0
  fi
  free="$(free_bytes "$DBX_PHYS")"
  if [ -z "$free" ]; then
    echo "could not read the free space on this volume; downloading anyway" >&2
  elif [ "$free" -lt "$ONLINE_BYTES" ]; then
    echo "not enough free space: free_bytes=$free, online_only_bytes=$ONLINE_BYTES; Terminal was not asked" >&2
    exit 4
  fi
  say "online_only=$ONLINE"
}

# A run id is 8 ASCII letters or digits.
check_run_id() {
  case "$1" in
    ????????) ;;
    *) echo "a run id is 8 letters or digits" >&2; usage ;;
  esac
  case "$1" in *[!"$SAFE_CHARS"]*) echo "a run id is 8 letters or digits" >&2; usage ;; esac
}

terminal_result() { # run id [seconds]
  [ -n "${1:-}" ] || usage
  check_run_id "$1"
  TOOL_USE=run
  if [ "$#" -ge 2 ]; then
    is_seconds "$2" || { echo "SECONDS must be a whole number of 1 to 5 digits" >&2; usage; }
  fi
  need_tool
  if [ "$#" -ge 2 ]; then
    run_tool result "$1" "$((10#$2))"
  fi
  run_tool result "$1"
}

terminal_cancel() { # run id
  [ -n "${1:-}" ] || usage
  check_run_id "$1"
  TOOL_USE=run
  need_tool
  run_tool cancel "$1"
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
  local old new found=0 waited=0
  old="$(fpd_pid)" || found=$?
  if [ "$found" -gt 1 ]; then
    echo "fileproviderd could not be looked up (pgrep failed with exit status $found); nothing was signalled" >&2
    exit 1
  fi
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
    found=0
    new="$(fpd_pid)" || found=$?
    if [ -n "$new" ] && [ "$new" != "$old" ]; then
      echo "fileproviderd restarted: pid $old -> $new after ${waited}s"
      echo "the Dropbox domain needs a minute or two to start; then run: dropbox-fix.sh probe"
      exit 0
    fi
    sleep 1
    waited=$((waited + 1))
  done
  if [ "$found" -gt 1 ]; then
    echo "fileproviderd (pid $old) was signalled, but it could not be looked up afterwards (pgrep failed with exit status $found); whether a new one is running is not known" >&2
    echo "run dropbox-fix.sh probe in a minute or two" >&2
    exit 2
  fi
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
  install-tool)          install_tool ;;
  preflight)             preflight "${2:-}" ;;
  *)                     usage ;;
esac
