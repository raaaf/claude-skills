# Risk hints: ethics and law

Hints only (owner decision 2026-11-30). The skill never drops or blocks a package for these
reasons and never presents a hint as a ban. Status of law as of 2026-11-30; re-check dates before
relying on them.

## Contents

- Risk tag scale
- Ethics tests
- Legal map
- Risk by step
- Automatic `recht` patterns

## Risk tag scale

Every finding and package carries one tag plus one line of reason:

- `keins`: no concern found.
- `ethik`: an ethics test below raises a question.
- `recht`: a named rule applies; the line names the rule.

Format in the package: `Risiko: keins | ethik | recht. <one line reason, named rule>`.

## Ethics tests

One line each:

- Eyal's Manipulation Matrix: would I use it myself, and does it materially improve users' lives?
  The regret test: would users still act if they knew what the designer knows?
  https://fourweekmba.com/hook-model/. Critique: both are self-assessment
  (https://axbom.com/nir-eyal-habit-danger/).
- Rework test: would your best customer feel helped or handled?
  https://resources.rework.com/libraries/growth-frameworks/hook-model
- CHT design for disconnection: break reminders, do-not-disturb.

## Legal map

- **EU DSA Art. 25**: no interfaces that deceive, manipulate or impair free decisions; Recital 67
  names repeated prompts, hard cancellation, hard-to-change defaults; applies to online platforms.
  https://www.springlex.eu/en/packages/dsa/dsa-regulation/article-25/
- **EU Digital Fairness Act**: Commission proposal of 11 Nov 2026 (COM(2026) 1100), NOT law yet.
  Targets autoplay, infinite scroll, unprompted notifications, streak rewards; reported right for
  users to switch these off (law-firm summaries; default-on vs off unclear).
  https://www.europarl.europa.eu/legislative-train/theme-protecting-our-democracy-upholding-our-values/file-digital-fairness-act
  and
  https://www.taylorwessing.com/en/insights-and-events/insights/2026/10/eu-digital-fairness-act-dark-patterns-and-addictive-designs
- **UCPD / German UWG**: nagging and confirmshaming treated as aggressive practices (Annex I No.
  26).
  https://www.wettbewerbszentrale.de/wp-content/uploads/2025/10/Position-Paper-of-the-Wettbewerbszentrale-DFA-final-2025_10_21.pdf
- **Apple App Review 4.5.4**: no marketing push without explicit in-app opt-in and an in-app
  opt-out. https://appclearance.com/guides/4-5-4-push-notifications
- **Android 13+**: `POST_NOTIFICATIONS` runtime permission.
- **GDPR + EDPB Guidelines 03/2022** on deceptive design patterns (Overloading, Skipping,
  Stirring, Obstructing, Fickle, Left in the Dark). Behavioural tracking for step 6 needs a legal
  basis and must appear in the privacy policy.
  https://www.edpb.europa.eu/documents/guideline/guidelines-032022-on-deceptive-design-patterns-in-social-media-platform_en

## Risk by step

| Rank | Step | Why |
|---|---|---|
| 1 (highest) | 5 Bottomless Pit | autoplay and infinite scroll named in DFA and DSA cases |
| 2 | 4 Slot Machine | variable rewards and streaks in the DFA catalogue |
| 3 | 1 Itch | marketing push: Apple 4.5.4, nagging, DFA unprompted notifications |
| 4 | 2 Lazy Thumb | streak variants |
| 5 | 6 Piggy Bank | profiling (GDPR); obstruction of export is lock-in |
| 6 | 3 Paved Path | only when defaults are hard to change or favour the operator |

## Automatic `recht` patterns

These get `recht` without further weighing:

- Marketing push without an in-app opt-in.
- Repeated permission prompts after a no.
- Confirmshaming copy.
- Defaults that opt users into paid or data-sharing options.
- No way to switch off autoplay or streak reminders.
- Tracking without a privacy-policy mention.
