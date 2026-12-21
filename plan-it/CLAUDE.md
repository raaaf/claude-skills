# /plan-it internals

Rules bound to `/plan-it`'s own pipeline. Cross-cutting rules (background subagents, model
choice, run ledger) live in the root `CLAUDE.md`.

## Effort levels

| Level | /plan-it (default `high`) |
|---|---|
| low | architecture + risk only, no eval |
| medium | architecture + risk always, design/product/simplicity by selection rule, no eval |
| high / xhigh (default) | same selection, full eval |

Selection rule (SKILL.md Phase 3): design only for UI/UX surfaces; product only when the feature is new to users or scope is undecided; simplicity only when scope is still open, its cuts are "zur Diskussion" and never auto-applied. The orchestrator runs the git drift check (challengers have no Bash) and passes `DRIFT_OUTPUT` into each briefing.

Dual-use rule: the SKILL.md frontmatter `effort:` also gets text-substituted into the `${CLAUDE_EFFORT}` block in the skill body that sets loop depth (challenge selection, evaluation). Lowering it for cost trades away plan thoroughness, not just model reasoning depth: check the effort table above before changing it.

## Gotchas

- **/plan-it plans are executor-grade handoff artifacts** (`references/plan-templates.md`): they end in a `## Delegate spec` section (/delegate mini-spec format) that `/delegate <plan file>` reuses; the body before it stays at about 1,500 words. `/plan-it execute <plan>` (isolated worktree, merging stays with the user) and `/plan-it reconcile`: `references/execute-review.md`.
