#!/usr/bin/env bash
#
# PreToolUse hook for the /audit skill.
#
# Blocks `git push` invocations unless a recent audit-passed marker exists for
# the current working directory. The marker is written by the /audit skill
# itself when an audit run completes cleanly and is valid for 30 minutes.
#
# Input: Claude Code PreToolUse hook payload on stdin (JSON with
# `tool_input.command` and `cwd`).
#
# This guard never hard-blocks (its message asks Claude to consult the user
# first, which exit 2 cannot express -- exit 2 denies outright with no way
# back). Instead it mirrors the pattern ~/.claude/settings.json already uses
# for the same `git push` case: print a JSON object with
# hookSpecificOutput.permissionDecision "ask" to stdout and exit 0, which
# makes Claude Code prompt the user instead of blocking or silently
# proceeding.
#
# Exit codes:
#   0 — always (allow, or allow-with-a-relayed-"ask"-prompt via stdout JSON)
set -euo pipefail

input=$(cat)
cmd=$(echo "$input" | jq -r '.tool_input.command')

# Recognize `$(which git)` / `` `which git` `` as a stand-in for the literal
# `git` binary before any other matching happens. Both resolve to the git
# binary at runtime exactly like a bare `git` word does, but the
# anchor/wrapper/binpath grammar below only recognizes `git` as literal
# text, and the parens/backticks around the resolver call are ordinary
# characters to this single-grep guard, so `$(which git) push` sat
# between an unmatched `$(` and the anchor never found a `git` word
# adjacent to `push` on the string's own terms. Substituting the whole
# resolver expression for a literal `git` closes that gap. Only the exact
# `which git` idiom is recognized (the reproduced bypass); `command -v
# git` / `type -p git` are a further extension of the same idea, not
# covered here.
cmd=$(printf '%s' "$cmd" | sed -E 's/(\$\(|`)[[:space:]]*which[[:space:]]+git[[:space:]]*(\)|`)/git/g')

# A repo path built from a substitution, or a quoted one with a variable, can contain spaces
# (`-C "$(git rev-parse --show-toplevel)"`), which the space-separated grammar below cannot step over: the push went
# unseen. Collapse it to one word that keeps the `$`, the mark of a path this parse cannot resolve. The collapsed form
# is checked in addition to the original: a wrongly paired quote or backtick can then never hide a push.
SUBST='\$\(([^()]|\(([^()]|\([^()]*\))*\))*\)|`[^`]*`'
REPO_OPT='(-C[[:space:]]+|--(git-dir|work-tree)[=[:space:]]|GIT_DIR=|GIT_WORK_TREE=)'
collapsed=$(printf '%s' "$cmd" | sed -E \
  -e "s/$REPO_OPT(\"?[^[:space:]\"]*)($SUBST)/\\1\\3\$_/g" \
  -e "s/$REPO_OPT"'"[^"]*\$[^"]*"/\1$_/g')
# A literal path with spaces (quoted or backslash-escaped) becomes one word in a third form: characters that would end
# the word or be stripped below turn into \001-\006 and are turned back when the repo is read. The fourth form does the
# same for the other values that may stand before `push`: `-c user.name="A B"`, `GIT_SSH_COMMAND="ssh -i k"` and the path
# of a `cd`. It is a form of its own because these options also match inside quoted text (`-m "set timeout=30"`).
WORD_OPT="($REPO_OPT"'|-c\s+|(?<![\w.-])(?:cd|pushd)\s+(?:-\S+\s+)*|(?<![\w-])[A-Za-z_]\w*=)'
one_word() {
  printf '%s' "$cmd" | perl -pe '
  s{'"$1"'((?:"(?:\\.|[^"\\])*"|\x27[^\x27]*\x27|\\.|[^\s"\x27;&|\\])+)}{
    my ($opt, $path) = ($1, $4);
    $path =~ s/"((?:\\.|[^"\\])*)"|\x27([^\x27]*)\x27|\\(.)/defined $1 ? $1 =~ s{\\(["\\\$`])}{$1}gr : defined $2 ? $2 : $3/ge;
    $path =~ tr/ \x27"&;|/\001-\006/;
    "$opt$path"
  }ge' 2>/dev/null || true
}
literal="" words=""
case "$cmd" in *push*) literal=$(one_word "($REPO_OPT)"); words=$(one_word "$WORD_OPT") ;; esac
cmd="$cmd
:next-form:
$collapsed
:next-form:
$literal
:next-form:
$words"

# Anchor on `git` in COMMAND POSITION, not as a bare word. The GIT_ANCHOR / WRAPPER / BIN_PATH /
# OPTS grammar below is shared with block-worktree-wide-git.sh (keep the two byte-identical); the
# rationale for every anchor, wrapper and the case-insensitive match is documented there.
#
# Accepted, not fixed, specific to this guard: the same quote-state and per-line `^` limits make a
# quoted or multi-line message such as `git commit -m "we do git push later"` raise an unnecessary
# "ask". The failure direction is an extra confirmation prompt, never a missed push.
GIT_ANCHOR='(^|&&|;|\||&|\(|\{|`|\bthen\b|\bdo\b|\belse\b|!|-exec\b|-execdir\b)\s*'
WRAPPER='(\b(time|command|env|sudo|nohup)\b\s+|\bxargs\b(\s+-\S+)*\s+|[A-Za-z_][A-Za-z0-9_]*=\S*\s+)*'
BIN_PATH='\\?(\S*/)?'
OPTS='(-C\s+\S+\s+|--git-dir=\S+\s+|--work-tree=\S+\s+|(-[A-Za-z]|--[a-z-]+)(=\S+)?(\s+\S+)?\s+)*'
if ! echo "$cmd" | grep -qiE "${GIT_ANCHOR}${WRAPPER}${BIN_PATH}git\s+${OPTS}push"; then
  exit 0
fi

cwd=$(echo "$input" | jq -r '.cwd')

# Owner decision 2026-11-27: agents push feature branches freely; only a push that lands on
# main/master (where a push can deploy) needs the audit marker or the owner's confirmation.
# Every push segment of the command (split on ; & | and newlines) is checked. Protected: an
# explicit main/master destination, --all/--mirror, or no destination (or HEAD, @) while the push
# target of the repo's current branch (@{push}, else its name) is main/master. Fail closed: a
# destination built from $, a backtick or a glob, or a push with no destination whose repo the
# static parse cannot pin (cd/pushd, --git-dir, --work-tree, GIT_DIR=), counts as protected. So does HEAD when the
# repo path holds a $ or a backtick, or names no repo: the branch is unknown. After a cd, HEAD is judged in both
# directories, because a cd inside a subshell does not last.
protected=0
unresolved_repo=0
printf '%s' "$cmd" | grep -qE '(^|[^[:alnum:]_-])(cd|pushd)[[:space:]][^;&|]*[$`]|(--(git-dir|work-tree)[=[:space:]]|GIT_DIR=|GIT_WORK_TREE=)[^[:space:];&|]*[$`]' && unresolved_repo=1
uncertain_repo=0
printf '%s' "$cmd" | grep -qE '(^|[^[:alnum:]_-])(cd|pushd)[[:space:]]|--git-dir|--work-tree|GIT_DIR=|GIT_WORK_TREE=' && uncertain_repo=1
# Absolute path of the word $2, relative to $1: quotes stripped, ~ expanded, the third form's stand-ins turned back.
abs_path() {
  local w="${2//[\"\']/}"
  w="${w/#\~/$HOME}"; w=$(printf '%s' "$w" | tr '\001-\006' " '\"&;|")
  case "$w" in /*) printf '%s' "$w" ;; *) printf '%s' "$1/$w" ;; esac
}
cd_dir="" cd_dirs=()
while IFS= read -r seg; do
  [ "$seg" = :next-form: ] && { cd_dir="" cd_dirs=(); continue; }
  if [[ "$seg" =~ (^|[[:space:]\(\{\`])(cd|pushd)[[:space:]]+(-[^[:space:]]+[[:space:]]+)*([^[:space:]\)]+) ]]; then
    w="${BASH_REMATCH[4]}"
    # A word cut inside its quotes or before an escaped space: the last form holds the whole path.
    case "$w" in
      \"*\"|\'*\') ;;
      *\"*|*\'*|*\\) w="" ;;
    esac
    [ -z "$w" ] || { cd_dir=$(abs_path "${cd_dir:-$cwd}" "$w"); cd_dirs+=("$cd_dir"); }
  fi
  echo "$seg" | grep -qiE "${GIT_ANCHOR}${WRAPPER}${BIN_PATH}git\s+${OPTS}push" || continue
  read -ra toks <<< "$seg"
  base="${cd_dir:-$cwd}" git_dir="" state=pre remote_seen=0 skip_next=0 refspecs=()
  repo="$base"
  for t in ${toks[@]+"${toks[@]}"}; do
    case "$t" in \#*) break ;; esac   # a comment
    t="${t//[\"\']/}"
    case "$t" in *'('*) ;; *) t="${t%%)*}"; [ -n "$t" ] || continue ;; esac   # the end of a subshell
    case "$state" in
      pre) case "${t##*[\(\`]}" in GIT_DIR=*) git_dir="${t#*=}" ;; [Gg][Ii][Tt]|*/[Gg][Ii][Tt]|\\[Gg][Ii][Tt]) state=git ;; esac ;;
      git)
        if [ "$skip_next" = c ]; then repo=$(abs_path "$base" "$t"); skip_next=0
        elif [ "$skip_next" = d ]; then git_dir="$t"; skip_next=0
        elif [ "$t" = -C ]; then skip_next=c
        elif [ "$t" = --git-dir ]; then skip_next=d
        elif [ "${t#--git-dir=}" != "$t" ]; then git_dir="${t#--git-dir=}"
        elif [ "$t" = push ]; then state=args
        fi ;;
      args)
        if [ "$skip_next" = 1 ]; then skip_next=0; continue; fi
        case "$t" in
          [0-9]*[\<\>]|[\<\>]|'>>') skip_next=1 ;;   # a redirection and its target are no refspec
          [0-9]*[\<\>]*|[\<\>]*) ;;
          --all|--mirror) protected=1 ;;
          -o|--push-option|--repo|--receive-pack|--exec) skip_next=1 ;;
          -*) ;;
          *) if [ "$remote_seen" = 0 ]; then remote_seen=1; else refspecs+=("$t"); fi ;;
        esac ;;
    esac
  done
  unresolved=$unresolved_repo
  case "$repo" in *'$'*|*'`'*) unresolved=1 ;; esac
  [ -n "$git_dir" ] && repo=$(abs_path "$repo" "$git_dir")
  current=$(git -C "$repo" branch --show-current 2>/dev/null || true)
  if [ "${#refspecs[@]}" = 0 ]; then
    [ "$uncertain_repo$unresolved" = 00 ] || protected=1
    target=$(git -C "$repo" rev-parse --abbrev-ref --symbolic-full-name '@{push}' 2>/dev/null || true)
    target="${target#*/}"; target="${target:-$current}"
    case "$target" in main|master) protected=1 ;; esac
  fi
  for r in ${refspecs[@]+"${refspecs[@]}"}; do
    case "$r" in *'$'*|*'`'*|*'*'*) protected=1; continue ;; esac
    dst="${r##*:}"; dst="${dst#+}"; dst="${dst#refs/}"; dst="${dst#heads/}"
    if [ "$dst" = HEAD ] || [ "$dst" = @ ]; then
      dst="$current"; [ "$unresolved" = 1 ] && protected=1
      if [ "$repo" = "$cd_dir" ]; then
        for d in "$cwd" "${cd_dirs[@]}"; do
          case "$(git -C "$d" branch --show-current 2>/dev/null || true)" in main|master) protected=1 ;; esac
        done
      fi
    fi
    # An empty destination: `:` pushes every matching branch, and a HEAD whose branch cannot be read is unknown.
    case "$dst" in ""|main|master) protected=1 ;; esac
  done
done <<< "$(printf '%s\n' "$cmd" | tr ';&|' '\n\n\n')"
[ "$protected" = 1 ] || exit 0

hash=$(echo -n "$cwd" | md5 2>/dev/null || echo -n "$cwd" | md5sum 2>/dev/null | cut -d' ' -f1)
marker="/tmp/claude-audit-passed-$hash"

# Marker valid for 30 minutes (1800 s). If fresh, allow the push.
# Do NOT delete the marker here — multiple hooks may check the same marker
# sequentially. The marker expires via TTL (30 min) and is harmless after that.
marker_mtime=$(stat -f%m "$marker" 2>/dev/null || stat -c%Y "$marker" 2>/dev/null || echo 0)
if [ "$marker_mtime" -gt 0 ] && [ $(( $(date +%s) - marker_mtime )) -lt 1800 ]; then
  # Since 2026-09-16 the marker records the tree /audit certified (first line; empty in a
  # marker from before that). A fresh marker for a different tree means the code was edited
  # after the audit: ask, unless every changed path is prose by classify-diff.sh's own
  # definition (a docs-sync edit). Same rule as /ship's gate (orch_marker_matches). A symlink
  # or a file another user owns is not a marker at all.
  if [ -L "$marker" ] || [ ! -O "$marker" ]; then
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"Der /audit-Marker ist ein Symlink oder gehört einem anderen Benutzer und wird nicht anerkannt. Audit jetzt starten, oder direkt pushen?"}}\n'
    exit 0
  fi
  recorded=$(head -1 "$marker" 2>/dev/null || true)
  if [ -n "$recorded" ] && git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
    # Same helper as orch_tree_hash, so untracked files count the same way in marker and guard.
    # A missing helper leaves current empty and the guard fails open.
    treehash="$(dirname "$0")/../bin/tree-hash.sh"
    current=""
    [ -f "$treehash" ] && current=$(cd "$cwd" && bash "$treehash" 2>/dev/null || true)
    if [ -n "$current" ] && [ "$current" != "$recorded" ]; then
      delta=$(git -C "$cwd" diff --name-only "$recorded" "$current" 2>/dev/null || true)
      classify="$(dirname "$0")/../bin/classify-diff.sh"
      cls=""
      [ -n "$delta" ] && [ -f "$classify" ] && cls=$(printf '%s\n' "$delta" | (cd "$cwd" && bash "$classify" --paths 2>/dev/null) | sed -n 's/^DIFF_CLASS=//p')
      if [ "$cls" != "prose" ]; then
        printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"Der /audit-Marker gehört zu einem anderen Stand: seit dem Audit wurden Code-Dateien geändert. Audit erneut laufen lassen, oder direkt pushen?"}}\n'
        exit 0
      fi
    fi
  fi
  exit 0
fi

printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"Kein /audit-Marker vorhanden (oder älter als 30 Min). Vor dem Push wurde kein /audit ausgeführt. Soll ich den Audit jetzt starten, oder direkt pushen?"}}\n'
exit 0
