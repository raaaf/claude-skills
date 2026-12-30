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

# A check that could not run is not clean. Each fake prints its error and exits non-zero.
mkdir "$TMP/node" "$TMP/php"
printf '{}\n' > "$TMP/node/package.json"
printf '{}\n' > "$TMP/php/composer.json"
printf '#!/bin/sh\necho "$FAKE_OUTPUT"\nexit "${FAKE_EXIT:-0}"\n' > "$TMP/bin/npm"
cp "$TMP/bin/npm" "$TMP/bin/composer"
cp "$TMP/bin/npm" "$TMP/bin/pip-audit"
chmod +x "$TMP/bin/npm" "$TMP/bin/composer" "$TMP/bin/pip-audit"
result() { FAKE_OUTPUT="$2" FAKE_EXIT="$3" PATH="$TMP/bin:$PATH" bash "$SCRIPT" "$TMP/$1" ${4:-} | grep "^DEP_${5:-SECURITY}_RESULT=" | sed 's/ (.*//'; }
expect() {
  if [ "$2" = "$3" ]; then printf 'PASS %s\n' "$1"; else printf 'FAIL %s: want %s got %s\n' "$1" "$2" "$3" >&2; fail=1; fi
}
expect 'npm audit error object' 'DEP_SECURITY_RESULT=FAILED' "$(result node '{"error":{"code":"ENOTFOUND"}}' 1 --security-only)"
expect 'npm audit without findings' 'DEP_SECURITY_RESULT=CLEAN' "$(result node '{"metadata":{"vulnerabilities":{"high":0,"critical":0}}}' 0 --security-only)"
expect 'composer audit offline' 'DEP_SECURITY_RESULT=FAILED' "$(result php 'curl error 6 while downloading https://packagist.org/api/security-advisories/' 100 --security-only)"
expect 'composer audit, abandoned only' 'DEP_SECURITY_RESULT=CLEAN' "$(result php 'Found 1 abandoned package:' 2 --security-only)"
expect 'pip-audit offline' 'DEP_SECURITY_RESULT=FAILED' "$(result project 'ConnectionError' 1 --security-only)"
expect 'npm outdated offline' 'DEP_OUTDATED_RESULT=FAILED' "$(result node '' 1 '' OUTDATED)"
mkdir "$TMP/none"
expect 'no ecosystem' 'DEP_SECURITY_RESULT=SKIP' "$(result none '' 0 --security-only)"

[ "$fail" = 0 ]
