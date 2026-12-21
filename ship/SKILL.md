---
name: ship
description: |
  Full docs-commit-audit-test-push-deploy pipeline in one command. Brings README, CLAUDE.md,
  CHANGELOG and help pages back in sync with the change before committing, stages tracked changes,
  generates a conventional commit message (or uses the provided one), enforces audit and (where the
  project configures one) the full test suite before push, deploys via project-specific method, and
  verifies the deploy. Use when ready to ship completed work. Push requires a fresh audit marker
  and a green suite; the audit is skipped only by the explicit `--quick` token, never silently.
when_to_use: "/ship, committe das und pushe, fertig zum deployen, jetzt live stellen, push und deploy machen, ab damit, ready to ship, commit and deploy, commit push deploy, ship this, release this"
argument-hint: "[--quick] [optional: commit message]"
model: sonnet
effort: medium
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - AskUserQuestion
  - Agent
---

# Ship

Docs -> Commit -> Audit -> Tests -> Push -> Deploy -> Verify. In that order. No skipping.
(The test phase runs only when the project sets `test-command:` in `.claude/ship.md`. The audit
phase is skipped only in quick-fix mode, selected by the `--quick` token, see Phase 0.5.)

## Phase 0: Pre-flight

```bash
# Must be in a git repo
git rev-parse --show-toplevel 2>/dev/null || { echo "Not a git repo."; exit 1; }

# Check for changes to ship
git status --short
git diff --stat HEAD 2>/dev/null
```

If no tracked changes and no staged files: report and stop. Nothing to ship.

Detect deploy method and health check URL. The project config wins; among the known files the last match wins:

```bash
# 1. Project config wins — read the values if present, all three through the one parser in the lib
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
orch_state_clear   # /ship has no in-progress claim; start this run's cross-block state empty
DEPLOY_COMMAND=$(orch_ship_value deploy-command) || DEPLOY_COMMAND=""
HEALTH_URL=$(orch_ship_value health-check) || HEALTH_URL=""
SHIP_GRANT=$(orch_ship_grant)   # read once: a long audit must not expire it mid-run (Phase 4)

# 2. Detect deploy method from known files (every match overwrites the previous one: last match wins)
if [ -z "$DEPLOY_COMMAND" ]; then
  [ -f fly.toml ]               && DEPLOY_COMMAND="fly deploy"
  [ -f vapor.yml ]              && DEPLOY_COMMAND="vapor deploy production"
  [ -f vapor.yaml ]             && DEPLOY_COMMAND="vapor deploy production"
  [ -f deploy.sh ]              && DEPLOY_COMMAND="bash deploy.sh"
  [ -f .vercel/project.json ]   && DEPLOY_COMMAND="vercel --prod"
  [ -f netlify.toml ]           && DEPLOY_COMMAND="netlify deploy --prod"
  [ -f railway.toml ]           && DEPLOY_COMMAND="railway up"
  ls .github/workflows/deploy*.yml 2>/dev/null | head -1 | grep -q . && DEPLOY_COMMAND="ci"
  # iOS / BaaS
  [ -f fastlane/Fastfile ]        && DEPLOY_COMMAND="fastlane"       # lane asked below
  [ -f firebase.json ]            && DEPLOY_COMMAND="firebase deploy"
  [ -f .firebaserc ]              && DEPLOY_COMMAND="firebase deploy"
  [ -f supabase/config.toml ]     && DEPLOY_COMMAND="supabase db push && supabase functions deploy"
  [ -f amplify.yml ]              && DEPLOY_COMMAND="amplify push --yes"
  [ -d .xcode/cloud ]             && DEPLOY_COMMAND="ci"             # Xcode Cloud triggers on push
fi

# Fastlane: ask which lane (beta / release / custom)
if [ "$DEPLOY_COMMAND" = "fastlane" ]; then
  LANES=$(grep -E '^\s*lane\s+:' fastlane/Fastfile 2>/dev/null \
    | sed 's/.*lane\s*:\([a-z_]*\).*/\1/' | tr '\n' ' ')
  # DEPLOY_COMMAND resolved by AskUserQuestion below (see "no method found" block)
  # Pass LANES as context to the question
fi

# 3. Auto-detect health check URL from codebase (only if not in .claude/ship.md)
if [ -z "$HEALTH_URL" ]; then

  # fly.toml: app name + health_checks path
  if [ -f fly.toml ]; then
    FLY_APP=$(grep '^app\s*=' fly.toml | head -1 | sed 's/.*=\s*["\x27]\(.*\)["\x27]/\1/')
    FLY_HEALTH=$(grep -A2 'health_checks' fly.toml | grep 'path' | head -1 \
      | sed 's/.*path\s*=\s*["\x27]\(.*\)["\x27]/\1/')
    FLY_HEALTH="${FLY_HEALTH:-/health}"
    [ -n "$FLY_APP" ] && HEALTH_URL="https://${FLY_APP}.fly.dev${FLY_HEALTH}"
  fi

  # vapor.yml: production domain -> Laravel /up route
  if [ -z "$HEALTH_URL" ] && [ -f vapor.yml ]; then
    VAPOR_DOMAIN=$(awk '/^production:/,/^[a-z]/' vapor.yml | grep 'domain:' | head -1 \
      | awk '{print $2}' | tr -d '"')
    [ -n "$VAPOR_DOMAIN" ] && HEALTH_URL="https://${VAPOR_DOMAIN}/up"
  fi

  # netlify.toml: production URL
  if [ -z "$HEALTH_URL" ] && [ -f netlify.toml ]; then
    NETLIFY_URL=$(grep -A5 '\[context\.production\]' netlify.toml | grep 'url' | head -1 \
      | cut -d'"' -f2)
    [ -n "$NETLIFY_URL" ] && HEALTH_URL="${NETLIFY_URL}/health"
  fi

  # .env.example: APP_URL (readable, unlike .env)
  if [ -z "$HEALTH_URL" ] && [ -f .env.example ]; then
    APP_URL=$(grep '^APP_URL=' .env.example | cut -d= -f2- | tr -d '"' | tr -d "'" | tr -d ' ')
    if [ -n "$APP_URL" ] && [ "$APP_URL" != "http://localhost" ] \
        && [ "$APP_URL" != "http://127.0.0.1" ]; then
      # Laravel has /up built-in (11+); else try /health
      [ -f artisan ] && HEALTH_URL="${APP_URL}/up" || HEALTH_URL="${APP_URL}/health"
    fi
  fi

  # Firebase Hosting: site name from firebase.json -> https://{site}.web.app/
  if [ -z "$HEALTH_URL" ] && [ -f firebase.json ]; then
    FB_SITE=$(python3 -c "import json,sys; d=json.load(open('firebase.json')); \
      h=d.get('hosting',{}); print((h[0] if isinstance(h,list) else h).get('site',''))" \
      2>/dev/null)
    # Fall back to project ID from .firebaserc
    [ -z "$FB_SITE" ] && FB_SITE=$(python3 -c "import json; \
      print(json.load(open('.firebaserc'))['projects']['default'])" 2>/dev/null)
    [ -n "$FB_SITE" ] && HEALTH_URL="https://${FB_SITE}.web.app/"
  fi

  # Supabase: project_id from supabase/config.toml -> https://{id}.supabase.co/health
  if [ -z "$HEALTH_URL" ] && [ -f supabase/config.toml ]; then
    SB_ID=$(grep '^project_id' supabase/config.toml | cut -d'"' -f2)
    [ -n "$SB_ID" ] && HEALTH_URL="https://${SB_ID}.supabase.co/health"
  fi

  # Fastlane / iOS: no HTTP health check applicable
  # Xcode Cloud / TestFlight: no HTTP health check applicable
fi
orch_state_save DEPLOY_COMMAND HEALTH_URL SHIP_GRANT
printf 'DEPLOY_COMMAND=%s\nHEALTH_URL=%s\nSHIP_GRANT=%s\nLANES=%s\n' "$DEPLOY_COMMAND" "$HEALTH_URL" "$SHIP_GRANT" "${LANES:-}"
```

`SHIP_GRANT` (`present`/`absent`) decides the Phase 4 ask: `references/rationale.md`.

Log what was detected:
```
Deploy: {DEPLOY_COMMAND}
Health: {HEALTH_URL or "not detected"}
```

If `DEPLOY_COMMAND = "fastlane"`: AskUserQuestion — which lane?
- Each detected lane name as an option (from `$LANES`)
- "Custom lane..." (user types it)
→ Set `DEPLOY_COMMAND="fastlane {lane}"`

If no deploy method found: AskUserQuestion with options:
- "CI/CD deploys on push (no extra command)"
- "fly deploy"
- "firebase deploy"
- "fastlane beta"
- "Custom..." (user types the command)

Save to `.claude/ship.md` if not already present (never overwrite existing config):
```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
orch_state_load
DEPLOY_COMMAND="{the resolved command: the fastlane lane or the chosen option when a question above was asked, else the detected value}"
if [ ! -f .claude/ship.md ]; then
  mkdir -p .claude
  {
    echo "deploy-command: ${DEPLOY_COMMAND}"
    [ -n "$HEALTH_URL" ] && echo "health-check: ${HEALTH_URL}"
  } > .claude/ship.md
  echo "Created .claude/ship.md"
fi
orch_state_save DEPLOY_COMMAND
```

**Run log setup (resolve once, used by every phase below — fail open, never blocks ship):**

```bash
# Shared prologue (audit/bin/lib-orchestrator.sh); finding it is the one loop that stays inline.
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" \
         "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do
  [ -f "$c" ] && { . "$c"; break; }
done
type orch_run_log >/dev/null 2>&1 || echo "lib-orchestrator.sh not found; run log and helpers unavailable (skill continues)"
# Run-ledger start marker — this is the true beginning of the run, before commit/audit/test/push/deploy.
orch_run_log --start --skill ship
UB=$(orch_unaudited_base) && echo "UNAUDITED_COUNT=$(git rev-list --count "$UB"..HEAD 2>/dev/null)"   # collected quick-fix commits (references/audit-collection.md)
```

A non-zero `UNAUDITED_COUNT` is reported in the Summary's `Audit:` line as pending collected commits.

Every later "run the log call" below means, in a block that starts with the lib source line and `orch_state_load`: `orch_run_log --skill ship --outcome {outcome} --gate "${SHIP_GATE:-n/a}" --counts "tests=${SHIP_TESTS:-n/a},deploy=${SHIP_DEPLOY:-n/a},docs=${SHIP_DOCS:-n/a},grant=${SHIP_GRANT:-n/a},deployapproval=${SHIP_DEPLOY_APPROVAL:-n/a}"`, substituting that step's outcome. Never in the same Bash call as `git push`. Every `SHIP_*=` assignment this file names happens inside a sourced block that ends with `orch_state_save <that name>`; without that, every block read `n/a` (fresh shell per block) and the ledger recorded a gate that never fired.

## Phase 0.5: Audit Mode

No question. The default is the run with audit: Phase 2 runs as written (a fresh marker from an
earlier `/audit` is still accepted there). Quick-fix mode is selected only by `--quick` as the first
token of `$ARGUMENTS`; when it is, run this block (otherwise do not):

```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
SHIP_GATE=skipped
orch_state_save SHIP_GATE
```

Phase 2 is then skipped. The secret scan in Phase 1 and the test gate in Phase 2b still run.

## Phase 0.8: Docs Sync

A ship that changes behaviour and leaves the docs behind is how a README starts lying. This phase
runs before the commit, so doc updates land in the same commit as the change they describe.

Inventory what changed and which docs this repo actually has:

```bash
CHANGED=$( { git diff --name-only HEAD; git diff --cached --name-only; } 2>/dev/null \
  | sort -u | grep -v '^$')

DOC_FILES=$(git ls-files 2>/dev/null | grep -Ei \
  '(^|/)(README|CHANGELOG|CONTRIBUTING|CLAUDE|AGENTS|INSTALL|UPGRADING)[^/]*\.(md|mdx|rst|txt)$|^(docs?|documentation|help|guides?|handbook)/.*\.(md|mdx|rst|txt)$|(^|/)SKILL\.md$|(^|/)\.env\.example$')

printf 'Changed:\n%s\n\nDocs in repo:\n%s\n' "$CHANGED" "${DOC_FILES:-none}"
```

Mechanical drift check, when the audit helper is reachable. Fails open, never blocks the ship:

```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/check-docs-claims.sh" \
         "$HOME/.claude/skills/audit/bin/check-docs-claims.sh"; do
  [ -f "$c" ] && { bash "$c" . 2>/dev/null; break; }
done
```

Now decide, do not ask. Read the diff and `references/docs-sync.md` (which doc to update when, the
hard rules, the fact check of edited docs), then update the docs that are actually wrong or
incomplete and report one line per file with the decision and its reason. Never create a doc file
that does not exist.

Set `SHIP_DOCS` to the number of doc files updated, or `none` when the diff touched no documented
surface. `none` is a legitimate outcome for a pure refactor, not a reason to skip the check.

```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
SHIP_DOCS={N|none}
orch_state_save SHIP_DOCS
```

## Phase 1: Commit

Show what will be committed:
```bash
git diff --stat HEAD 2>/dev/null
git status --short
```

**Arguments:** if the first token of `$ARGUMENTS` is `--quick`, it selects quick-fix mode (Phase 0.5) and is stripped before this branch; the rest, possibly empty, is the commit message.

**If the remaining `$ARGUMENTS` is non-empty:** use it verbatim as the commit message (skip generation).

**If the remaining `$ARGUMENTS` is empty:** read the diff and generate a conventional commit message:
- Format: `{type}({optional-scope}): {what changed in imperative mood}`
- Types: `feat`, `fix`, `refactor`, `chore`, `docs`, `style`, `test`
- One line, max 72 chars, no period at end

Print the generated message and commit with it, no question.

Stage all tracked modified files (not untracked):
```bash
git add -u   # already-staged files stay staged
```

Check the staged diff for sensitive file names and secret-shaped content (both, `references/rationale.md`):
```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block: source the lib again
git diff --cached --name-only | grep -iE '(\.env|secret|credential|\.pem|\.key)'   # -i: SECRET.txt and DB_CREDENTIAL.json are the same class
PRECHECK=$(orch_helper pre-checks.sh) || { echo "pre-checks.sh not found: the content secret scan cannot run, refusing to commit"; exit 1; }
bash "$PRECHECK" | grep -E '^SECRET_SCAN_RESULT=|^SECRET '
```
Filename hit: warn and AskUserQuestion — continue or abort? `SECRET_SCAN_RESULT=FINDINGS`: stop, do
not commit, name the `file:line` lines; this one is not a question.

```bash
git commit -m "{message}"
```

If commit fails (hook rejection, empty): run the log call (`outcome=commit_failed`), report the hook output and stop.

## Phase 2: Audit Gate

If Phase 0.5 set `SHIP_GATE=skipped`: print `Audit skipped (quick-fix mode, --quick).`
and go straight to Phase 2b. Do not run the block below, it would overwrite the saved value.
Phase 3's `git push` then triggers the push-guard hook's permission prompt when it lands on main/master (no fresh marker); that
prompt is expected in this mode.

```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block: source the lib again
MARKER="/tmp/claude-audit-passed-$(orch_hash_passed)"   # passed-family hash (no trailing newline), lib-orchestrator.sh
if [ -f "$MARKER" ]; then
  AGE=$(( $(date +%s) - $(stat -f%m "$MARKER" 2>/dev/null || stat -c%Y "$MARKER" 2>/dev/null) ))
  orch_marker_matches; MATCH_RC=$?
  if [ "$AGE" -ge 1800 ]; then
    echo "STALE: Audit marker is ${AGE}s old (limit: 1800s)."; SHIP_GATE=stale
  elif [ "$MATCH_RC" -eq 1 ]; then
    echo "STALE: Audit marker certifies a different tree than the one just committed (a code path changed after /audit ran; changed since the audit:)"; orch_marker_delta; SHIP_GATE=stale
  elif [ "$MATCH_RC" -eq 2 ]; then
    echo "Audit marker fresh (${AGE}s ago); only prose changed since the audited tree (docs sync), accepted:"; orch_marker_delta; SHIP_GATE=passed
  else
    echo "Audit marker fresh (${AGE}s ago) and bound to this tree. Proceeding to push."; SHIP_GATE=passed
  fi
  # The marker certifies the working tree (tree-hash.sh adds uncommitted and untracked files); the push sends HEAD.
  if [ "$SHIP_GATE" = passed ] && ! git diff --quiet --ignore-submodules=dirty HEAD; then
    echo "STALE: uncommitted tracked changes, HEAD is not the audited tree:"; git diff --name-only HEAD; SHIP_GATE=stale
  fi
  echo "UNTRACKED (in the audited tree, not in HEAD):"; git ls-files --others --exclude-standard
else
  echo "MISSING: No audit marker found."; SHIP_GATE=missing
fi
orch_state_save SHIP_GATE
```

A file listed under `UNTRACKED` that belongs to this change (a new test or source file) is committed
by name before the push; unrelated untracked files stay.

If marker missing or stale: no question. Note `git status --porcelain`, then invoke the audit skill
(`/audit`). Afterwards, in this order:

1. `/audit` clears the state this run shares with it. Restore it (`SHIP_GRANT` is read again, an
   expired grant means Phase 4 asks):

```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
IFS= read -r DEPLOY_COMMAND <<'EOF'
{DEPLOY_COMMAND as resolved in Phase 0}
EOF
IFS= read -r HEALTH_URL <<'EOF'
{HEALTH_URL from Phase 0, empty line if none}
EOF
DEPLOY_COMMAND="$DEPLOY_COMMAND"; HEALTH_URL="$HEALTH_URL"   # read above via quoted heredoc, never expanded
SHIP_DOCS="{SHIP_DOCS from Phase 0.8}"
SHIP_GRANT=$(orch_ship_grant)
orch_state_save DEPLOY_COMMAND HEALTH_URL SHIP_DOCS SHIP_GRANT
```

2. If the audit left changes (tracked modifications, or files it created, compared with the noted
   status): commit exactly those files by name (`git add -- <path>...`, never `git add -A`) as
   `fix: apply audit findings`.
3. Re-check the marker with the block above.

`SHIP_GATE=passed-after-rerun` on success (not `passed`: the gate DID fire, the ledger must show that, otherwise the ledger reads as a gate that never blocks even when it blocked-and-reran every time). On failure: `SHIP_GATE=blocked`, run the log call (`outcome=audit_failed`), then stop.

Never silently skip the audit: the only skip is the explicit `--quick` token. Each of these is set in a sourced block ending with `orch_state_save SHIP_GATE` (4a).

## Phase 2b: Test Gate

Only when `test-command:` is set in `.claude/ship.md`. Skip silently otherwise (`SHIP_TESTS=not_configured`).

Whatever you run, run it through `bash "$AUDIT_BIN/test-lock.sh" [--cached] --cmd "$TEST_COMMAND"` (zsh does not word-split the variable), also a test command you assemble yourself. Why the lock and the cache: `references/test-gate.md`.
Re-derived here, not carried over from Phase 0: every block is a fresh shell.

```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
TEST_COMMAND=$(orch_test_command_declared) || { SHIP_TESTS=not_configured; orch_state_save SHIP_TESTS; echo "SHIP_TESTS=not_configured"; exit 0; }
orch_resolve_audit_root || { echo "Abgebrochen: audit-Root nicht gefunden."; SHIP_TESTS=failed; orch_state_save SHIP_TESTS; exit 0; }
# --cached: the declared command is the full suite; a green run on an identical tree (deploy test, or an /audit that fell back to full) within 30 min is reused (TEST_CACHE_HIT)
if bash "$AUDIT_BIN/test-lock.sh" --cached --cmd "$TEST_COMMAND"; then SHIP_TESTS=passed; else SHIP_TESTS=failed; fi
orch_state_save SHIP_TESTS; echo "SHIP_TESTS=$SHIP_TESTS"
```

Green → `SHIP_TESTS=passed`, continue to push. Red → `SHIP_TESTS=failed`, run the log call (`outcome=test_failed`), then STOP. Report the failing tests and do not push. Fixing them is
new work: the user commits the fixes, then re-runs `/ship` (which re-audits and re-tests).

Why this phase exists: `references/test-gate.md`.

Never silently skip a red suite.

## Phase 3: Push

Quick-fix mode records the unaudited base before pushing, so commits stay findable for a later `/audit` (`references/audit-collection.md`):
```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done; orch_state_load; [ "$SHIP_GATE" = "skipped" ] && orch_unaudited_record; git push   # fresh shell per block; SHIP_GATE
```

If push fails:
- "Updates were rejected" (diverged): `git pull --rebase`, then go back to Phase 2 (audit gate) and Phase 2b (tests), then push; never push the rebased tree directly. A second rejection, or a rebase conflict: run the log call (`outcome=push_failed`), report and stop
- "No upstream branch": `git push -u origin $(git branch --show-current)`
- Any other error: run the log call (`outcome=push_failed`), then report and stop

## Phase 4: Deploy

If `DEPLOY_COMMAND` is `ci`: skip this phase (`SHIP_DEPLOY=ci`, sourced block, `orch_state_save SHIP_DEPLOY`). CI/CD will deploy from the push. Phase 5 waits for that CI run before the health check.

`DEPLOY_COMMAND` is repo-supplied, irreversible and production-facing: it runs unasked only with a ship
grant and an earlier approval of this exact text (`references/rationale.md`). Always print it first, then decide:

```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
orch_state_load   # DEPLOY_COMMAND, SHIP_GRANT from Phase 0
echo "Deploy command: $DEPLOY_COMMAND"
if [ "$SHIP_GRANT" = present ] && orch_deploy_approved "$DEPLOY_COMMAND"; then SHIP_DEPLOY_APPROVAL=approved; else SHIP_DEPLOY_APPROVAL=asked; fi
orch_state_save SHIP_DEPLOY_APPROVAL; echo "SHIP_DEPLOY_APPROVAL=$SHIP_DEPLOY_APPROVAL"
```

`approved`: run without a question. `asked` (no grant, new or changed command): one AskUserQuestion, showing the resolved `{DEPLOY_COMMAND}` in the question text:
- "Deploy" (default)
- "Skip deploy" → `SHIP_DEPLOY=skipped` (sourced block, `orch_state_save SHIP_DEPLOY`), skip Phase 5 (nothing new was deployed, a health check would only re-check the
  old version) and go straight to Summary Output with `Deploy: skipped by user`

On "Deploy" the next block records the approval and runs the command:
```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
orch_state_load   # DEPLOY_COMMAND as Phase 0 saved it, after the questions; SHIP_DEPLOY_APPROVAL from above
[ "$SHIP_DEPLOY_APPROVAL" = asked ] && orch_deploy_approve "$DEPLOY_COMMAND"   # the user just said yes to this exact text
RUN_COMMAND="$DEPLOY_COMMAND"
printf '%s' "$DEPLOY_COMMAND" | grep -Eq '^deploy [A-Za-z0-9._-]+$' && RUN_COMMAND="$DEPLOY_COMMAND --yes"   # --yes only for the exact form `deploy <app>`
eval "$RUN_COMMAND"   # the value shown above; same trust boundary as the test gate's eval
SHIP_DEPLOY=$([ $? -eq 0 ] && echo executed || echo failed); orch_state_save SHIP_DEPLOY; echo "SHIP_DEPLOY=$SHIP_DEPLOY"
```

Stream output. `SHIP_DEPLOY=executed` if it exits zero. If command exits non-zero: `SHIP_DEPLOY=failed`, jump to Phase 6.

## Phase 5: Verify

```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
orch_state_load   # DEPLOY_COMMAND, HEALTH_URL from Phase 0
# CI deploy: the deploy happens in the workflow the push triggered. A health check before that
# run finishes tests the previous version and reports OK for a deploy that has not happened.
# Wait for it; `gh run watch` blocks without sleeping. Call this block with
# the Bash tool's timeout at 600000 and re-run it when the tool times out: it re-finds the run.
CI_STATUS=n/a
if [ "$DEPLOY_COMMAND" = "ci" ]; then
  RUN_ID=$(gh run list --branch "$(git branch --show-current)" --limit 1 --json databaseId --jq '.[0].databaseId' 2>/dev/null)
  if [ -n "$RUN_ID" ]; then
    gh run watch "$RUN_ID" --exit-status --interval 15 >/dev/null 2>&1
    CI_STATUS=$(gh run view "$RUN_ID" --json status,conclusion --jq 'if .status=="completed" then .conclusion else .status end' 2>/dev/null || echo unknown)
    gh run view "$RUN_ID" --json url --jq .url 2>/dev/null
  else
    CI_STATUS=no_run_found   # the push may not have registered yet: re-run this block once
  fi
  echo "CI_STATUS=$CI_STATUS"
  [ "$CI_STATUS" = "success" ] || { echo "Health: skipped, CI run is $CI_STATUS (nothing new is deployed)"; HEALTH_URL=""; }
fi

# Health check. HEALTH_URL is repo-supplied (.claude/ship.md): only http(s), never a loopback,
# private, link-local or non-canonical numeric host; the parser and the filter live in the lib
# (orch_url_host / orch_host_public, 21-case test in the commit that added them).
case "$HEALTH_URL" in http://*|https://*) ;; "") ;; *) echo "Health: refusing non-http(s) URL from .claude/ship.md"; HEALTH_URL="";; esac
HEALTH_HOST=$(orch_url_host "$HEALTH_URL")
if [ -n "$HEALTH_URL" ] && ! orch_host_public "$HEALTH_HOST"; then echo "Health: refusing loopback/private/link-local/non-canonical host $HEALTH_HOST"; HEALTH_URL=""; fi
if [ -n "$HEALTH_URL" ]; then
  HTTP_STATUS=$(curl -so /dev/null -w "%{http_code}" --max-time 15 "$HEALTH_URL" 2>/dev/null)
  if [ "$HTTP_STATUS" -ge 200 ] && [ "$HTTP_STATUS" -lt 400 ]; then
    echo "Health: OK ($HTTP_STATUS) — $HEALTH_URL"
  else
    echo "Health: FAILED ($HTTP_STATUS) — $HEALTH_URL"
    # Jump to Phase 6 health-check-failed branch
  fi
else
  echo "Health: not configured (add 'health-check: https://...' to .claude/ship.md)"
fi
```

## Phase 5.5: Audit Collection
```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done; orch_state_load; [ "$SHIP_GATE" = "skipped" ] && COLLECTED_BASE=$(orch_unaudited_base) && echo "COLLECTED_COUNT=$(git rev-list --count "$COLLECTED_BASE"..HEAD 2>/dev/null)"   # fresh shell per block; SHIP_GATE
```
Only in quick-fix mode (`$SHIP_GATE` is `skipped`), no question (detail: `references/audit-collection.md`): keep the recorded base and collect; the Summary reports the collected count. A later `/audit` picks the collected commits up on its own.

## Phase 5.8: Tidy

Runs only after a successful push and a successful deploy with a passed (or not configured) health check; never after a failed push, deploy or health check (Phase 6 path). No questions in this phase.

```bash
for c in "$(dirname "${CLAUDE_SKILL_DIR:-/nonexistent}")/audit/bin/lib-orchestrator.sh" "$HOME/.claude/skills/audit/bin/lib-orchestrator.sh"; do [ -f "$c" ] && { . "$c"; break; }; done   # fresh shell per block
git fetch --prune origin
DEF=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##'); DEF="${DEF:-main}"
orch_tidy_branches | while IFS= read -r B; do
  git branch -d "$B" || echo "TIDY_LEFT local $B: git branch -D $B (after checking it is merged)"
  if git merge-base --is-ancestor "origin/$B" "origin/$DEF" 2>/dev/null; then echo "TIDY_LEFT remote $B: git push origin --delete $B (merged into origin/$DEF)"
  elif git rev-parse --verify -q "refs/remotes/origin/$B" >/dev/null; then echo "TIDY_LEFT remote $B: git push origin --delete $B (not merged into origin/$DEF)"; fi
done
```

Never `git branch -D`. A remote branch is never deleted here, only listed: a long-lived branch (staging, production) that merely lags the default looks the same as a merged feature branch.

Then run the cleanup steps in `references/closing.md` (own worktree, dev servers, simulator, T3
thread) and fill the Summary's `Tidy:` line from them and the `TIDY_LEFT` lines.

## Phase 6: Failure Handling

A failed CI run, deploy or health check: read `references/closing.md` and report with its
templates. Each one runs the log call first (`outcome=deploy_failed`, or `outcome=health_failed`
for the health check). The run stops there: no Phase 5.5, no Phase 5.8.

## Summary Output

Run the log call (`outcome=shipped`), then print the summary block from `references/closing.md`.
