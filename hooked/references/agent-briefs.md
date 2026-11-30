# Agent briefs

How the framework is split across Explore agents per app, and the brief every agent gets.

## Contents

- Group split
- Brief template
- Return format
- Dispatch settings

## Group split

Two Explore agents per app, both in one message so they run in parallel.

| Group | Covers |
|---|---|
| A | Steps 1, 2, 3 (H1.x, H2.x, H3.x), activation and time-to-value, permission prompt |
| B | Steps 4, 5, 6 (H4.x, H5.x, H6.x), endowed progress, goal gradient, in-app analytics inventory |

Items that are N.a. for the app type are dropped from the brief, not handed over with "skip this".

## Brief template

Fill every `<...>`. The brief is self-contained: the agent sees nothing of this skill.

```text
Read-only habit and retention check of one app. Do not modify files, do not run tests, artisan,
migrations, installs or any repo script. Use absolute paths in every Read, Grep and Glob call;
the repo is NOT your working directory.

Repo: <absolute repo path>
Profile: <type>, roles <roles>, platforms <platforms>
Core action per role: <role: action>
Internal trigger: <feeling> at <moment>

Check these items:
<paste the check items of this group verbatim from framework.md>

For each item decide: OK (implemented, cite file:line), Teilweise (present with a concrete gap),
Fehlt (absent and relevant), N.a. (one-line reason). Answer per role where roles differ. Quote
trigger copy from the lang files with file:line, exact wording. Count taps step by step with a
file:line per step. A config key alone is not evidence of behaviour; read the code.

Output, exactly this shape, nothing before or after:

## Status
| ID | Punkt | Rolle | Status | Beleg | Notiz |
(Status: OK / Teilweise / Fehlt / N.a.; Beleg file:line; Notiz max 15 words)

## Zitate
- <file:line> "<exact copy>" | Kanal | Zeitpunkt | gefühl/generisch/statistik

## Lücken
max 6: - <ID> | hoch/mittel/niedrig | <gap in one sentence> | <file:line where the fix goes>

Rules: no recommendation without a concrete code location. No code snippets. Max 700 words in
total. If you run out of turns, return what you have with the unchecked IDs listed under
"Nicht geprüft".
```

## Return format

- `Status` rows feed the per-step tables in the findings file.
- `Zitate` feed the quoted trigger copy.
- `Lücken` plus `Teilweise` and `Fehlt` rows feed the packages after Phase 3 verification.

## Dispatch settings

- `subagent_type: Explore`, `model: sonnet`, background is fine; both agents of an app in one
  message. The orchestrator waits for all notifications before verifying.
- Pass the repo path absolute, never relative to the session cwd.
- Several apps: about six agents in flight at once, so verification keeps pace with the returns.
