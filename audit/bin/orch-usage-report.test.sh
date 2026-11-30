#!/usr/bin/env bash
# Tests for orch_usage_report in lib-orchestrator.sh: the cost runs under its own timeout (a timed-out
# cost prints n/a), the week sum is read from a cache and refreshed by a detached background job, the
# cost is saved to the state.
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
export ORCH_USAGE_CACHE="$TMP/cache/usage-week.cache"
CACHE="$ORCH_USAGE_CACHE"
# Waits out a running background refresh (its lock directory) before the temp dir goes away.
wait_idle() { local i=0; while [ -d "$CACHE.lock" ] && [ "$i" -lt 150 ]; do sleep 0.1; i=$((i + 1)); done; }
trap 'wait_idle; orch_progress_release >/dev/null 2>&1; orch_state_clear; rm -rf "$TMP"' EXIT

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

# Fake run-cost.sh: FAKE_SLOW=window|session delays that call by 6 s; a --window call is logged to FAKE_MARK.
cat > "$TMP/fake-rc.sh" <<'FAKE'
#!/usr/bin/env bash
if [ "$1" = "--window" ]; then
  echo x >> "$FAKE_MARK"
  [ "${FAKE_SLOW:-}" = window ] && sleep 6
  echo "WINDOW sessions=1 usd=50.00"
else
  [ "${FAKE_SLOW:-}" = session ] && sleep 6
  echo "COST agents=1 turns=1 usd=1.23 x"
fi
FAKE
export ORCH_USAGE_RC="$TMP/fake-rc.sh"
export FAKE_MARK="$TMP/window.calls"

# current week's reset epoch, same inputs as the report
reset=$(bash -c '. "$1"; orch__usage_conf; orch__week_reset_epoch "$(date +%s)" "$WEEK_RESET_DOW" "$WEEK_RESET_HOUR" "$WEEK_RESET_TZ"' _ "$HERE/lib-orchestrator.sh")
seed() { # reset_epoch computed_epoch usd
  mkdir -p "$(dirname "$CACHE")"
  printf '%s %s %s\n' "$1" "$2" "$3" > "$CACHE"
}
wait_cache() { # poll up to 10 s until the cache's third field equals $1
  local i=0 r c u
  while [ "$i" -lt 100 ]; do
    r="" c="" u=""
    [ -r "$CACHE" ] && { read -r r c u < "$CACHE" || true; }
    [ "$u" = "$1" ] && [ "$r" = "$reset" ] && return 0
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}
reset_cache() { wait_idle; rm -f "$CACHE" "$FAKE_MARK"; }

orch_progress_claim >/dev/null 2>&1
orch_usage_start >/dev/null
# A transcript carrying the mark, so the per-session path is taken (the --latest path would also hit the fake).
mkdir -p "$HOME/.claude/projects/p"
echo "$AUDIT_USAGE_MARK" > "$HOME/.claude/projects/p/s.jsonl"
now=$(date +%s)

# 1. cache valid and fresh: the cached value, no window call at all
seed "$reset" "$now" "7.00"
out=$(ORCH_USAGE_TIMEOUT=10 orch_usage_report)
sleep 1
check "fresh cache: audit cost" "1.23" "$(field AUDIT_COST_USD "$out")"
check "fresh cache: week is the cached value" "7.00" "$(field WEEK_USD "$out")"
check "fresh cache: no window call" "no" "$([ -f "$FAKE_MARK" ] && echo yes || echo no)"

# the cost is saved for later blocks (fresh state load in a subshell)
saved=$( unset AUDIT_COST_USD; orch_state_load; printf '%s' "${AUDIT_COST_USD:-}" )
check "cost saved to state" "1.23" "$saved"

# 2. no cache: n/a first, the background refresh fills the cache, the next call prints it
reset_cache
out=$(ORCH_USAGE_TIMEOUT=10 orch_usage_report)
check "no cache: week n/a" "n/a" "$(field WEEK_USD "$out")"
wait_cache "50.00"; check "no cache: refresh wrote the cache" "ok" "$([ $? -eq 0 ] && echo ok || echo timeout)"
wait_idle
out=$(ORCH_USAGE_TIMEOUT=10 orch_usage_report)
check "no cache: second call prints 50.00" "50.00" "$(field WEEK_USD "$out")"

# 3. cache of an older week: n/a, refresh replaces it with the current week
reset_cache
seed "$((reset - 604800))" "$now" "7.00"
out=$(ORCH_USAGE_TIMEOUT=10 orch_usage_report)
check "old week: week n/a" "n/a" "$(field WEEK_USD "$out")"
wait_cache "50.00"; check "old week: refresh started" "ok" "$([ $? -eq 0 ] && echo ok || echo timeout)"

# 4. stale cache of this week: old value now, refresh updates the file
reset_cache
seed "$reset" "$((now - 3600))" "7.00"
out=$(ORCH_USAGE_TIMEOUT=10 orch_usage_report)
check "stale cache: old value printed" "7.00" "$(field WEEK_USD "$out")"
wait_cache "50.00"; check "stale cache: refresh updated the file" "ok" "$([ $? -eq 0 ] && echo ok || echo timeout)"

# 5. slow window: the report returns in time, the refresh runs detached
reset_cache
s=$(date +%s)
out=$(FAKE_SLOW=window ORCH_USAGE_TIMEOUT=2 orch_usage_report)
e=$(date +%s)
check "slow window: audit cost" "1.23" "$(field AUDIT_COST_USD "$out")"
check "slow window: returns in under 5 s" "yes" "$([ $((e - s)) -lt 5 ] && echo yes || echo no)"

# 6. slow session cost: cost n/a, week from the fresh cache survives
reset_cache
seed "$reset" "$(date +%s)" "7.00"
out=$(FAKE_SLOW=session ORCH_USAGE_TIMEOUT=2 orch_usage_report)
check "slow cost: audit cost n/a" "n/a" "$(field AUDIT_COST_USD "$out")"
check "slow cost: week survives" "7.00" "$(field WEEK_USD "$out")"

# 7. no T0 (no orch_usage_start)
orch_state_clear
unset AUDIT_USAGE_T0 AUDIT_USAGE_MARK
out=$(ORCH_USAGE_TIMEOUT=10 orch_usage_report)
check "no T0: audit cost n/a" "n/a" "$(field AUDIT_COST_USD "$out")"
check "no T0: week still a number" "7.00" "$(field WEEK_USD "$out")"

echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
