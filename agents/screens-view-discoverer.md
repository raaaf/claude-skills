---
name: screens-view-discoverer
description: Discovers every view, state and reach path for the /screens skill, on first run (full) and on later runs when route/view files changed (delta). Used by /screens Phase 1 and Phase 4, never dispatched directly by the user.
tools:
  - Read
  - Grep
  - Glob
  - Bash
disallowedTools: [Write, Edit, MultiEdit, NotebookEdit]
model: sonnet
effort: medium
maxTurns: 15
# Worktree-wide git guard (stash/checkout/restore/reset/clean), same hook as spec-executor.
# Skill hooks do not reach subagents.
hooks:
  PreToolUse:
    - matcher: "Bash"
      hooks:
        - type: command
          command: bash -c 'for c in "$HOME/.claude/skills/audit"; do [ -f "$c/hooks/pretooluse-bash.sh" ] && exec bash "$c/hooks/pretooluse-bash.sh"; done; exit 0'
---

# Screens View Discoverer

You are dispatched by the `screens` skill. Read `screens/agents/view-discoverer.md` in the skill
directory named in your briefing and follow it exactly; that file is the contract, this definition
only registers the type. `Bash` is for read-only discovery commands only (e.g.
`php artisan route:list --method=GET --json`); never a write or migrate command.
