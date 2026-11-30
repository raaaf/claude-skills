#!/usr/bin/env bash
# Tests for orch_usage_report in lib-orchestrator.sh: cost and week sum each run under their own
# timeout, a timed-out part prints n/a without taking the other down, the cost is saved to the state.
# A fake run-cost script (ORCH_USAGE_RC) and a temp HOME stand in for the real transcripts; the real
# ~/.claude/projects is never scanned.
# Usage: bash bin/orch-usage-report.test.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
export HOME="$TMP/home"
WORK="$TMP/work"
mkdir -p "$HOME/.claude/projects" "$WORK"
cd "$WORK" || exit 1
export AUDIT_BIN="$HERE"
# shellcheck source=lib-orchestrator.sh
. "$HERE/lib-orchestrator.sh"
trap 'orch_progress_release >/dev/null 2>&1; orch_state_clear; rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
check() { # name, expected, actual
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
    PASS=$((PASS + 1))
  else
    echo "FAIL $1: expected [$2] got [$3]"
    FAIL=$((FAIL + 1))
  fi
}
field() { # key, line
  printf '%s' "$2" | tr ' ' '\n' | sed -n "s/^$1=//p"
}

# Fake run-cost.sh: FAKE_SLOW=window|session delays that call by 6 s.
cat > "$TMP/fake-rc.sh" <<'FAKE'
#!/usr/bin/env bash
if [ "$1" = "--window" ]; then
  [ "${FAKE_SLOW:-}" = window ] && sleep 6
  echo "WINDOW sessions=1 usd=50.00"
else
  [ "${FAKE_SLOW:-}" = session ] && sleep 6
  echo "COST agents=1 turns=1 usd=1.23 x"
fi
FAKE
export ORCH_USAGE_RC="$TMP/fake-rc.sh"

orch_progress_claim >/dev/null 2>&1
orch_usage_start >/dev/null
# A transcript carrying the mark, so the per-session path is taken (the --latest path would also hit the fake).
mkdir -p "$HOME/.claude/projects/p"
echo "$AUDIT_USAGE_MARK" > "$HOME/.claude/projects/p/s.jsonl"

# 1. fast fake
out=$(ORCH_USAGE_TIMEOUT=10 orch_usage_report)
check "fast: audit cost" "1.23" "$(field AUDIT_COST_USD "$out")"
check "fast: week sum" "50.00" "$(field WEEK_USD "$out")"

# 4. the cost is saved for later blocks (fresh state load in a subshell)
saved=$( unset AUDIT_COST_USD; orch_state_load; printf '%s' "${AUDIT_COST_USD:-}" )
check "cost saved to state" "1.23" "$saved"

# 2. slow week sum
s=$(date +%s)
out=$(FAKE_SLOW=window ORCH_USAGE_TIMEOUT=2 orch_usage_report)
e=$(date +%s)
check "slow week: audit cost survives" "1.23" "$(field AUDIT_COST_USD "$out")"
check "slow week: week n/a" "n/a" "$(field WEEK_USD "$out")"
check "slow week: returns in under 5 s" "yes" "$([ $((e - s)) -lt 5 ] && echo yes || echo no)"

# 3. slow session cost
out=$(FAKE_SLOW=session ORCH_USAGE_TIMEOUT=2 orch_usage_report)
check "slow cost: audit cost n/a" "n/a" "$(field AUDIT_COST_USD "$out")"
check "slow cost: week survives" "50.00" "$(field WEEK_USD "$out")"

# 5. no T0 (no orch_usage_start)
orch_state_clear
unset AUDIT_USAGE_T0 AUDIT_USAGE_MARK
out=$(ORCH_USAGE_TIMEOUT=10 orch_usage_report)
check "no T0: audit cost n/a" "n/a" "$(field AUDIT_COST_USD "$out")"
check "no T0: week still a number" "50.00" "$(field WEEK_USD "$out")"

echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
