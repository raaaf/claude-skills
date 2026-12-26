#!/usr/bin/env bash
# Pins check-i18n-keys.sh: PHP key gaps are reported in both directions with an absolute and a relative root,
# an aborting php never yields OK, and Android compares against the main source set.
# Usage: bash audit/bin/check-i18n-keys.test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/i18n-keys-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
FAIL=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$2] got [$3]"; FAIL=$((FAIL + 1)); fi; }
run() { bash "$HERE/check-i18n-keys.sh" "$1"; }

git init -q -b main "$TMP/php"; mkdir -p "$TMP/php/lang/de" "$TMP/php/lang/en"
echo "<?php return ['a' => 'x', 'only_de' => 'x', 'n' => ['b' => 'x']];" > "$TMP/php/lang/de/app.php"
echo "<?php return ['a' => 'x', 'n' => ['b' => 'x', 'only_en' => 'x']];" > "$TMP/php/lang/en/app.php"
want=$'MISSING en: app.only_de\nMISSING de: app.n.only_en\nI18N_RESULT=MISSING (2 gaps)'
check "gaps in both directions, absolute root" "$want" "$(run "$TMP/php")"
check "gaps in both directions, relative root" "$want" "$(cd "$TMP/php" && run .)"

mkdir "$TMP/bin"; printf '#!/bin/sh\nexit 255\n' > "$TMP/bin/php"; chmod +x "$TMP/bin/php"
check "an aborting php is reported, not OK" $'MISSING en: (php key comparison aborted)\nI18N_RESULT=MISSING (1 gaps)' \
  "$(PATH="$TMP/bin:$PATH" run "$TMP/php")"

git init -q -b main "$TMP/android"
res() { mkdir -p "$TMP/android/app/src/$1"; shift; { echo '<resources>'; for k in "$@"; do echo "  <string name=\"$k\">x</string>"; done; echo '</resources>'; } > "$d/strings.xml"; }
for spec in "debug/res/values a" "main/res/values a b" "main/res/values-de a"; do
  set -- $spec; d="$TMP/android/app/src/$1"; res "$@"
done
check "Android compares against src/main, not src/debug" $'MISSING de: b\nI18N_RESULT=MISSING (1 gaps)' "$(run "$TMP/android")"

[ "$FAIL" = 0 ] && echo "all passed"; exit "$FAIL"
