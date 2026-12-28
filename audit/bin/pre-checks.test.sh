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

# Reported gaps of 2026-12-26: single quotes, PHP arrays, file names git quotes, newer key formats.
gaps=(
  "generic-secret-assignment|pass""word = '$(x z1 8)'"
  "generic-secret-assignment|'api""_key' => '$(x z1 8)',"
  "openai-or-anthropic-api-key|sk""-proj-$(x aB_- 12)"
  "openai-or-anthropic-api-key|sk""-ant-api03-$(x aB_- 24)"
  "github-token|ghu""_$(x a 36)"
  "aws-access-key-id|ASIA""$(x B 16)"
  "slack-token|xapp""-1-$(x A1 10)"
  "stripe-key|sk""_live_$(x a1 12)"
  "stripe-key|whsec""_$(x a1 16)"
  "google-api-key|key AQ"".$(x Ab8_ 10)"
  "gitlab-token|glpat""-$(x a1 10)"
  "npm-token|npm""_$(x a1 18)"
  "sentry-token|sntrys""_$(x a1 20)"
  "onepassword-service-token|ops""_$(x eyJ 20)"
)
for g in "${gaps[@]}"; do
  printf '%s\n' "${g#*|}" > new.txt
  check "gap: ${g%%|*} $(printf '%s' "${g#*|}" | cut -c1-12)" "new.txt:1: ${g%%|*}" "$(bash "$HERE/pre-checks.sh" | sed -n 2p)"
done
printf '%s\n' "{\\\"api""_key\\\": \\\"$(x ab1 7)\\\"}" > new.txt
check "gap: escaped JSON" "new.txt:1: generic-secret-assignment" "$(bash "$HERE/pre-checks.sh" | sed -n 2p)"
printf '%s\n' "let fantasiaBackgroundColorName = 1" ".risk-admin-dashboard-navigation-container-wide" "'current_password' => 'current_password'," > new.txt
check "ordinary code is clean" "SECRET_SCAN_RESULT=CLEAN" "$(bash "$HERE/pre-checks.sh" | head -1)"
echo harmless > new.txt
for f in Schlüssel.txt "mit leer.txt"; do
  echo base > "$f"; G add "$f"; G commit -qm "$f"; printf '%s\n' "ghp""_$(x a 36)" >> "$f"
  check "tracked file name $f" "$f:2: github-token" "$(bash "$HERE/pre-checks.sh" | sed -n 2p)"
  git checkout -q -- "$f"
done
printf '%s\n' "ghp""_$(x a 36)" > Übersicht.txt
check "untracked file name with umlaut" "Übersicht.txt:1: github-token" "$(bash "$HERE/pre-checks.sh" | sed -n 2p)"
rm Übersicht.txt

[ "$FAIL" = 0 ] && echo "all passed"; exit "$FAIL"
