# Validation: metrics and --verify

Every package carries a validation contract (code criterion plus metric). This file holds the
metric catalog, window rules and the `--verify` procedure.

## Contents

- Metric catalog
- Benchmarks
- Comparison rule and window
- Privacy
- Verify procedure

## Metric catalog

| Metric | Definition and minimal instrumentation | Use when |
|---|---|---|
| D1/D7/D30 retention | First-open timestamp plus a daily active event; cohort by install or sign-up date | any app with returning users |
| DAU/MAU stickiness | One "active" event definition, counted daily and monthly | daily-habit apps |
| Activation rate | Share of new users reaching the named aha event within N days | onboarding or first-run packages |
| Time to first core action | Delta from first_open to the core event | step 2 and 3 packages |
| Notification funnel | permission_prompt_shown, permission_granted, notification_sent and notification_opened per type; notifications disabled as early churn signal | step 1 packages |
| Core actions per active user per week | Count of core events divided by weekly active users | step 2, 4, 6 packages |
| Re-engagement return rate | Share of users who return within 7 days of a trigger | step 1 and 5 packages |

## Benchmarks

Heavy caveat: aggregators disagree. Use them only as orientation, never as a target.

- Cross-category D1/D7/D30 about 21-25% / 8-13% / 3-7% (https://getstream.io/blog/app-retention-guide/).
- Push opt-in median about 49-53%, direct open rate about 3% (https://www.mobiloud.com/blog/push-notification-opt-in-rate/).
- DAU/MAU about 20% for B2B SaaS, 50%+ for daily products (blog heuristic).

## Comparison rule and window

Compare cohorts before vs after, or test vs control. Duolingo's own wins were under 4%, so small
apps need a long window or accept "Richtung" instead of significance, and say so in the result.

Window by app type:

- Daily habit: 14 to 28 days.
- Episodic: one full event cycle, or 60 to 90 days.
- Professional tool: 28 to 56 days.

## Privacy

Every new event must be covered by the app's privacy policy. No third-party analytics without
consent; prefer first-party.

## Verify procedure

`--verify <package file or run dir>`:

1. Read the package(s). Check those with status `geplant`, `umgesetzt` or `code-verifiziert`;
   report `offen` (not planned yet), `wirksam` and `unwirksam` (done) and skip them.
2. Code criteria: check each yourself (Read/Grep at the named place, recount taps from route to
   completion, quote copy). Mark each erfüllt or nicht erfüllt with file:line. All met: status
   `code-verifiziert`. Otherwise status `umgesetzt` with the failing criteria listed.
3. Metric: the window starts at the deploy date. Take it from the `deployed:` frontmatter field;
   if missing, use the commit date of the change on the default branch (`git -C <repo> log`) and ask
   the owner to confirm, then write it into `deployed:`. If deploy date plus window has not passed,
   write "Messung fällig ab <date>" and stop for this package. If it has passed, get the value: ask the owner via AskUserQuestion, or run the
   package's named query only if it is read-only and the owner approves.
4. Write `## Ergebnis`: date, each code criterion, Baseline to Wert, Ziel erreicht ja/nein/unklar,
   note on sample size. Set status `wirksam` or `unwirksam`.
5. Update the run index row.
6. Report in a few lines. For each `unwirksam` package add one line: "Nächster Schritt: neue
   Hypothese per /plan-it".
