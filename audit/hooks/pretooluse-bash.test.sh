#!/usr/bin/env bash
#
# Pins pretooluse-bash.sh and, through it, block-worktree-wide-git.sh: the fast path must not skip an
# uppercase binary, and `checkout -b` is exempt only without a force flag.
set -euo pipefail
HOOK="$(cd "$(dirname "$0")" && pwd)/pretooluse-bash.sh"

fail=0
check() {
  local want="$1" cmd="$2" got=0
  jq -n --arg c "$cmd" '{tool_input:{command:$c},cwd:"/"}' | bash "$HOOK" >/dev/null 2>&1 || got=$?
  if [ "$got" = "$want" ]; then printf 'PASS %s: %s\n' "$want" "$cmd"
  else printf 'FAIL want=%s got=%s: %s\n' "$want" "$got" "$cmd" >&2; fail=1; fi
}

check 0 'ls -la'
check 2 'git reset --hard'
check 2 'GIT reset --hard'
check 2 'Git stash'

check 2 'git checkout -f -b tmp'
check 2 'git checkout -b tmp -f'
check 2 'git checkout --force -b tmp'
check 2 'git checkout -b tmp origin/main --force'
check 2 'git checkout -fb tmp'
check 0 'git checkout -b tmp'
check 0 'git checkout -b fix/foo'
check 0 'git checkout -b tmp origin/main'
check 0 'git checkout -q -b tmp'
check 0 'git checkout -b my-feature'
[ "$fail" = 0 ]
