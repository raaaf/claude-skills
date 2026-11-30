# Output format

What the orchestrator writes. Headings and table columns below are German user-facing output;
keep status values verbatim.

## Contents

- Run directory
- Findings file template
- Package file template
- Index template

## Run directory

`<out>/<YYYY-MM-DD>-hooked/`, where `<out>` defaults to `docs/plans` under the current working
directory.

- `README.md`: the index.
- `<app>/befunde.md`: findings per app.
- `<app>/P<n>-<slug>.md`: one package file per package, the input for `/plan-it`.

Existing run directory: update in place. Keep each package's `status` and `## Ergebnis` section;
append new packages with the next free number; never delete rows another session added.

## Findings file template

```markdown
# <app>: Befunde

Stand <YYYY-MM-DD>, read-only geprüft (<n> Agents, Stichproben). Repo: `<absolute path>`.
Typ: <daily habit | episodic | professional tool> (<Rolle: Typ, wenn abweichend>).
Rollen: <Rollen>. Kernaktion: <je Rolle>. Gefühl und Moment: <Gefühl, wann>.
Widerlegte Agent-Aussagen: <n>.

## Schritt 1: Auslöser

| ID | Rolle | Status | Beleg | Notiz |
|---|---|---|---|---|
| H1.1 | <Rolle> | Teilweise | `<file>:<line>` | <max 15 Wörter> |

Zitate der Auslöser-Texte:

- `<file>:<line>` "<exakter Text>" | <Kanal> | <Zeitpunkt> | <gefühl/generisch/statistik>

## Schritt 2 bis 6

<je Schritt dieselbe Tabelle>

## Ergänzende Mechanismen

<Aktivierung, Endowed Progress, Goal Gradient, Open Loops, Peak-End, Streak-Schutz: je eine Zeile
mit Befund und Beleg, oder "nicht relevant">

## Pakete

| # | Paket | Schritt | Übertragbarkeit | Risiko | Datei |
|---|---|---|---|---|---|
| P0 | Messbarkeit | - | - | <tag> | [P0-messbarkeit.md](P0-messbarkeit.md) |
```

## Package file template

```markdown
---
source: hooked
app: <name>
repo: <absolute path>
step: <1-6 or extra mechanism>
status: offen   # offen | geplant | umgesetzt | code-verifiziert | wirksam | unwirksam
created: <date>
plan:            # path of the /plan-it plan, set by /plan-it
deployed:        # deploy date, set by /hooked --verify
---
# P<n>: <title>

## Problem
<2-4 Sätze, Beleg file:line, zitierter Text wo relevant>

## Ziel
<das Verhalten nach der Änderung, aus Sicht der Nutzer>

## Umfang
<was drin und draußen ist; Dateien, die sich voraussichtlich ändern>

Übertragbarkeit: stark | mittel | schwach (<Notiz>)
Risiko: keins | ethik | recht. <ein Satz Begründung, benannte Regel>

## Validierungsvertrag
Verbindlich für /plan-it und /delegate: unverändert in die Definition of Done übernehmen.

Code-Kriterien (sofort prüfbar):
- [ ] <beobachtbar, aus dem Code prüfbar: z. B. "Kernaktion in 1 Tap ab Startseite (Route X, View Y)",
      "Push-Text nennt Gastnamen (lang/de/notifications.php Key Z)", "Leerer Zustand X hat Button Y">

Metrik:
- Kennzahl: <z. B. D7-Retention Organisatoren, Push-Öffnungsrate Typ X, Zeit bis erste Kernaktion>
- Event(s): <Tracking-Events; "neu, siehe P0", falls sie fehlen>
- Quelle: <wo die Zahl gelesen wird: Tabelle, Query, Dashboard>
- Baseline: <Wert oder "wird mit P0 erhoben">
- Ziel: <Richtung und Schwelle, z. B. "+2 Prozentpunkte" oder "steigt">
- Messfenster: <z. B. 28 Tage nach Deploy>

## Ergebnis
(leer, wird von /hooked --verify geschrieben)
```

## Index template

```markdown
# Hooked-Audit: <Umfang, z. B. "alle Apps">

<Zwei bis drei Sätze: was geprüft wurde, read-only mit Belegen; eine Befunddatei und je Lücke eine
Paketdatei pro App; Umsetzung per /plan-it und /delegate, Prüfung per /hooked --verify.>

## Übersicht

| App | Typ | Pakete (hoch/mittel/niedrig) | Erstes Paket | Status |
|---|---|---|---|---|
| <app> | <Typ> | <h>/<m>/<n> | [P<n>](<app>/P<n>-<slug>.md) | Befunde und Pakete fertig, nichts umgesetzt |

## Muster über mehrere Apps

| Lücke | Apps | Gemeinsamer Ansatz |
|---|---|---|
| <Lücke in 2+ Apps> | <Apps> | <ein gemeinsames Vorgehen> |

## Offene Entscheidungen

| # | App | Frage |
|---|---|---|
| E1 | <App oder "alle"> | <eine Frage an den Owner> |
```
