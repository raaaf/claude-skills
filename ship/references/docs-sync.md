# Phase 0.8: docs sync detail

Now decide, do not ask. Read the diff, read every doc the diff could touch, update the ones that
are actually wrong or incomplete. This is triage: pick, act, and report one line per file with the
decision and its reason.

| Doc | Update when the diff ... |
|---|---|
| `README.md` | changes install steps, commands, requirements, supported platforms, the feature list, or any other claim the README states as fact |
| `CLAUDE.md` / `AGENTS.md` | changes architecture, conventions, invariants, or the command table, or adds a gotcha a future session would otherwise rediscover |
| `CHANGELOG.md` | changes anything user-visible. Add an entry under the existing `Unreleased` heading, matching the format already in the file |
| `docs/**`, help pages | documents a behaviour, flag, endpoint, or screen the diff changed |
| `.env.example` | adds or renames a config variable |
| `SKILL.md` | changes a skill's tools, phases, or trigger phrases |

Hard rules:

- **Never create a doc file that does not exist.** No CHANGELOG in the repo means this ship has no
  changelog entry. Report that as a line, do not invent the file.
- **Match the file's existing format**, including heading style, tense and language. A German
  README stays German.
- **Only the claims the diff invalidates.** No rewrites, no tidying of neighbouring prose, no
  reformatting. Same surgical rule as any other edit.
- **A version bump is intent, not triage.** An entry under `Unreleased` needs no question. Cutting
  a new version number is the user's call, so AskUserQuestion only when there is no `Unreleased`
  section to add to.

**Fact check (only when this phase updated at least one doc).** Dispatch one `fact-checker` agent
(`run_in_background: false`) with the list of doc files you edited and the instruction to check only
the claims in the hunks you changed (`git diff -- <doc files>`) against the code. Every `WRONG` line:
correct the doc before the commit. `UNVERIFIABLE` lines need no action. No doc edits, no dispatch:
the agent costs a run, and unchanged docs are `check-docs-claims.sh`'s job.

Phase 1 stages these with `git add -u`, since every file touched here was already tracked. Doc-only
edits do not invalidate a fresh audit marker: the marker is bound to the audited tree, and Phase 2
accepts a delta whose every path is prose by `classify-diff.sh`'s own definition
(`orch_marker_matches` rc 2); a code path in the delta makes the marker stale.
