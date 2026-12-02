#!/bin/bash
# check-privacy — fail when a tracked file contains details of someone's environment.
#
# This repo is public and its tool reads a dump that names File Provider domains by
# UUID and prints paths under the home directory. None of that belongs in the repo.
# Fixtures and examples use the all-zero UUID and paths without a user name.
#
# Checked, and only these:
#   1. a full IPv4 address in a private range (10/8, 172.16/12, 192.168/16, 169.254/16)
#   2. an absolute home path (/Users/<name>/ or /home/<name>/)
#   3. a UUID other than 00000000-0000-0000-0000-000000000000
#   4. an email address, except at the three example domains (example.com, example.org,
#      example.net and their subdomains, in any letter case). The local part is RFC 5322
#      atext and dots; the domain is taken as whole labels, so a top-level label that runs
#      into digits is not an address and is not cut short. Spectra writes `created_by` and `archived_by` as
#      "name <email>" from git config into docs/spectra/changes/**/.openspec.yaml; keep the
#      name and remove the address (MacHelpdesk/mac-dropbox#12).
#
# The rules apply to the contents and to the names of tracked files. Outside a git work
# tree, or when git cannot search it, the script exits 2 instead of passing (#15).
#
# Known boundaries (#15), not fixed: binary files are skipped (-I); nothing runs this
# before a commit (to do so, link it as .git/hooks/pre-commit: ln -s
# ../../scripts/check-privacy.sh .git/hooks/pre-commit); an @2x image name, an SSH
# remote such as git@ and RFC 2606 .test/.invalid addresses are flagged; a quoted local
# part and a non-ASCII domain are not.
#
# Usage: scripts/check-privacy.sh        (from the repo root)

set -u

cd "$(dirname "$0")/.." || exit 2

PRIVATE_IP='(^|[^0-9.])(10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}|192\.168\.[0-9]{1,3}\.[0-9]{1,3}|169\.254\.[0-9]{1,3}\.[0-9]{1,3})([^0-9]|$)'
HOME_PATH='/(Users|home)/[A-Za-z0-9._-]+/'
UUID='[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}'
ZERO_UUID='00000000-0000-0000-0000-000000000000'
# the match takes what follows the top-level label: any run of dots, then one character that
# cannot continue a label (or the end of the line). So a label is never cut short, and a dot
# counts as an end only when no label follows it (u@host.ab.test123 is not an address). That
# trailing punctuation is removed before the example check.
EMAIL="[A-Za-z0-9.!#\$%&'*+/=?^_\`{|}~-]+@([A-Za-z0-9-]+\\.)+[A-Za-z]{2,}(\\.*([^A-Za-z0-9.-]|\$))"
EXAMPLE_EMAIL='@([A-Za-z0-9-]+\.)*example\.(com|org|net)$'

# Without a work tree, or when git cannot search it, every rule below would read nothing
# and the check would pass: stop instead (#15).
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "not inside a git work tree: nothing was checked" >&2
  exit 2
fi
git grep -q -I -e x -- . >/dev/null 2>&1
if [ "$?" -gt 1 ]; then
  echo "git grep could not search the tracked files: nothing was checked" >&2
  exit 2
fi
if ! names="$(git -c core.quotepath=off ls-files -- . ':(exclude)scripts/check-privacy.sh')"; then
  echo "git ls-files could not list the tracked files: nothing was checked" >&2
  exit 2
fi

found=0
report() { # label pattern
  local hits
  hits="$(git grep -n -I -E "$2" -- . ':(exclude)scripts/check-privacy.sh' 2>/dev/null)"
  if [ -n "$hits" ]; then
    printf '%s:\n%s\n\n' "$1" "$hits"
    found=1
  fi
}

report "private IPv4 address" "$PRIVATE_IP"
report "absolute home path" "$HOME_PATH"

uuids="$(git grep -n -I -E "$UUID" -- . ':(exclude)scripts/check-privacy.sh' 2>/dev/null | sed "s/$ZERO_UUID//g" | grep -E "$UUID")"
if [ -n "$uuids" ]; then
  printf 'UUID:\n%s\n\n' "$uuids"
  found=1
fi

# each address on a line is checked on its own, so an example address cannot hide a real one;
# the example pattern is anchored at the end of each `path:line:address` output line, so an
# example domain in a file's path cannot hide a real address inside that file
emails="$(git grep --no-color -n -I -o -E "$EMAIL" -- . ':(exclude)scripts/check-privacy.sh' 2>/dev/null \
  | sed -E 's/[^A-Za-z]+$//' | grep -viE "$EXAMPLE_EMAIL")"
if [ -n "$emails" ]; then
  printf 'email address:\n%s\n\n' "$emails"
  found=1
fi

# The same four rules on the tracked file names (#15).
name_report() { # label hits
  if [ -n "$2" ]; then
    printf '%s (file name):\n%s\n\n' "$1" "$2"
    found=1
  fi
}
name_report "private IPv4 address" "$(printf '%s\n' "$names" | grep -E "$PRIVATE_IP")"
name_report "absolute home path" "$(printf '%s\n' "$names" | grep -E "$HOME_PATH")"
name_report "UUID" "$(printf '%s\n' "$names" | sed "s/$ZERO_UUID//g" | grep -E "$UUID")"
name_report "email address" "$(printf '%s\n' "$names" | grep -oE "$EMAIL" | sed -E 's/[^A-Za-z]+$//' | grep -viE "$EXAMPLE_EMAIL")"

if [ "$found" -eq 0 ]; then
  echo "privacy check passed"
else
  echo "privacy check failed: replace the values above with RFC 5737 addresses, the all-zero UUID or placeholders" >&2
fi
exit "$found"
