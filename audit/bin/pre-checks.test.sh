#!/usr/bin/env bash
# Pins the secret scan of pre-checks.sh: every pattern is still reported with file, line and name after the
# one-grep prefilter, in tracked and untracked files. The fake secrets are assembled at run time, so this file is clean.
# Usage: bash audit/bin/pre-checks.test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/pre-checks-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
FAIL=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$2] got [$3]"; FAIL=$((FAIL + 1)); fi; }
G() { git -c user.email=t@t -c user.name=t "$@"; }
x() { printf "%0.s$1" $(seq 1 "$2"); }

git init -q -b main "$TMP/r"; cd "$TMP/r" || exit 1
echo base > tracked.txt; G add -A; G commit -qm init

lines=(
  "harmless"
  "AWS_SECRET_ACCESS""_KEY"
  "AKIA""$(x A 16)"
  "-----BEGIN RSA PRIVATE"" KEY-----"
  "ghp""_$(x a 36)"
  "github""_pat_$(x a 82)"
  "sk""-$(x a 32)"
  "xoxb""-$(x 1 10)"
  "SG"".$(x a 22).$(x b 43)"
  "AIza""$(x a 35)"
  "pass""word = $(x z 16)"
  "also harmless"
)
names=(aws-credential-keyword aws-access-key-id pem-private-key github-token github-fine-grained-pat openai-or-anthropic-api-key slack-token sendgrid-api-key google-api-key generic-secret-assignment)
printf '%s\n' "${lines[@]}" > new.txt
printf '%s\n' "${lines[@]}" >> tracked.txt

want=""
for f in new.txt:2 tracked.txt:3; do
  n=${f#*:}
  for name in "${names[@]}"; do want+="${f%:*}:$n: $name"$'\n'; n=$((n + 1)); done
done
got=$(bash "$HERE/pre-checks.sh" | sed -n '/^SECRET_SCAN_RESULT=FINDINGS/,/^---/p' | grep '\.txt:')
check "every pattern is reported with its line, harmless lines are not" "${want%$'\n'}" "$got"

rm new.txt; git checkout -q -- tracked.txt; echo harmless > new.txt
check "harmless additions are clean" "SECRET_SCAN_RESULT=CLEAN" "$(bash "$HERE/pre-checks.sh" | head -1)"

[ "$FAIL" = 0 ] && echo "all passed"; exit "$FAIL"
