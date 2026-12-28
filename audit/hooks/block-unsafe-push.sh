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
# characters to this single-grep guard (it does not segment the command
# the way block-worktree-wide-git.sh does), so `$(which git) push` sat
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

# Anchor on `git` in COMMAND POSITION rather than matching it as a bare word
# anywhere: a plain \b<git>\b also fires inside quoted text and arguments
# (`grep -rn "git push" docs/`, `echo "remember to git push later"`), which
# is an over-block, not a safety margin. A command position is: start of
# string, a chain operator (&&, ;, |, &), a subshell/brace-group opener
# (`(`, `{`), a backtick (legacy command substitution, `` `git push` `` and
# `` RESULT=`git reset --hard` `` both open with a bare backtick -- no space
# and no other anchor char precedes it, so the backtick itself has to be a
# self-sufficient anchor), a control-flow keyword (then, do, else), or a
# bare `!` (negation: `if ! git push; then ...`, `while ! git push; do
# sleep 1; done` -- `!` is a self-sufficient anchor for the same reason as
# the backtick, since whatever precedes it, e.g. `if`/`while`, is not
# itself in the anchor set and does not need to be for the match to
# succeed) -- optionally followed by zero or more WRAPPER tokens (see
# below) and a path to the binary (absolute or relative). That
# reconstructs every round-1 bypass shape (`FOO=bar git push`, `(git
# push)`, `{ git push; }`, `if true; then git push; fi`, `for i in 1; do
# git push; done`, `/usr/bin/git push`, `sleep 1 & git push`, `git
# --git-dir=.git push`) plus the round-3 backtick bypass, without matching
# `git` as text.
#
# WRAPPER covers ordinary command prefixes that keep `git` in command
# position: `time`, `command`, `env`, `sudo`, `nohup`, `xargs`, and
# `NAME=value` env assignments -- each may repeat and combine in any order
# (`sudo env FOO=1 git push`, `time git push`). `xargs` belongs here even
# though `sh -c`/`bash -c`/`eval` do not: `xargs git push` hands xargs the
# literal argv words "git" "push" to execute directly, there is no
# intermediate string for a shell to interpret, so a static pattern can
# safely treat it exactly like `sudo` or `env`. This is a static regex,
# not a shell parser: it does not track quote state or parse `sh -c`/`eval`
# argument boundaries, so WRAPPER deliberately excludes that
# string-interpreting wrapper class (`sh -c`, `bash -c`, `eval`) -- the
# hook receives the whole command string, so `sh -c 'git push'` IS visible
# to this pattern as text; what a static regex cannot do is decide whether
# that text will be executed as a command or is an inert string. The
# guard's threat model is an ordinary fix agent following instructions,
# not an adversary obfuscating a command through a string-eval layer.
#
# Matching is case-insensitive (grep -i): this machine's boot volume is
# case-insensitive APFS, so the git BINARY resolves under any casing
# (`GIT`, `Git`, `git`). Git SUBCOMMANDS, by contrast, are case-sensitive --
# `GIT PUSH` fails outright ("cannot handle PUSH as a builtin") and never
# pushes -- so the only real bypass shape is an uppercase/mixed-case binary
# with a lowercase subcommand (`GIT push`, `Git push`). Case-insensitive
# matching catches the binary-casing variation regardless of subcommand
# case, which safely covers the real bypass without depending on the
# subcommand's own case.
#
# Accepted, not fixed (round 3, Finding 3): `echo "$cmd" | grep` feeds a
# multi-line command to grep line-by-line, so `^` in GIT_ANCHOR matches the
# start of EVERY physical line, not just the start of the logical command.
# A harmless multi-line commit message can in principle trip this the same
# way it can trip block-worktree-wide-git.sh, though this guard only
# hard-blocks `push`, so the practical exposure here is smaller. Squashing
# newlines before matching (the only portable, bash 3.2 / BSD-grep-safe
# alternative to -Pz) would blur real chain-operator boundaries and risks a
# NEW under-block for backslash-continued multi-line `git ... push`
# invocations. Same call as the sibling guard: stay fail-closed, accept the
# rare over-block, see block-worktree-wide-git.sh for the full reasoning.
#
# Accepted, not fixed (backtick anchor false positive): the backtick was
# added to GIT_ANCHOR so real command substitution (`` `git push` ``) gets
# caught, but a regex cannot tell an opening backtick from one that sits
# inertly inside a single-quoted argument -- a commit message like
# `git commit -m 'see `git reset --hard` in the docs for danger'` raises an
# unnecessary "ask" here even though that backtick never starts real
# substitution. Distinguishing an inert backtick from a live one needs
# quote-state tracking, which a single regex cannot do. Accepted because
# the failure direction is always an extra confirmation prompt, never a
# missed push. Workaround: rephrase the message without backticks. The
# bare-`!` anchor above is the same class of tradeoff and accepted for the
# same reason. The same quote-state limitation also applies to the
# `then`/`do`/`else` anchors themselves: `git commit -m "we do git push
# later"` raises an unnecessary "ask" because `\bdo\b` matches inside the
# quoted message. Removing those keywords from GIT_ANCHOR would reopen the
# real bypass they exist for (`for i in 1; do git push; done`), so this is
# accepted for the same reason as the backtick/`!` cases: prefer an extra
# confirmation prompt over a missed push.
#
# `-exec`/`-execdir` (find's action flags) are also a real command
# position: `find . -exec git push \;` hands the following words to
# exec(3) as a literal argv, exactly like xargs does -- there is no
# intermediate shell to interpret them. Ordinary bulk-operation shape for a
# fix agent, not adversarial obfuscation, so it belongs in the anchor set
# (shared, byte-identical with block-worktree-wide-git.sh).
#
# WRAPPER additionally tolerates flags on `xargs` itself (`xargs -n1 git
# push`): the previous grammar only matched bare `xargs` followed
# immediately by whitespace, so any flag between `xargs` and `git` fell
# through unmatched. Flags are zero or more dash-prefixed tokens directly
# after `xargs`.
#
# BIN_PATH additionally tolerates one leading backslash before `git`
# (`\git push`, a common way to skip an alias/shell function and invoke
# the binary directly -- no string-interpretation layer involved, so it is
# the same static-text-visible prefix class as `/usr/bin/git`).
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
