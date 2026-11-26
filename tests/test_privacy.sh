#!/bin/bash
# test_privacy — scripts/check-privacy.sh fails on each kind of personal detail it checks
# and passes on the allowed placeholders. Runs the script inside a throwaway git repo.
set -u
cd "$(dirname "$0")/.." || exit 2
SCRIPT="$PWD/scripts/check-privacy.sh"
TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; }

# check TEXT: run check-privacy.sh in a fresh repo whose only file holds TEXT; print its exit status
check() {
  local r="$TMPD/r$RANDOM$RANDOM"
  mkdir -p "$r/scripts" && cp "$SCRIPT" "$r/scripts/"
  printf '%s\n' "$1" > "$r/file.txt"
  (cd "$r" && git init -q && git add -A) || return 99
  /bin/bash "$r/scripts/check-privacy.sh" >/dev/null 2>&1
  echo $?
}

# output TEXT: like check, but print what the script wrote (stdout and stderr) instead of its exit status
output() {
  local r="$TMPD/o$RANDOM$RANDOM"
  mkdir -p "$r/scripts" && cp "$SCRIPT" "$r/scripts/"
  printf '%s\n' "$1" > "$r/file.txt"
  (cd "$r" && git init -q && git add -A) || return 99
  /bin/bash "$r/scripts/check-privacy.sh" 2>&1
}

# The samples are built from pieces so that this file itself holds no value the check flags.
U="us""er"; AT="@"; IP="192.168"".1.20"; ID="12345678-1234""-1234-1234-123456789abc"

# spec-example: privacy-check / addresses that are flagged
for text in "created_by: someone <$U${AT}gmail.com>" "mail me at a.b-c${AT}mail.example-isp.tw"; do
  [ "$(check "$text")" = 1 ] && ok || bad "not flagged: $text"
done
out="$(output "created_by: someone <$U${AT}gmail.com>")"
case "$out" in *"email address:"*"file.txt:1:$U${AT}gmail.com"*) ok ;; *) bad "flagged output lacks the email address: block with file:line:address" ;; esac
case "$(output "contact $U${AT}example.com")" in *"privacy check passed"*) ok ;; *) bad "allowed value did not print privacy check passed" ;; esac

# spec-example: privacy-check / an example address does not hide a real one on the same line
[ "$(check "a $U${AT}example.com and b $U${AT}gmail.com")" = 1 ] && ok || bad "an example address hid a real one on the same line"

# spec-example: privacy-check / allowed values
for text in "contact $U${AT}example.com" "x${AT}sub.example.org" "y${AT}example.net" "Refs #9 @ 3 GB" "user${AT}localhost"; do
  [ "$(check "$text")" = 0 ] && ok || bad "flagged an allowed value: $text"
done

# spec-example: privacy-check / earlier rules flag and allow
for text in "ip $IP" "/Users/$U/Documents/x" "id $ID"; do
  [ "$(check "$text")" = 1 ] && ok || bad "not flagged: $text"
done
for text in "ip 192.0.2.10" "id 00000000-0000-0000-0000-000000000000"; do
  [ "$(check "$text")" = 0 ] && ok || bad "flagged an allowed value: $text"
done

echo "test_privacy: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
