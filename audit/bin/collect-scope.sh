#!/usr/bin/env bash
#
# Collect audit scope for /audit.
#
# Prints:
#   BASE_REF=<commit-sha used as diff base>
#   ---FILES---
#   <deduped list of changed files>
#
# Diff base resolution order:
#   1. origin/<default-branch> if present
#   2. upstream branch (@{u}) if configured
#   3. merge-base with main/master/develop/trunk
#   4. HEAD~20 as last resort (capped to commit history length)
#
# Usage: bash collect-scope.sh
set -euo pipefail

# shellcheck disable=SC1091
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/lib-git-base.sh"
DEFAULT_BRANCH=$(resolve_default_branch)
BASE_REF=$(resolve_base_ref "$DEFAULT_BRANCH")

echo "BASE_REF=$BASE_REF"

if [ -z "$BASE_REF" ]; then
  echo "WARNING: Could not resolve BASE_REF — diff will be empty" >&2
fi

# --- 3. Collect changed files (deduped) -----------------------------------
FILES=$(
  {
    git -c core.quotePath=false diff --name-only "$BASE_REF"...HEAD 2>/dev/null || true
    git -c core.quotePath=false diff --name-only
    git -c core.quotePath=false diff --name-only --staged
    git -c core.quotePath=false ls-files --others --exclude-standard
  } | grep -v '^$' | grep -vE '(^|/)(\.claude/audits|\.audit)/' | sort -u || true   # audit logs are never a review subject; in scope they set copy/ux to incomplete (2026-09-20)
)

echo "---FILES---"
if [ -n "$FILES" ]; then printf '%s\n' "$FILES"; fi
