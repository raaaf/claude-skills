#!/usr/bin/env bash
#
# Pins how check-outdated.sh reads the pip-audit verdict.
set -euo pipefail
SCRIPT="$(cd "$(dirname "$0")" && pwd)/check-outdated.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/bin" "$TMP/project"
: > "$TMP/project/requirements.txt"
printf '#!/bin/sh\necho "$FAKE_OUTPUT"\n' > "$TMP/bin/pip-audit"
chmod +x "$TMP/bin/pip-audit"

fail=0
check() {
  local want="$1" output="$2" got
  got=$(FAKE_OUTPUT="$output" PATH="$TMP/bin:$PATH" bash "$SCRIPT" "$TMP/project" --security-only | grep '^DEP_SECURITY_RESULT=')
  if [ "$got" = "DEP_SECURITY_RESULT=$want" ]; then printf 'PASS %s: %s\n' "$want" "$output"
  else printf 'FAIL want=%s: %s\n  got: %s\n' "$want" "$output" "$got" >&2; fail=1; fi
}

check 'VULNS (2)' 'Found 2 known vulnerabilities in 1 package'
check 'CLEAN' 'No known vulnerabilities found'
[ "$fail" = 0 ]
