# Framework: six steps and supplementary mechanisms

The checks agents run and the packages the orchestrator writes. Items marked UNVERIFIED are never
stated as fact in output files.

## Contents

- Step 1: Itch (Auslöser)
- Step 2: Lazy Thumb (Kernaktion)
- Step 3: Paved Path (Standardweg)
- Step 4: Slot Machine (variable Belohnung)
- Step 5: Bottomless Pit (keine Sackgassen)
- Step 6: Piggy Bank (gespeicherter Wert)
- Supplementary mechanisms
- Transfer by app type

## Step 1: Itch (Auslöser)

**Principle.** External triggers (push, mail, badges) should, over time, attach to an internal
trigger: a feeling such as boredom, curiosity, worry, anticipation or feeling behind. Copy names
the feeling, not stats ("Lisa kommt zu deiner Party" beats "1 new RSVP"; "Diese Woche liegen 6
Stunden unabgerechnet" beats a stats digest). Timing matters: send when the user typically has
that feeling (commute, Monday morning, evening before the event). Generic copy ("Wir vermissen
dich", "Lange nicht gesehen", "Use our app") is a gap.

**Evidence.** Eyal, Hooked (2014). Triggered vs generic push open rates 14.4% vs 4.19% (vendor
data, https://www.shno.co/marketing-statistics/push-notification-statistics). Permission priming
(vendor claim, https://www.mobiloud.com/blog/push-notification-opt-in-rate/).

**Checks (answerable from code with file:line).**

- H1.1 List every trigger channel (push, web push, mail, badge, native) and every notification or
  mail class with its schedule.
- H1.2 Quote the copy of each class from the lang file (file:line).
- H1.3 Classify each copy as feeling/specific vs generic/stat.
- H1.4 Compare the send timing with the feeling's moment from Phase 1.
- H1.5 Badge content: what does the badge count, and is that the thing the user feels?
- H1.6 Push permission prompt timing: asked after first value, not on first launch.
- H1.7 Frequency: more than about 3 to 5 a week is a risk (UNVERIFIED, secondary sources).

**Typical gaps.** Generic or stat copy; one fixed send time for everyone; permission asked on
first launch; badge counts something users do not care about.

**Package pattern.** Copy-only package rewriting trigger texts around the feeling; a timing package
shifting the schedule to the feeling's moment; a priming screen before the system prompt.

## Step 2: Lazy Thumb (Kernaktion)

**Principle.** BJ Fogg B=MAP: motivation fluctuates, ability is controllable. Make the core action
one step so it happens at low motivation.

**Evidence.** Duolingo lowered the bar for the streak (one lesson instead of the full daily goal):
D14 retention +3.3% relative, DAU +1% (secondary source,
https://note.com/octolens/n/ned9ba748be84?hl=en, UNVERIFIED against a Duolingo primary). Cal AI
(photo of the plate) passed 15M downloads in under two years
(https://techcrunch.com/2026/03/02/myfitnesspal-has-acquired-cal-ai-the-viral-calorie-app-built-by-teens/).

**Checks.**

- H2.1 Name the core action per role.
- H2.2 Count taps from app open to completed action, citing each step (file:line).
- H2.3 Is the primary control the largest element and bottom-aligned on mobile (thumb zone)?
- H2.4 Is there a native shortcut where the platform offers one (widget, menu bar, share sheet,
  quick action)?
- H2.5 Is the bar for "done" low (a streak or goal counts after the smallest meaningful action)?

**Typical gaps.** Core action behind a menu or several screens; primary button small or at the top;
no widget or quick action; "done" requires the full goal.

**Package pattern.** Put the action on the start screen; shorten the flow; add a platform shortcut;
lower the completion threshold.

## Step 3: Paved Path (Standardweg)

**Principle.** People take the default. On open, show the one next action, not a menu; every choice
gets a preselected default that serves the user.

**Evidence.** Johnson & Goldstein, Science 2003: opt-in consent 4% to 28%, opt-out 85.9% to
99.98% (https://www.researchgate.net/publication/8996952_Medicine_Do_defaults_save_lives). Do NOT
use the video's "23% vs 86%" figures.

**Checks.**

- H3.1 What does a returning user see first (file:line of the start view)?
- H3.2 Is there exactly one highlighted next action?
- H3.3 List every choice point in the core flow; does each have a default (last used, only option,
  most common)?
- H3.4 Does the empty or first-run state show one action?

**Typical gaps.** Start screen is a dashboard of equal options; forms without prefill; first run
shows an empty list.

**Package pattern.** One "next action" card on the start view; prefill from last use; a single
call to action in empty states.

## Step 4: Slot Machine (variable Belohnung)

**Principle.** Predictable rewards fade (the tenth identical badge does nothing); variable rewards
in timing and size keep behaviour going, and they should come fairly often. Prefer real variable
outcomes the product already has (a reply, a payment, a new photo, who said yes) over artificial
randomness.

**Evidence.** Skinner's variable-ratio reinforcement. Tinder co-founder Jonathan Badeen cited
Skinner for the swipe
(https://lithub.com/swipe-right-for-loneliness-on-the-gamification-of-dating-apps/).

**Checks.**

- H4.1 List every feedback or reward after the core action and at milestones (toasts, confetti,
  haptics, badges), with file:line.
- H4.2 Classify each as predictable or variable.
- H4.3 Is a naturally variable event (a reply, a payment, a new RSVP) surfaced as a moment or
  buried in a list?

**Typical gaps.** Identical toast every time; variable events only visible in a list; no feedback
at all after the core action.

**Package pattern.** Surface the real variable event as its own moment (screen, notification,
widget); vary the feedback on the real outcome, not on dice.

## Step 5: Bottomless Pit (keine Sackgassen)

**Principle.** Stop signals invite the question "should I stop?". Every end state offers the next
thing.

**Evidence.** Aza Raskin (infinite scroll) estimated about 200,000 human lifetimes wasted per day,
secondary sources, no methodology (https://en.wikipedia.org/wiki/Infinite_scrolling). TikTok
internal document (Kentucky suit, 2024): habit forms after 260 videos, about 35 minutes
(https://www.npr.org/2024/10/11/nx-s1-5149878/lawsuit-documents-reveal-what-tiktok-executives-know-about-apps-effect-on-teenagers).

**Checks.**

- H5.1 List empty states, end of lists, post-completion screens, error states, and past or finished
  objects.
- H5.2 Per item: is a next action present, yes or no (file:line)?

**Typical gaps.** Completion screen with only "Done"; finished event with no path to the next one;
error state without a retry or alternative.

**Package pattern.** Add the next logical action to each end state (next occurrence, duplicate,
invite again), without endless-feed mechanics.

## Step 6: Piggy Bank (gespeicherter Wert)

**Principle.** Test question: if a user uninstalls today, do they lose something? Every use should
leave value (history, preferences, contacts, templates, a model that learns). Track what users do
(searches, clicks, inputs), give them more of it, let them build on it (progress, levels,
personalisation).

**Evidence.** Netflix estimated its recommendation system saves about $1B a year (Gomez-Uribe &
Hunt, 2015, ACM TMIS). IKEA effect (Norton et al. 2012,
https://dash.harvard.edu/bitstream/handle/1/12136084/norton%20mochon%20ariely%20third%20round%5B1%5D.pdf?sequence=3).

**Checks.**

- H6.1 What accumulates per user (history, contacts, templates, preferences)?
- H6.2 Is it reused to prefill or personalise?
- H6.3 What usage tracking exists in-app, not only on the landing page?
- H6.4 Export and portability: stored value must not become lock-in by obstruction (see
  `risk.md`).

**Typical gaps.** Data stored but never reused; no templates; no in-app events at all.

**Package pattern.** Prefill from history; save templates; recent contacts; a visible history view.

## Supplementary mechanisms

Each extends a step; check where the app type allows.

- **Activation / aha moment and time-to-value** (extends 2 and 3): name the aha event; if it takes
  more than one session, create an earlier one.
  https://www.june.so/blog/activation-playbook
- **Endowed progress** (extends 3 and 6): a head start raises completion (car wash: 34% vs 19%,
  Nunes & Drèze 2006). https://siliconcanals.com/t-car-wash-loyalty-cards-endowed-progress/
- **Goal gradient** (extends 4 and 6): effort rises near the goal; show progress toward it (Kivetz
  et al. 2006). https://www.columbia.edu/~rk566/Session4/Goal-Gradient_Illusionary_Goal_Progress.pdf
- **Open loops** (extends 1 and 5): an unfinished task pulls back; the memory effect (Zeigarnik)
  did not hold in a 2025 meta-analysis, the motivational pull holds better (Masicampo & Baumeister
  2011, https://users.wfu.edu/masicaej/MasicampoBaumeister2011JPSP.pdf).
- **Peak-end** (extends 4): the end of an experience weighs heavily; design the completion screen
  (Kahneman et al. 1993, source not checked: UNVERIFIED).
- **Loss aversion and streak protection** (extends 4 and 6): streaks plus a freeze
  (https://blog.duolingo.com/how-duolingo-streak-builds-habit); a 7-day streak makes learners 3.6x
  more likely to finish a course (same source).
- **Notification frequency and disabling as churn signal** (extends 1): UNVERIFIED, secondary
  sources.

## Transfer by app type

Eyal's guidance: a habit needs roughly weekly use; professional tools should build the loop from
the work itself (https://kompassify.com/blog/hook-model-guide).

| Step | Daily habit | Episodic (events, travel) | Professional tool |
|---|---|---|---|
| 1 Itch | stark | stark (anticipation around the occurrence) | stark (work-derived feelings: money left unbilled, deadline worry) |
| 2 Lazy Thumb | stark | stark | stark |
| 3 Paved Path | stark | stark | stark |
| 4 Slot Machine | stark | mittel (real variable events only) | schwach (only real variable outcomes like payments) |
| 5 Bottomless Pit | stark | mittel (path from one occurrence to the next, not endless scroll) | schwach (next useful work step only, no engagement loops) |
| 6 Piggy Bank | stark | stark (contacts, templates, history) | stark (data, templates, rules) |
