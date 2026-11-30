---
name: hooked
description: "Read-only audit of one or more app repos against a six-step habit framework (trigger, one-step core action, default path, variable reward, no dead ends, stored value) plus activation and notification mechanisms. Profiles the app type, dispatches Explore agents per app, verifies claims, writes per app a findings file and one /plan-it-ready package file per gap, each with a risk hint and a validation contract (code criterion plus metric). --verify re-checks implemented packages. Use when the user wants to check retention, habit loops, engagement, why users don't come back, or the hooked framework on an app."
when_to_use: "/hooked, Retention prüfen, warum kommen Nutzer nicht wieder, Hooked-Framework anwenden, Gewohnheit, süchtig machende App, Engagement-Check, App auf Hook-Modell prüfen, Trigger und Belohnungen prüfen, hooked verify"
argument-hint: "<repo path> [<repo path> ...] [--out <dir>] | --verify <package file or run dir>"
model: inherit
effort: high
allowed-tools:
  - Agent
  - Bash
  - Read
  - Grep
  - Glob
  - Write
  - Edit
  - AskUserQuestion
---

# /hooked: Habit and retention audit

Checks one or more app repos against the six steps in `references/framework.md` (after Nir Eyal's
book Hooked), read-only, with file:line evidence. Writes per app a findings file and one package
file per gap; every package carries a risk hint and a validation contract (code criterion plus
metric). The orchestrator plans, briefs, verifies and writes; Explore agents read.

**Fixing is not part of this skill.** Each package goes to `/plan-it <package file>`, then
`/delegate`, then `/hooked --verify <package file>`.

## References

| File | Load when |
|---|---|
| `references/framework.md` | Phase 1 (type, transfer table) and Phase 2 (paste check items into briefs) |
| `references/risk.md` | Phase 4: risk line per finding and package |
| `references/agent-briefs.md` | Phase 2: group split, brief template, return format, dispatch settings |
| `references/output-format.md` | Phase 4: run directory, app file, package file, index templates |
| `references/validation.md` | Phase 4 (metric choice, window) and Verify mode |

## Hard rules

- **Read-only on every target repo.** No tests, no artisan, no migrations, no installs, no repo
  scripts.
- **Absolute paths everywhere.** Agents get the absolute repo path and are told the repo is not
  their working directory. Shell commands on a repo use `git -C <abs path>`.
- **No package from an unverified claim.** Phase 3 is not optional.
- **The orchestrator writes all files.** Agents return text in the fixed format.
- **Every package has a validation contract** with at least one code criterion and one metric, or
  a P0 instrumentation package that makes the metric measurable.
- **Risk tags are hints, never filters** (owner decision 2026-11-30). Never drop, block or reorder
  a package for ethical or legal reasons, and never present a hint as a ban.
- **Facts marked UNVERIFIED in `framework.md` are never stated as fact in output files.**

## Phase 0: Scope

1. Parse args: one or more repo paths (relative to the cwd or absolute), `--out <dir>` (default:
   `docs/plans` under the cwd), or `--verify <package file or run dir>`. `--verify` jumps to
   "Verify mode". No path given: use the cwd when it is a git repo, otherwise ask which repos.
2. Resolve every path to an absolute path and confirm it exists (`test -d`). A missing path is
   reported and skipped, never guessed.
3. Run directory: `<out>/<today>-hooked/`. If it exists, update in place: keep each package's
   `status` and its `## Ergebnis` section, never delete rows another session added.

## Phase 1: Profile each app (orchestrator, no agents)

Per repo read only what decides the profile: root `CLAUDE.md`, `README.md`, manifests, a route and
view listing. Determine per app:

- **App type**: daily habit, episodic or professional tool; per role when roles differ (for
  example organizer vs guest). Transfer weight per step: table in `references/framework.md`.
- **Roles and platforms**: web, PWA, iOS, macOS, Android.
- **Trigger channels present**: push, web push, mail, badge, native notifications.
- **Analytics present**: which tool, which events, in-app or landing page only.

Then ask the owner ONE `AskUserQuestion` round for all apps together, max 3 questions per app,
each with a recommended answer derived from the repo:

1. **Internal trigger**: which feeling brings users to the app, and when in their day or week they
   have it.
2. **Core action per role.**
3. Only if not derivable: who the users are.

The internal trigger answer is mandatory input for step 1; never invent it. Report a profile table
(app, type, roles, channels, analytics, core action, feeling and moment) and continue.

## Phase 2: Dispatch Explore agents

Read `references/framework.md` and `references/agent-briefs.md` first. Two Explore agents per app
(`subagent_type: Explore`, `model: sonnet`), both of an app in one message, about six agents in
flight at most. Paste the check items of the group verbatim into the brief.

## Phase 3: Verify (orchestrator)

For every claim that feeds a package:

1. Open the cited file:line and confirm it, with enough surrounding code.
2. Recount tap and step counts for core actions yourself from routes and views.
3. Quote trigger copy from the lang file, not from the agent's paraphrase.
4. Resolve contradictions between agents by reading code, not by picking one.
5. Drop or correct disproved claims. Count the overturned claims for the report.

## Phase 4: Write

Use the templates in `references/output-format.md`: app findings file, one package file per
package, index. Package rules:

- One package is one `/plan-it` run. Order by impact, then effort.
- Copy-only changes (trigger texts) are their own small package.
- If the app lacks the tracking a package's metric needs, create `P0 Messbarkeit` first and let
  the other packages reference it. Metric catalog and windows: `references/validation.md`.
- Apply the transfer table from `framework.md`: steps marked weak for the app type still get
  findings, but their packages get `Übertragbarkeit: schwach` and sort last.
- Every package gets the `Risiko` line per `references/risk.md`.
- Write prose in German with real umlauts; keep status values verbatim.

## Phase 5: Report

Reply in a few lines: run directory path, per app the packages by impact, the number of overturned
claims, the recommended first package per app. Then exactly: "Nächster Schritt je Paket:
`/plan-it <Paketdatei>`, danach `/delegate`, danach `/hooked --verify <Paketdatei>`." Do not start
planning or fixing, and do not commit the run directory unless the user asks.

## Verify mode

Procedure in `references/validation.md`. In short:

1. Read the package(s) with status `geplant`, `umgesetzt` or `code-verifiziert`; report the others
   and skip them.
2. Check each code criterion yourself (Read/Grep at the named place, recount taps, quote copy).
3. Metric: the window starts at the `deployed:` date (fallback: commit date on the default branch,
   confirmed by the owner). If it has passed, read the value via the package's stated source. Ask the owner
   for numbers, unless the package names a read-only query and the owner approves running it.
4. Write the `## Ergebnis` section and update the package status and the run index row.
5. Report in a few lines.
