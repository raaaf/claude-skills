#!/usr/bin/env bash
#
# Shared library: the orchestrator prologue every skill used to paste.
# Sourced by the bash blocks in audit/, delegate/, ship/, plan-it/ and screens/ SKILL.md. Before
# 2026-09-16 each of them carried its own copy of helper resolution, cwd hashing and the
# in-progress marker, with variations; three audit runs named the drift as one condition, so it
# is one file now.
#
# EVERY BASH BLOCK IS A FRESH SHELL. The Bash tool starts a new process per block, so a
# function sourced in Phase 1 does not exist in Phase 4 (the pre-refactor SKILL.md files
# re-declared AUDIT_BIN in Phase 4 for exactly this reason, and the 2026-09-16 audit found
# seven blocks calling orch_* after that re-declaration had been refactored away). The
# rule: every block that calls an orch_ function begins with this one line, verbatim:
#
#   for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done
#
# audit/SKILL.md, which owns this bin/, lists "${CLAUDE_SKILL_DIR}/bin/lib-orchestrator.sh"
# first; every other skill uses the line above verbatim. The
# guard after the line names the first function the block needs (`type orch_run_log` in
# delegate/ship/plan-it, `type orch_resolve_audit_root` in the three audit skills); the
# difference is intentional, not drift. A block that only sets shell variables from a
# previous block's output cannot exist: re-derive or re-read, never assume.
#
# VARIABLES DO NOT CROSS BLOCKS EITHER. Runs 8, 10 and 11 of 2026-09-16 each found one
# (`TEST_COMMAND`, `AUDIT_DIMENSIONS`, `STRIPE_FILES`): set in one block, tested in a later one
# where it was empty, and the test silently took the wrong branch. The mechanism since then is
# orch_state_save / orch_state_load: a block that produces a value a later block needs ends with
# `orch_state_save NAME...`, and every block that reads a carried value calls `orch_state_load`
# right after the source line. The state dir is cleared by orch_progress_claim (a new run starts
# empty), so a value that was never saved this run reads as unset, never as last run's.
# check-fresh-shell.sh enforces both halves: a block reading a variable it did not set must load,
# and the name must be saved by some scanned SKILL.md or references block (the state dir is shared
# per cwd, same hash as the in-progress marker; see the header comment below).
#
# Functions (all bash 3.2, no arrays exported, no side effects beyond the
# variables named):
#   orch_resolve_audit_root   sets AUDIT_ROOT, AUDIT_BIN; returns 1 if none found
#   orch_helper <script.sh>   prints "$AUDIT_BIN/<script>" if it exists, else nothing (rc 1)
#   orch_hash_passed          md5 of $PWD WITHOUT newline  -> /tmp/claude-audit-passed-*
#   orch_hash_progress        md5 of pwd  WITH newline     -> /tmp/claude-audit-in-progress-*
#   orch_progress_claim | orch_progress_touch | orch_progress_release   (claim also clears the state dir; every marker access refuses a symlink or a file another user owns)
#   orch_state_save NAME...   writes each named variable's value to the run's state dir (one file per name)
#   orch_state_load           reads every saved variable back into the current shell; the answer to
#                             "a value set in an earlier block" (see the block rule below)
#   orch_state_clear          removes the state dir; called by orch_progress_claim, and by skills without a claim (ship) at their start
#   orch_tree_hash            tree object id of the working tree incl. untracked non-ignored files, built in a temp copy of the index
#   orch_marker_write         writes orch_tree_hash into /tmp/claude-audit-passed-*; the marker certifies a tree, not a moment
#   orch_marker_matches       rc 0 when the passed marker's tree equals orch_tree_hash now, rc 2 when the
#                             delta is prose-only (classify-diff.sh --paths), rc 1 otherwise
#   orch_marker_delta         prints the paths that changed since the marker's tree
#   orch_url_host <url>       prints the host of an http(s) URL (userinfo dropped, [IPv6] kept whole), else nothing
#   orch_host_public <host>   rc 0 unless loopback/private/link-local/ULA/mapped, *.local/*.internal, or a
#                             numeric host that is not a canonical dotted quad (decimal, octal, hex, short forms)
#   orch_run_log <args...>    calls run-log.sh if present; never fails the caller
#   orch_ship_value <key> [root]   prints `<key>:` from .claude/ship.md (test-command, deploy-command, health-check), else nothing (rc 1)
#   orch_ship_grant         prints `present` when this session holds a fresh ship grant (written by a UserPromptSubmit hook when the user typed /ship himself), else `absent`; rc 0
#   orch_tidy_branches [root]   prints, sorted, the local branches safe for `git branch -d`: not the default branch, not checked out in any worktree, tip an ancestor of origin/<default> as last fetched; read-only, no fetch, rc 0
#   orch_deploy_approve <command> [root]    records the sha256 of the exact deploy command for the repo root (one line per root)
#   orch_deploy_approved <command> [root]   rc 0 only when that exact command was approved for the root, rc 1 otherwise
#   orch_test_command_declared [root]   = orch_ship_value test-command
#   orch_test_command [root]  declared value, else a manifest guess (composer/npm/swift/pytest), else nothing (rc 1)
#   orch_unaudited_record   records the base a quick-fix /ship run's unpushed commits sit on (the
#                           oldest one wins: a no-op once the file exists), so several quick fixes
#                           collect into one /audit later
#   orch_unaudited_base     prints the recorded base sha, else nothing (rc 1)
#   orch_unaudited_clear    removes the recorded base (called once /audit has covered it)
#   orch_sensitive_paths <changed>   prints the non-test changed paths on an auth/payment/privacy surface (feeds the sensitive-path checklist agent of /audit Phase 2)
#   orch_usage_start         saves AUDIT_USAGE_T0 (epoch) to the state; call right after orch_progress_claim (the claim clears the state)
#   orch_usage_report        prints `AUDIT_COST_USD=<x.xx> AUDIT_COST_WEEK_PCT=<y.y> WEEK_USD=<z> WEEK_PCT_EST=<w>` (n/a per value on error, never fails; cost and week each run under their own ORCH_USAGE_TIMEOUT, concurrently; the week sum is read from ~/.local/state/claude/usage-week.cache and refreshed by a detached background job when older than ORCH_USAGE_CACHE_TTL, default 900 s, so the first report of a week prints n/a) and saves AUDIT_COST_USD to the state: this session plus *audit-review* sessions since T0, and the week since the last reset in ~/.claude/usage-limits.conf
#   orch_review_worktree_create <base_ref> [files]   temporary detached worktree at base_ref with the audit scope (base_ref..working tree, untracked files as intent-to-add) applied as UNCOMMITTED changes; prints its path (for the built-in /code-review)
#   orch_review_worktree_remove <path>   removes that worktree (also after a failed review)
#
# There are two hash conventions, deliberately two functions with two names:
# passed and progress. `orch_hash_progress` stays md5 of bare cwd because
# pre-compact.sh independently recomputes exactly that (`pwd | md5`) to find the
# in-progress marker; it is shared on purpose across every audit-family skill run
# against the same cwd, since any of them in flight should still block compaction.
# The state dir keys off the same progress hash, so two audit-family skills
# sharing a cwd share one state dir and one claim; orch_progress_claim warns
# instead of silently wiping a sibling skill's saved cross-block variables (see
# its own comment below). Reading one family with the other's convention produces
# a different hash outright, and that exact mix-up between passed and progress
# broke /ship's audit gate once (CLAUDE.md Gotchas). Callers name the family they
# mean.

orch__md5() {
  # stdin -> hex digest, macOS (md5) or coreutils (md5sum)
  if command -v md5 >/dev/null 2>&1; then md5
  else md5sum | cut -d' ' -f1
  fi
}

orch_hash_passed()   { printf '%s' "$PWD" | orch__md5; }
orch_hash_progress() { pwd | orch__md5; }

orch_resolve_audit_root() {
  AUDIT_ROOT=""
  local c
  for c in "${CLAUDE_SKILL_DIR:-}" \
           "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit" \
           "$HOME/.claude/skills/audit"; do
    [ -n "$c" ] && [ -f "$c/bin/lib-orchestrator.sh" ] && { AUDIT_ROOT="$c"; break; }
  done
  [ -n "$AUDIT_ROOT" ] || return 1
  AUDIT_BIN="$AUDIT_ROOT/bin"
  return 0
}

orch_helper() {
  [ -n "${AUDIT_BIN:-}" ] || orch_resolve_audit_root || return 1
  [ -f "$AUDIT_BIN/$1" ] || return 1
  printf '%s' "$AUDIT_BIN/$1"
}

# Claim and touch are the same touch on the same file; claim additionally starts the
# run's variable state from empty (orch_state_clear), so the two names read as
# "claim once, touch after each wave". Release removes the marker only; saved values stay
# readable until the next claim clears them.
# Both marker paths are predictable (md5 of cwd) under a shared /tmp, so every access
# refuses a symlink and a file another user owns (same guard as the state dir below);
# nine runs named the unguarded touch before this landed (2026-09-16).
orch__marker_ok() { [ ! -L "$1" ] && { [ ! -e "$1" ] || [ -O "$1" ]; }; }
orch__progress_path() { printf '/tmp/claude-audit-in-progress-%s' "$(orch_hash_progress)"; }
orch__passed_path()   { printf '/tmp/claude-audit-passed-%s' "$(orch_hash_passed)"; }
orch_progress_touch()   { local m; m=$(orch__progress_path); orch__marker_ok "$m" || { echo "orch_progress_touch: refusing $m (symlink or not owned by $USER)" >&2; return 1; }; touch "$m"; }
# Warn, never refuse: a crashed run must stay re-runnable, so a same-cwd claim from another
# audit-family skill only gets a heads-up before its cross-block state is wiped, not a block.
orch__progress_claim_warn() {
  local m mtime now age
  m=$(orch__progress_path)
  [ -f "$m" ] || return 0
  mtime=$(stat -f %m "$m" 2>/dev/null) || mtime=$(stat -c %Y "$m" 2>/dev/null) || return 0
  case "$mtime" in ''|*[!0-9]*) return 0 ;; esac
  now=$(date +%s) || return 0
  age=$((now - mtime))
  [ "$age" -ge 0 ] && [ "$age" -lt 2700 ] || return 0
  echo "orch_progress_claim: WARNING another audit-family run claimed this cwd ${age}s ago; its cross-block state is being cleared" >&2
}
orch_progress_claim()   { orch__progress_claim_warn; orch_state_clear; orch_progress_touch; }
orch_progress_release() { local m; m=$(orch__progress_path); [ -L "$m" ] && { rm -f "$m"; return 0; }; orch__marker_ok "$m" || return 1; rm -f "$m"; }

# Cross-block variable state. One file per variable, raw bytes, under a 0700 dir the
# current user owns; nothing is ever eval'd or sourced from it, values come back through
# `read -r -d ''`, so a value containing `$(...)` or quotes is inert text. Names are
# restricted to what a SKILL.md can assign (uppercase identifiers) minus the ones a
# shell or git would act on, as defence in depth behind the ownership check.
orch_state_dir() { printf '/tmp/claude-audit-state-%s' "$(orch_hash_progress)"; }

orch__state_dir_ok() {
  local d="$1"
  [ ! -L "$d" ] && [ -d "$d" ] && [ -O "$d" ]
}

orch__state_name_ok() {
  case "$1" in
    ""|*[!A-Z0-9_]*|[0-9]*) return 1 ;;
    PATH|IFS|HOME|TMPDIR|ENV|CDPATH|PS4|SHELLOPTS|BASHOPTS|PROMPT_COMMAND|EDITOR|VISUAL|PAGER) return 1 ;;
    BASH*|GIT_*|LD_*|DYLD_*|CLAUDE_*) return 1 ;;
  esac
  return 0
}

orch_state_clear() {
  local d; d="$(orch_state_dir)"
  [ -e "$d" ] || [ -L "$d" ] || return 0
  if [ -L "$d" ]; then rm -f "$d"; return 0; fi
  orch__state_dir_ok "$d" || { echo "orch_state_clear: refusing $d (not a directory owned by $USER)" >&2; return 1; }
  rm -rf "$d"
}

# orch_state_save NAME [NAME...]   an unset name is saved as empty and reported on stderr
orch_state_save() {
  # eval, not bash's ${!n} indirection: the Bash tool may run zsh, where ${!n} is a
  # "bad substitution" (retro 2026-09-23). Safe because orch__state_name_ok admits only [A-Z0-9_].
  local d n was_set val; d="$(orch_state_dir)"
  if [ ! -e "$d" ]; then (umask 077; mkdir "$d") || return 1; fi
  orch__state_dir_ok "$d" || { echo "orch_state_save: refusing $d (not a directory owned by $USER)" >&2; return 1; }
  for n in "$@"; do
    orch__state_name_ok "$n" || { echo "orch_state_save: refusing name $n" >&2; continue; }
    eval "was_set=\${$n+x} val=\${$n-}"
    [ -n "$was_set" ] || echo "orch_state_save: $n is unset in this block (saved as empty)" >&2
    printf '%s' "$val" > "$d/$n"
  done
}

orch_state_load() {
  local d f n; d="$(orch_state_dir)"
  [ -e "$d" ] || return 0
  orch__state_dir_ok "$d" || { echo "orch_state_load: refusing $d (not a directory owned by $USER)" >&2; return 1; }
  for f in "$d"/*; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    n="${f##*/}"
    orch__state_name_ok "$n" || continue
    IFS= read -r -d '' "$n" < "$f" || true
  done
}

# The passed marker used to be an empty file whose mtime was the whole claim, so an
# edit made after the audit but inside the 30-minute window shipped as "audited"
# (run 11, 2026-09-16). It now records the tree it certified: the working tree's
# content including untracked, non-ignored files. Untracked files are included
# because /audit often reviews a brand-new file, and after the user's
# `git add -A && git commit` that file is part of HEAD's tree; a tree without it
# would read as a code delta and the marker as stale (sprachverliebt, 2026-10-06).
# The logic lives in tree-hash.sh (temp copy of the real index), shared with the
# push guard so both hash the same tree. /ship compares after its own commit, when
# HEAD's tree is that same tree if nothing changed in between.
orch_tree_hash() { bash "$ORCH_LIB_DIR/tree-hash.sh"; }
# orch_marker_write <selected> <skipped> <incomplete> <degraded>
# /audit passes: selected = reviews run, skipped = 0, incomplete = failed reviews plus open Critical/Important findings, degraded = 0.
#
# The coverage arguments are mandatory, and that is the point: the gate used to live only in
# SKILL.md prose, so an orchestrator that misread its own run result could call this helper and
# get a green marker anyway. On 2026-09-17 three runs of the former pipeline passed their arguments by pointer
# instead of by value, 13 of 14 reviews came back `skipped`,
# and the marker was written over a diff nobody had examined. Refusing here makes the numbers
# impossible to skip past.
orch_marker_write() {
  local selected="${1-}" skipped="${2-}" incomplete="${3-}" degraded="${4-}"
  for n in "$selected" "$skipped" "$incomplete" "$degraded"; do
    case "$n" in
      ''|*[!0-9]*)
        echo "orch_marker_write: needs <selected> <skipped> <incomplete> <degraded> as counts" >&2
        return 1 ;;
    esac
  done
  [ "$selected" -gt 0 ] || { echo "orch_marker_write: refusing, no review was selected" >&2; return 1; }
  [ "$incomplete" -eq 0 ] || { echo "orch_marker_write: refusing, $incomplete review(s) or open finding(s) incomplete" >&2; return 1; }
  [ "$degraded" -eq 0 ] || { echo "orch_marker_write: refusing, $degraded review(s) degraded" >&2; return 1; }
  # One empty dimension is a repo without a frontend; most of them empty is a broken run.
  if [ $((skipped * 2)) -gt "$selected" ]; then
    echo "orch_marker_write: refusing, $skipped of $selected review(s) skipped (more than half)" >&2
    return 1
  fi
  local t m; t=$(orch_tree_hash) || t=""; m=$(orch__passed_path)
  orch__marker_ok "$m" || { echo "orch_marker_write: refusing $m (symlink or not owned by $USER)" >&2; return 1; }
  printf '%s\n' "$t" > "$m"
}
# rc 0: the marker certifies exactly the current tree. rc 2: the trees differ but every
# path in the delta is prose by classify-diff.sh's definition (a /ship docs-sync edit,
# a README fix), which the audit would have gated as prose anyway. rc 1: anything else.
orch_marker_matches() {
  local m rec now delta cls; m=$(orch__passed_path)
  [ -f "$m" ] && orch__marker_ok "$m" || return 1
  rec=$(head -1 "$m" 2>/dev/null); now=$(orch_tree_hash) || return 1
  [ -n "$rec" ] || return 1
  [ "$rec" = "$now" ] && return 0
  delta=$(git diff --name-only "$rec" "$now" 2>/dev/null) || return 1
  [ -n "$delta" ] || return 1
  cls=$(printf '%s\n' "$delta" | bash "$(orch_helper classify-diff.sh)" --paths 2>/dev/null | sed -n 's/^DIFF_CLASS=//p')
  [ "$cls" = "prose" ] && return 2
  return 1
}
orch_marker_delta() {   # the paths that changed since the marker's tree, for the gate's message
  local m rec now; m=$(orch__passed_path)
  rec=$(head -1 "$m" 2>/dev/null) || return 1; now=$(orch_tree_hash) || return 1
  git diff --name-only "$rec" "$now" 2>/dev/null
}

orch_run_log() {
  local rl
  rl=$(orch_helper run-log.sh) || return 0
  bash "$rl" "$@" || true
}

# One parser for `.claude/ship.md` `test-command:`. Before 2026-09-16 /ship used
# `grep | cut -d' ' -f2-` (breaks on a tab, keeps trailing spaces) and /audit used
# `sed -n 's/^test-command:[[:space:]]*//p'`; two readers of one line disagreed.
# One parser for every `key: value` line in .claude/ship.md (test-command,
# deploy-command, health-check). /ship parsed deploy-command and health-check
# with `grep | cut -d' ' -f2-` until 2026-09-16, the pattern already replaced for
# test-command one commit earlier: a tab after the colon broke it and trailing
# spaces survived into the command. Prints the value, rc 1 when absent/empty.
orch_ship_value() {
  local key="$1" root="${2:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}" v
  v=$(sed -n "s/^${key}:[[:space:]]*//p" "$root/.claude/ship.md" 2>/dev/null | head -1 | sed 's/[[:space:]]*$//')
  [ -n "$v" ] || return 1
  printf '%s' "$v"
}

# Where the collected-quick-fix base lives: under the git common dir (shared by
# every worktree, same reasoning as audit_store_root in lib-git-base.sh), never
# under /tmp (that's the marker/state family, keyed to cwd, cleared per run).
orch__unaudited_path() {
  local common
  common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  printf '%s/claude-unaudited-base' "$common"
}

# Records the base a quick-fix /ship run's unpushed commits sit on: @{u} when
# the branch has an upstream, else the merge-base with the default branch
# (same derivation lib-git-base.sh's resolve_base_ref uses). Only writes when
# the file does not exist yet, so the OLDEST base wins and several quick fixes
# in a row collect into one /audit later instead of each overwriting the last.
orch_unaudited_record() {
  local f base db
  f=$(orch__unaudited_path) || return 1
  [ -f "$f" ] && return 0
  base=$(git rev-parse --verify '@{u}' 2>/dev/null) || {
    # shellcheck disable=SC1090
    [ -f "$ORCH_LIB_DIR/lib-git-base.sh" ] && . "$ORCH_LIB_DIR/lib-git-base.sh"
    command -v resolve_default_branch >/dev/null 2>&1 || return 1
    db=$(resolve_default_branch)
    base=$(resolve_base_ref "$db")
  }
  [ -n "$base" ] || return 1
  printf '%s\n' "$base" > "$f"
}

orch_unaudited_base() {
  local f; f=$(orch__unaudited_path) || return 1
  [ -f "$f" ] || return 1
  head -1 "$f"
}

orch_unaudited_clear() {
  local f; f=$(orch__unaudited_path) || return 0
  rm -f "$f"
}

orch_test_command_declared() { orch_ship_value test-command "${1:-}"; }

# Ship grant: a hook writes the epoch of the user's own /ship (or authorizing phrase) to
# $SHIP_GRANT_DIR/<session id>; a grant counts for one hour, with 60 s of clock skew into the future.
# Without CLAUDE_CODE_SESSION_ID or without a valid file the answer is `absent`.
orch_ship_grant() {
  local dir="${SHIP_GRANT_DIR:-$HOME/.local/state/claude/ship-grant}" sid="${CLAUDE_CODE_SESSION_ID:-}" g now age
  printf '%s' "$sid" | grep -Eq '^[A-Za-z0-9_-]+$' || { echo absent; return 0; }
  g=$(head -1 "$dir/$sid" 2>/dev/null)
  case "$g" in '' | *[!0-9]*) echo absent; return 0 ;; esac
  now=$(date +%s)
  age=$((now - g))
  if [ "$age" -le 3600 ] && [ "$age" -ge -60 ]; then echo present; else echo absent; fi
}

# Read-only: prints the local branches of the repo at [root] that /ship's tidy phase may delete with `git branch -d`:
# not the default branch (from refs/remotes/origin/HEAD, else main), not checked out in any worktree, and
# the tip is an ancestor of origin/<default> as last fetched (no fetch here). Sorted; nothing on any failure.
orch_tidy_branches() {
  local root="${1:-.}" def ref b
  def=$(git -C "$root" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null) || def=""
  def="${def#origin/}"
  [ -n "$def" ] || def=main
  git -C "$root" rev-parse --verify -q "refs/remotes/origin/$def" >/dev/null 2>&1 || return 0
  {
    git -C "$root" for-each-ref --format='%(refname)' refs/heads 2>/dev/null | while IFS= read -r ref; do
      b="${ref#refs/heads/}"
      [ "$b" = "$def" ] && continue
      git -C "$root" worktree list --porcelain 2>/dev/null | grep -qxF "branch $ref" && continue
      git -C "$root" merge-base --is-ancestor "$ref" "refs/remotes/origin/$def" 2>/dev/null || continue
      printf '%s\n' "$b"
    done
  } | sort
  return 0
}

orch__sha256() { # stdin -> hex digest
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 | cut -d' ' -f1
  else sha256sum | cut -d' ' -f1
  fi
}

# Deploy approval store: one `<root><TAB><sha256 of the command>` line per repo root. The command
# is only hashed, never executed or printed; a changed command text is a different hash.
orch__deploy_store() { printf '%s' "${SHIP_DEPLOY_APPROVED_FILE:-$HOME/.local/state/claude/ship-deploy-approved}"; }
orch__deploy_root() { printf '%s' "${1:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"; }

orch_deploy_approve() {
  local store root hash tmp
  store=$(orch__deploy_store)
  root=$(orch__deploy_root "${2:-}")
  hash=$(printf '%s' "$1" | orch__sha256)
  mkdir -p "$(dirname "$store")" || return 1
  tmp="$store.tmp.$$"
  { [ -f "$store" ] && ORCH_ROOT="$root" awk -F'\t' '$1 != ENVIRON["ORCH_ROOT"]' "$store"; printf '%s\t%s\n' "$root" "$hash"; } > "$tmp" || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$store"
}

orch_deploy_approved() {
  local store root hash
  store=$(orch__deploy_store)
  [ -f "$store" ] || return 1
  root=$(orch__deploy_root "${2:-}")
  hash=$(printf '%s' "$1" | orch__sha256)
  ORCH_ROOT="$root" ORCH_HASH="$hash" awk -F'\t' 'BEGIN { rc = 1 } $1 == ENVIRON["ORCH_ROOT"] && $2 == ENVIRON["ORCH_HASH"] { rc = 0 } END { exit rc }' "$store"
}

# /audit's variant: the declared command, else the manifest's own. /ship deliberately
# uses only the declared one, so a repo that never configured a test gate does not
# start running `composer test` on ship day because of this fallback.
orch_test_command() {
  local root="${1:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}" v
  v=$(orch_test_command_declared "$root") && { printf '%s' "$v"; return 0; }
  if   jq -e '.scripts.test' "$root/composer.json" >/dev/null 2>&1; then printf 'composer test'
  elif jq -e '.scripts.test' "$root/package.json"  >/dev/null 2>&1; then printf 'npm test'
  elif [ -f "$root/Package.swift" ];                                 then printf 'swift test'
  elif [ -f "$root/pytest.ini" ] || [ -f "$root/pyproject.toml" ];   then printf 'pytest'
  else return 1
  fi
}

# Sensitive surface (decided 2026-10-02): changed non-test paths on an auth, payment or privacy surface get an
# extra checklist review (references/sensitive-checklist.md) next to the built-in /code-review. Path-based and
# deliberately broad: a miss costs a security finding, a false hit costs one review. Style/asset/prose files never count (tokens.css is a design
# token file, a privacy.md is prose). `auth` must not match author(s); CamelCase Auth* names are caught separately.
ORCH_SENSITIVE_RE='authent|authoriz|auth([^a-z]|$)|login|logout|passw(or)?d|token|session|middleware|polic(y|ies)|permission|payment|stripe|checkout|invoice|billing|webhook|gdpr|privacy|consent|personal[-_ ]?data'
orch_sensitive_paths() {
  local nontest
  nontest=$(printf '%s\n' "$1" | sed '/^$/d' |
    grep -Ev '(^|/)(tests?|spec|__tests__)/|Test\.php$|\.(test|spec)\.' |
    grep -Eiv '\.(css|scss|sass|less|styl|svg|png|jpe?g|webp|gif|ico|woff2?|md|mdx|txt)$' || true)
  { printf '%s\n' "$nontest" | grep -Ei "$ORCH_SENSITIVE_RE" || true
    printf '%s\n' "$nontest" | grep -E 'Auth[A-Z]' || true; } | sed '/^$/d' | sort -u
  return 0
}

# Review worktree (decided 2026-10-02): the built-in /code-review reviews "the current diff", so the audit
# scope is materialized as one. A detached worktree at BASE_REF gets `git diff --binary BASE_REF` of the main
# tree (commits plus uncommitted tracked changes) applied, and the untracked non-ignored files copied over
# and marked intent-to-add so `git diff` shows them. The user's tree is never touched. $2 (newline list,
# repo-root-relative) limits both parts to the audit scope; empty means the whole tree.
# The removal uses the worktree-remove form that audit/hooks/block-worktree-wide-git.sh denies when it is
# typed into a Bash call; the hook only sees the call text, so callers use these two helpers by name.
orch_review_worktree_create() {
  local base="$1" files="${2-}" root tmp wt patch p
  root=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  tmp="${TMPDIR:-/tmp}"; tmp="${tmp%/}"
  wt=$(mktemp -d "$tmp/audit-review.XXXXXX") || return 1
  patch=$(mktemp "$tmp/audit-review-patch.XXXXXX") || return 1
  if ! git -C "$root" worktree add -q --detach "$wt" "$base" >/dev/null 2>&1; then rm -rf "$wt" "$patch"; return 1; fi
  if [ -n "$files" ]; then
    printf '%s\n' "$files" | sed '/^$/d' | tr '\n' '\0' | xargs -0 git -C "$root" diff --binary "$base" -- > "$patch" 2>/dev/null
  else
    git -C "$root" diff --binary "$base" -- > "$patch" 2>/dev/null
  fi
  if [ -s "$patch" ] && ! git -C "$wt" apply --binary "$patch" >/dev/null 2>&1; then
    rm -f "$patch"; orch_review_worktree_remove "$wt"; return 1
  fi
  rm -f "$patch"
  git -C "$root" -c core.quotePath=false ls-files --others --exclude-standard | while IFS= read -r p; do
    [ -n "$p" ] || continue
    if [ -n "$files" ] && ! printf '%s\n' "$files" | grep -qxF -- "$p"; then continue; fi
    mkdir -p "$wt/$(dirname "$p")" && cp -p "$root/$p" "$wt/$p" && git -C "$wt" add -N -- "$p" >/dev/null 2>&1
  done
  printf '%s\n' "$wt"
}

orch_review_worktree_remove() {
  case "${1-}" in */audit-review.*) ;; *) return 0 ;; esac
  git worktree remove --force "$1" >/dev/null 2>&1 || rm -rf "$1"
  git worktree prune >/dev/null 2>&1 || true
  return 0
}

# zsh (the Bash tool's shell) has no BASH_SOURCE; ${(%):-%x} is its sourced-file path. Without this the
# dir resolved to the cwd and the lib-git-base.sh source in orch_unaudited_record failed (orch-zsh-source.test.sh).
if [ -n "${BASH_SOURCE[0]:-}" ]; then ORCH__SRC="${BASH_SOURCE[0]}"
elif [ -n "${ZSH_VERSION:-}" ]; then eval 'ORCH__SRC=${(%):-%x}'
else ORCH__SRC="$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; fi
ORCH_LIB_DIR=$(cd "$(dirname "$ORCH__SRC")" && pwd)

# /ship's health check curls a URL the audited repo wrote into .claude/ship.md. Six audit
# runs named the unfiltered curl; run 10 filtered by host, run 11 found the numeric
# bypasses (2130706433, 0177.0.0.1, 0x7f000001, 127.1 all reach loopback). A host that is
# only digits and dots must be a canonical dotted quad with every octet in range, and
# only then is it matched against the private ranges; hex and short forms are refused
# outright. IPv6 stays bracketed so the ranges match on the bracket form.
orch_url_host() {
  printf '%s' "$1" | sed -nE 's#^https?://([^/@]*@)?(\[[^]]+\]|[^/:?@]+).*#\2#p'
}
orch_host_public() {
  local h o
  h=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')   # DNS and the literals below are case-insensitive; LOCALHOST and [FC00::1] slipped past (run 12)
  case "$h" in
    ""|localhost|*.local|*.internal) return 1 ;;
    "[::1]"|"[::]"|"[fc"*|"[fd"*|"[fe80"*|"[::ffff:"*) return 1 ;;
    0[xX]*) return 1 ;;
    *[!0-9.]*) return 0 ;;
  esac
  # numeric host: canonical dotted quad only
  printf '%s' "$h" | grep -Eq '^(0|[1-9][0-9]{0,2})(\.(0|[1-9][0-9]{0,2})){3}$' || return 1
  for o in $(printf '%s' "$h" | tr '.' ' '); do [ "$o" -le 255 ] || return 1; done
  case "$h" in
    127.*|0.*|10.*|192.168.*|169.254.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*|100.6[4-9].*|100.[7-9][0-9].*|100.1[01][0-9].*|100.12[0-7].*) return 1 ;;
  esac
  return 0
}

# Usage report (2026-10-03). Prices and the 1% = 26 USD calibration: run-cost.sh and audit/CLAUDE.md.
orch_usage_start() {
  # The printed mark lands in this session's transcript (Bash tool output), so orch_usage_report can find
  # the session file even when the audited repo is not the directory the session was started in.
  AUDIT_USAGE_T0=$(date +%s)
  AUDIT_USAGE_MARK="audit-usage-${AUDIT_USAGE_T0}-$$-${RANDOM}"
  orch_state_save AUDIT_USAGE_T0 AUDIT_USAGE_MARK
  echo "AUDIT_USAGE_MARK=$AUDIT_USAGE_MARK"
}

# epoch -> formatted: BSD `date -r <epoch>` first, GNU `date -d @<epoch>` as fallback
orch__date_at() { date -r "$1" "$2" 2>/dev/null || date -d "@$1" "$2"; }

# prints the epoch of the last weekly reset (WEEK_RESET_DOW 1=Mon..7=Sun at WEEK_RESET_HOUR in WEEK_RESET_TZ)
orch__week_reset_epoch() {
  local now="$1" dow="$2" hour="$3" tz="$4" cur_dow hms secs back r
  cur_dow=$(TZ="$tz" orch__date_at "$now" +%u) || return 1
  hms=$(TZ="$tz" orch__date_at "$now" +%H:%M:%S) || return 1
  secs=$(( 10#${hms%%:*} * 3600 + 10#$(printf '%s' "$hms" | cut -d: -f2) * 60 + 10#${hms##*:} ))
  back=$(( (cur_dow - dow + 7) % 7 ))
  r=$(( now - secs - back * 86400 + hour * 3600 ))
  [ "$r" -gt "$now" ] && r=$(( r - 604800 ))
  printf '%s' "$r"
}

# Loads the weekly-reset and budget settings (defaults, then ~/.claude/usage-limits.conf). Sets plain
# variables: call it only inside a subshell function.
orch__usage_conf() {
  local conf="$HOME/.claude/usage-limits.conf"
  WEEK_RESET_DOW=4 WEEK_RESET_HOUR=12 WEEK_RESET_TZ=Europe/Berlin WEEK_BUDGET_USD=2600
  [ -f "$conf" ] && . "$conf"
  case "$WEEK_RESET_DOW$WEEK_RESET_HOUR" in ''|*[!0-9]*) WEEK_RESET_DOW=4; WEEK_RESET_HOUR=12 ;; esac
  case "$WEEK_BUDGET_USD" in ''|*[!0-9.]*) WEEK_BUDGET_USD=2600 ;; esac
}

# Path of run-cost.sh (ORCH_USAGE_RC overrides, for tests)
orch__usage_rc() {
  [ -n "${AUDIT_BIN:-}" ] || orch_resolve_audit_root >/dev/null 2>&1 || true
  printf '%s' "${ORCH_USAGE_RC:-${AUDIT_BIN:-}/run-cost.sh}"
}

# orch__bounded <secs> <cmd...>: runs the command under gtimeout/timeout, else a perl alarm
orch__bounded() {
  local secs="$1"
  shift
  if command -v gtimeout >/dev/null 2>&1; then gtimeout "$secs" "$@"
  elif command -v timeout >/dev/null 2>&1; then timeout "$secs" "$@"
  else perl -e 'alarm shift; exec @ARGV' "$secs" "$@"
  fi
}

# Week-sum cache file: one line `<reset_epoch> <computed_epoch> <usd>`
orch__usage_cache_file() { printf '%s' "${ORCH_USAGE_CACHE:-$HOME/.local/state/claude/usage-week.cache}"; }

# orch__usage_week_cache: prints `<usd|n/a> <fresh|stale>`. usd is only set when the cache belongs to the
# current week; fresh means it is also younger than ORCH_USAGE_CACHE_TTL seconds (default 900).
orch__usage_week_cache() (
  local WEEK_RESET_DOW WEEK_RESET_HOUR WEEK_RESET_TZ WEEK_BUDGET_USD now f r c u
  local ttl="${ORCH_USAGE_CACHE_TTL:-900}"
  case "$ttl" in ''|*[!0-9]*) ttl=900 ;; esac
  orch__usage_conf
  now=$(date +%s)
  f=$(orch__week_reset_epoch "$now" "$WEEK_RESET_DOW" "$WEEK_RESET_HOUR" "$WEEK_RESET_TZ") || { echo "n/a stale"; return 0; }
  r="" c="" u=""
  [ -r "$(orch__usage_cache_file)" ] && { read -r r c u < "$(orch__usage_cache_file)" || true; }
  case "$c" in ''|*[!0-9]*) c=0 ;; esac
  case "$u" in ''|*[!0-9.]*|.|*.*.*) echo "n/a stale"; return 0 ;; esac
  [ "$r" = "$f" ] || { echo "n/a stale"; return 0; }
  if [ $(( now - c )) -le "$ttl" ]; then echo "$u fresh"; else echo "$u stale"; fi
)

# Runs the window sum without the short timeout (bounded by 300 s) and writes the cache atomically.
# One refresh at a time: the lock directory next to the cache, a lock older than 10 minutes is stale.
orch__usage_week_refresh() (
  local WEEK_RESET_DOW WEEK_RESET_HOUR WEEK_RESET_TZ WEEK_BUDGET_USD f usd rc tmpf
  local cache lock
  cache=$(orch__usage_cache_file)
  lock="$cache.lock"
  mkdir -p "$(dirname "$cache")" 2>/dev/null || return 0
  if ! mkdir "$lock" 2>/dev/null; then
    [ -n "$(find "$lock" -maxdepth 0 -mmin +10 2>/dev/null)" ] || return 0
    rmdir "$lock" 2>/dev/null
    mkdir "$lock" 2>/dev/null || return 0
  fi
  trap 'rmdir "$lock" 2>/dev/null' EXIT
  export LC_NUMERIC=C
  orch__usage_conf
  rc=$(orch__usage_rc)
  [ -f "$rc" ] || return 0
  f=$(orch__week_reset_epoch "$(date +%s)" "$WEEK_RESET_DOW" "$WEEK_RESET_HOUR" "$WEEK_RESET_TZ") || return 0
  usd=$(orch__bounded 300 bash "$rc" --window "$HOME/.claude/projects" "$f" 2>/dev/null | sed -n 's/^WINDOW .* usd=\([0-9.]*\).*/\1/p')
  case "$usd" in ''|*[!0-9.]*|.|*.*.*) return 0 ;; esac
  tmpf=$(mktemp "$cache.XXXXXX") || return 0
  printf '%s %s %s\n' "$f" "$(date +%s)" "$usd" > "$tmpf" && mv "$tmpf" "$cache" || rm -f "$tmpf"
  return 0
)

# orch__usage_compute cost|week: prints one value (USD, or n/a). Cost and week run as separate calls so
# each gets its own timeout. The week part only reads the cache: the window sum (run-cost.sh --window,
# 28 to 45 s over 17 GB) is refreshed in the background by orch_usage_report, never under the timeout.
orch__usage_compute() (
  local mode="$1" root="$HOME/.claude/projects" now t0 rc cost="n/a" d f usd n wk
  export LC_NUMERIC=C
  if [ "$mode" = week ]; then
    wk=$(orch__usage_week_cache)
    printf '%s\n' "${wk%% *}"
    return 0
  fi
  rc=$(orch__usage_rc)
  now=$(date +%s)
  orch_state_load
  t0="${AUDIT_USAGE_T0:-}"
  if [ -f "$rc" ] && [ -n "$t0" ]; then
    f=""
    # The mark was printed after t0, so the session file was modified since t0: prefilter by mtime. An
    # unfiltered grep over every transcript of every project (17 GB, 2026-11-12) took over 100 s.
    [ -n "${AUDIT_USAGE_MARK:-}" ] && f=$(find "$root" -mindepth 2 -maxdepth 2 -type f -name '*.jsonl' -mmin "-$(( (now - t0) / 60 + 2 ))" -exec grep -lF "$AUDIT_USAGE_MARK" {} + 2>/dev/null | head -1)
    if [ -n "$f" ]; then
      usd=$(bash "$rc" "$(dirname "$f")" "$(basename "$f" .jsonl)" --since "$t0" 2>/dev/null | sed -n 's/.* usd=\([0-9.]*\) .*/\1/p')
    else
      usd=$(bash "$rc" --latest "$root/$(pwd | sed 's#/#-#g')" --since "$t0" 2>/dev/null | sed -n 's/.* usd=\([0-9.]*\) .*/\1/p')
    fi
    if [ -n "$usd" ]; then
      cost="$usd"
      n=$(( (now - t0) / 60 + 2 ))
      for d in "$root"/*audit-review*; do
        [ -d "$d" ] || continue
        while IFS= read -r f; do
          usd=$(bash "$rc" "$d" "$(basename "$f" .jsonl)" --since "$t0" 2>/dev/null | sed -n 's/.* usd=\([0-9.]*\) .*/\1/p')
          [ -n "$usd" ] && cost=$(awk -v a="$cost" -v b="$usd" 'BEGIN{printf "%.2f", a+b}')
        done < <(find "$d" -maxdepth 1 -type f -name '*.jsonl' -mmin "-$n" 2>/dev/null)
      done
    fi
  fi
  printf '%s\n' "$cost"
)

# orch__usage_format <cost> <week>: prints the one report line (percentages from the budget in the conf)
orch__usage_format() (
  local WEEK_RESET_DOW WEEK_RESET_HOUR WEEK_RESET_TZ WEEK_BUDGET_USD
  export LC_NUMERIC=C
  orch__usage_conf
  pct() { case "$1" in n/a) printf 'n/a' ;; *) awk -v u="$1" -v b="$WEEK_BUDGET_USD" 'BEGIN{printf "%.1f", u/b*100}' ;; esac; }
  printf 'AUDIT_COST_USD=%s AUDIT_COST_WEEK_PCT=%s WEEK_USD=%s WEEK_PCT_EST=%s\n' "$1" "$(pct "$1")" "$2" "$(pct "$2")"
)

orch_usage_report() {
  # Always computed in bash: the Bash tool runs zsh, where an unmatched glob ("$root"/*audit-review*) aborts.
  local lib="${AUDIT_BIN:-}/lib-orchestrator.sh" tmp cost="n/a" week="n/a" v val pids="" wk
  [ -f "$lib" ] || { orch_resolve_audit_root >/dev/null 2>&1 || true; lib="${AUDIT_BIN:-}/lib-orchestrator.sh"; }
  # Bounded (ORCH_USAGE_TIMEOUT, default 20 s) per part, both parts concurrently: a slow transcript scan
  # must print n/a for that value only, never block Phase 5 and never take the other value down with it.
  local tmo="${ORCH_USAGE_TIMEOUT:-20}"
  if [ -f "$lib" ] && tmp=$(mktemp -d 2>/dev/null); then
    for v in cost week; do
      ORCH_USAGE_LIB="$lib" orch__bounded "$tmo" bash -c '. "$ORCH_USAGE_LIB"; orch__usage_compute "$1"' _ "$v" >"$tmp/$v" 2>/dev/null &
      pids="$pids $!"
    done
    for v in $(printf '%s' "$pids"); do wait "$v" 2>/dev/null || true; done   # only these two jobs, never the caller's own
    for v in cost week; do
      read -r val < "$tmp/$v" 2>/dev/null || val=""
      case "$val" in ''|*[!0-9.]*) val="n/a" ;; esac
      [ "$v" = cost ] && cost="$val" || week="$val"
    done
    rm -rf "$tmp"
    # Week cache missing, from an older week or older than the TTL: one detached refresh, not waited for.
    # Its stdio is /dev/null so a $(orch_usage_report) capture returns at once.
    wk=$(ORCH_USAGE_LIB="$lib" bash -c '. "$ORCH_USAGE_LIB"; orch__usage_week_cache' 2>/dev/null) || wk=""
    if [ "${wk##* }" != fresh ]; then
      ORCH_USAGE_LIB="$lib" nohup bash -c '. "$ORCH_USAGE_LIB"; orch__usage_week_refresh' >/dev/null 2>&1 </dev/null &
    fi
  fi
  AUDIT_COST_USD="$cost"
  orch_state_save AUDIT_COST_USD
  bash -c '. "$1"; orch__usage_format "$2" "$3"' _ "$lib" "$cost" "$week" 2>/dev/null ||
    echo "AUDIT_COST_USD=$cost AUDIT_COST_WEEK_PCT=n/a WEEK_USD=$week WEEK_PCT_EST=n/a"
  return 0
}
