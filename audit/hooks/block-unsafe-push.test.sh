#!/usr/bin/env bash
#
# Pins block-unsafe-push.sh: a push that lands on main/master needs a fresh audit marker (30 min TTL);
# without one the hook asks. Pushes to any other branch and non-push commands pass untouched
# (owner decision 2026-11-27).
set -euo pipefail
HOOK="$(cd "$(dirname "$0")" && pwd)/${HOOK_UNDER_TEST:-block-unsafe-push.sh}"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"; rm -f "$MARKER"' EXIT
git init -q -b main "$TMP/repo"
git -C "$TMP/repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
CWD=$(cd "$TMP/repo" && pwd)
HASH=$(echo -n "$CWD" | md5 2>/dev/null || echo -n "$CWD" | md5sum | cut -d' ' -f1)
MARKER="/tmp/claude-audit-passed-$HASH"
rm -f "$MARKER"

run() { jq -n --arg c "$1" --arg d "$CWD" '{tool_input:{command:$c},cwd:$d}' | bash "$HOOK"; }
fail=0
check() {
  local want="$1" cmd="$2" out
  out=$(run "$cmd")
  if [ "$want" = allow ] && [ -z "$out" ]; then printf 'PASS allow: %s\n' "$cmd"
  elif [ "$want" = ask ] && printf '%s' "$out" | grep -q '"ask"'; then printf 'PASS ask: %s\n' "$cmd"
  else printf 'FAIL want=%s: %s\n  got: %s\n' "$want" "$cmd" "$out" >&2; fail=1; fi
}

check allow 'git status'
check allow 'git push -u origin feature/x'
check allow 'git push origin fix/main-menu'
check ask 'git push'
check ask 'git push origin'
check ask 'git push origin main'
check ask 'git push origin HEAD:master'
check ask 'git push origin +feature/x:refs/heads/main'
check ask 'git push --all'
check ask "git -C $CWD push"
git -C "$CWD" switch -q -c feature/y
check allow 'git push'
check allow 'git push origin HEAD'
check ask "git -C $CWD push origin main"
check ask 'git push origin feature/z && git push origin main'
check ask 'echo push; git push origin main'
check ask 'git push origin "main"'
check ask "git push origin 'HEAD:main'"
check ask 'git push origin "$B"'
check ask 'git push origin refs/heads/*:refs/heads/*'
check ask 'cd /elsewhere && git push'
check ask 'git --git-dir=/elsewhere/.git push'
check allow 'git push -o ci.skip origin feature/y'
check ask 'git push -o ci.skip origin main'
# The binary resolves under any casing on a case-insensitive volume.
for bin in GIT Git /usr/bin/GIT '\GIT'; do
  check ask "$bin push origin main"
  check allow "$bin push origin feature/y"
done
# A repo path the static parse cannot resolve: a push of HEAD or without a destination may land on main.
for path in '"$W"' '$W' '"${W}"' '"$W/sub"' '"$HOME/Local Sites/x"' '$(pwd)' '"$(git rev-parse --show-toplevel)"' '"$(dirname "$(pwd)")"' '/a/$(git rev-parse HEAD)' '`pwd`' '"`git rev-parse --show-toplevel`"'; do
  check ask "git -C $path push origin HEAD"
  check ask "git -C $path push"
  check ask "git -C $path push origin main"
  check allow "git -C $path push origin feature/y"
  check ask "cd $path && git push origin HEAD"
done
check ask 'git --git-dir="$(git rev-parse --git-dir)" push origin HEAD'
check ask 'GIT_DIR=$D git push origin HEAD'
check ask 'git push origin "$(git branch --show-current)"'
check ask 'git push origin `git branch --show-current`'
# Collapsing a path must not swallow a push that stands between two unrelated quotes or backticks.
check ask 'git -C `pwd` status && git push origin main && echo `date`'
check ask 'grep -- "-C " $F && git push origin main && echo "ok"'
check ask 'cd -- "$W" && git push origin HEAD'
check ask 'cd -P "$W" && git push origin HEAD'
check ask 'cd "$HOME/Local Sites/$S" && git push origin HEAD'
check ask 'GIT_DIR="$(git rev-parse --git-dir)" git push origin main'
check ask 'git -C "$(dirname "$(dirname "$(pwd)")")" push origin main'
check allow 'GIT_DIR="$(git rev-parse --git-dir)" git push origin feature/y'
check allow 'cd -- "$W" && git push origin feature/y'
check allow "git -C $CWD push origin HEAD"
check allow "git -C $CWD push -u origin feature/y"
check allow 'cd /elsewhere && git push origin feature/y'
# A literal repo path with a space: the push is seen, and HEAD is judged by that repo's own branch.
git init -q -b main "$TMP/on main"
git init -q -b feature/x "$TMP/on feature"
for q in '"%s"' "'%s'" '%s'; do
  main_path="$TMP/on main" feature_path="$TMP/on feature"
  [ "$q" = '%s' ] && main_path="$TMP/on\\ main" feature_path="$TMP/on\\ feature"
  m=$(printf "$q" "$main_path") f=$(printf "$q" "$feature_path")
  for opt in '-C ' '--git-dir=' '--git-dir ' '--work-tree='; do
    check ask "git $opt$m push origin main"
    check allow "git $opt$m push origin feature/y"
  done
  check ask "GIT_DIR=$m git push origin main"
  check ask "git -C $m push origin HEAD"
  check ask "git -C $m push"
  check allow "git -C $f push origin HEAD"
  check allow "git -C $f push"
done
check ask 'git -C "/a & b/x" push origin main'
check ask 'git -C /a/"b c d"/x push origin main'
check ask 'git -C "/x/a b"/c\ d push origin main'
check ask "git -C /x/A\\ \\&\\ Rafael\\'s push origin main"
git init -q -b main "$TMP/A & B's (old)"
check ask "git -C \"$TMP/A & B's (old)\" push origin HEAD"
check ask "git -C $TMP/A\\ \\&\\ B\\'s\\ \\(old\\) push"
check ask "git commit -m 'support git -C path' && git -C \"\$(git rev-parse --show-toplevel)\" push origin main && echo 'done'"
check ask 'git commit -m "support git -C path" && git -C "$(git rev-parse --show-toplevel)" push origin main && echo "done"'
check allow 'git push origin @'
check ask 'git push origin @:main'
check ask 'git -C "$W" push origin @'
# A quoted value with a space in front of `push` (a -c setting, an env assignment) does not hide the push.
for pre in 'git -c user.name="A B"' "git -c 'user.name=A B'" 'git -c "user.name=A B" -c x.y=z' 'GIT_SSH_COMMAND="ssh -i k" git' "A='b c' D=\"e f\" git"; do
  check ask "$pre push origin main"
  check allow "$pre push origin feature/y"
done
# HEAD is judged by the repo the command names, not only by the session's directory.
for m in "$TMP/repo-main" "$TMP/on main"; do
  [ -d "$m" ] || git init -q -b main "$m"
  check ask "git --git-dir=\"$m/.git\" push origin HEAD"
  check ask "git --git-dir \"$m/.git\" push origin @"
  check ask "GIT_DIR=\"$m/.git\" git push origin HEAD"
  check ask "cd \"$m\" && git push origin HEAD"
done
git init -q -b feature/x "$TMP/repo-feature"
check allow "git --git-dir=$TMP/repo-feature/.git push origin HEAD"
check allow "GIT_DIR=$TMP/repo-feature/.git git push origin HEAD"
check allow "cd $TMP/repo-feature && git push -u origin HEAD"
check ask 'git --git-dir=/does/not/exist push origin HEAD'
check ask 'cd x $(git push origin main)'
# Text that looks like an option inside a commit message does not garble the quoted repo path.
check ask "git -C \"$TMP/on main\" commit -m \"set timeout=30\" && git -C \"$TMP/on main\" push origin main"
# Subshells, redirections and comments are no part of the refspec.
check ask '(git push origin main)'
check ask 'OUT=$(git push origin main 2>&1)'
check ask '(git push origin HEAD:main)'
check allow '(git push origin feature/y)'
check allow 'OUT=$(git push origin feature/y 2>&1)'
check allow 'git push origin feature/x # note: done'
check allow 'git push origin feature/x 2>/dev/null'
check ask "if cd $TMP/repo-main; then git push origin HEAD; fi"
check ask "OUT=\"\$(cd $TMP/repo-main && git push origin HEAD 2>&1)\""
check ask "cd $TMP/repo-main && (cd $TMP/repo-feature && ls); git push origin HEAD"
# `:` pushes every matching branch; heads/main is main.
check ask 'git push origin :'
check ask 'git push origin +:'
check ask 'git push origin feature/x:heads/main'
check allow 'git push origin :feature/x'
check allow 'git push origin feature/x:heads/feature/x'
git -C "$CWD" switch -q main
check ask 'git push origin @'
check ask 'git push origin 2>&1 | tail -3'
check ask 'git push origin > push.log'
check ask 'git push origin # to main'
check ask 'git push origin +@'
touch "$MARKER"
check allow 'git push origin main'

# A marker recorded for a tree with a new untracked file must hold while the file is still untracked
# (the guard must hash the same tree as orch_tree_hash) and after it is committed.
printf 'new\n' > "$CWD/new.php"
(cd "$CWD" && bash "$(dirname "$HOOK")/../bin/tree-hash.sh") > "$MARKER"
check allow 'git push origin main'
git -C "$CWD" add -A
git -C "$CWD" -c user.email=t@t -c user.name=t commit -q -m add
check allow 'git push origin main'
[ "$fail" = 0 ]
