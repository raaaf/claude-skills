# `.store-assets/store-assets.json` schema

Lives inside the target project, never inside this skill (Non-Goal: no brand values hardcoded
here). One config per project.

```json
{
  "brand": {
    "headline_font": { "family": "Holdstone", "path": "resources/fonts/Holdstone.woff2" },
    "subline_font": { "family": "Inter Variable", "path": "public/fonts/Inter.woff2" },
    "logo": "public/images/auth/events-logo.svg"
  },
  "locales": ["de", "en"],
  "formats": {
    "ios-6.9": { "width": 1320, "height": 2868 },
    "ios-ipad-13": { "width": 2064, "height": 2752 },
    "play-phone": { "width": 1440, "height": 2560 },
    "play-feature": { "width": 1024, "height": 500 }
  },
  "scenes": [
    {
      "id": "01-hero",
      "layout": "combo",
      "combo": {
        "front": {
          "source": { "de": { "dark": "tests/Browser/screenshots/marketing/appstore/de/dark/eventpage-top.png" }, "en": { "dark": "tests/Browser/screenshots/marketing/appstore/en/dark/eventpage-top.png" } },
          "crop_top_px": 210,
          "ios_color": "Black"
        },
        "back": {
          "source": { "de": { "dark": "tests/Browser/screenshots/marketing/appstore/de/dark/bring-list.png" }, "en": { "dark": "tests/Browser/screenshots/marketing/appstore/en/dark/bring-list.png" } },
          "crop_top_px": 270,
          "ios_color": "Silver"
        }
      },
      "background": "#04081f",
      "foreground": "#ffffff",
      "text": {
        "de": { "headline": "Schluss mit dem WhatsApp-Chaos.", "reviewed": false, "reviewed_hash": null },
        "en": { "headline": "End the WhatsApp chaos.", "reviewed": false, "reviewed_hash": null }
      }
    },
    {
      "id": "08-expenses",
      "source": {
        "de": { "light": "tests/Browser/screenshots/marketing/appstore/de/light/expenses.png" },
        "en": { "light": "tests/Browser/screenshots/marketing/appstore/en/light/expenses.png" }
      },
      "background": "#f7f7f7",
      "foreground": "#04081f",
      "crop_top_px": 0,
      "pills": {
        "de": ["Erstes Event kostenlos", "Kein Account für Gäste"],
        "en": ["First event is free", "No account needed for guests"]
      },
      "text": {
        "de": {
          "headline": "Schluss mit Excel für die Kostenteilung.",
          "subline": "Ausgaben eintragen, automatisch fair aufgeteilt.",
          "reviewed": false,
          "reviewed_hash": null
        },
        "en": {
          "headline": "No more spreadsheets for splitting costs.",
          "subline": "Log expenses, split automatically and fair.",
          "reviewed": false,
          "reviewed_hash": null
        }
      }
    }
  ],
  "video": {
    "scene_order": ["01-hero", "02-rsvp"],
    "duration_per_scene_s": 3.5
  },
  "runtime": {
    "hyperframes": "0.8.72"
  }
}
```

## Field reference

- `output_dir` (optional) — project-relative root for rendered stills, default
  `native/store-assets/generated`. Both `render.mjs` and `validate.mjs` read it; files land in
  `<output_dir>/<format>/<locale>/<scene-id>.jpg`.
- `brand.headline_font` / `brand.subline_font` — `family`: the CSS `font-family` name used in the
  scene's `@font-face`. `path`: project-relative path to the font file (`.woff2`, `.woff`, `.ttf` or `.otf`; the CSS `format()` is derived from the extension). No fallback font is
  ever baked into the output (Edge Cases in `SKILL.md`): a font that fails
  `document.fonts.check()` aborts the render instead of silently substituting one.
- `brand.logo` — project-relative path to the logo asset placed on the canvas.
- `locales` — ordered list of locale codes to render (`de`, `en`, ...).
- `formats.<id>` — pixel `width`/`height` per store target. `store-specs.md` is the source of
  truth for which format ids exist and their exact sizes; this list mirrors it for the given
  project (a project may render a subset, never a size store-specs.md does not list). Device choice
  follows the format, not the scene: `ios-6.9` always renders an iPhone screen, `play-phone` always
  an Android screen, `ios-ipad-13` a frameless iPad screenshot (`bin/render.mjs`'s
  `DEVICE_BY_FORMAT`), `ios-ipad-13-landscape` (2752x2064, optional) the same frameless iPad in a
  landscape canvas, `mac` (2880x1800, the exact size `validate.mjs` requires) a frameless macOS window
  capture with a 1 px hairline and a strong shadow, `play-feature` never shows a device.
- `scenes[]` — one entry per screen in the store screenshot sequence.
  - `id` — stable scene id, also the output filename prefix (`<id>.jpg`).
  - `formats` (optional) — array of format ids the scene renders in, default: every format in the
    config's `formats`. Use `["ios-ipad-13-landscape"]` for a landscape-only iPad scene. Pre-flight
    only requires the sources the listed formats need: an iPad-only scene needs `source_ipad` and
    no iPhone `source`. Every id must exist in the config's `formats`. A stale file from an earlier
    render in a format the scene no longer lists must be removed by hand.
  - `source.<locale>.<theme>` — project-relative path to the source screen PNG for that
    locale/theme combination. A scene without a source for a configured locale/theme fails
    pre-flight (Edge Cases).
  - `background` / `foreground` — this scene's canvas background and text color (hex), so
    consecutive store screenshots can alternate a project's brand palette instead of repeating one
    color on every screen. Also selects the iPhone bezel color on `ios-6.9`
    (`store-specs.md` "Devices", `IPHONE_COLOR_BY_BG`), unless `ios_color` is set; a `combo` layout
    sets `ios_color` per phone. Unknown backgrounds without `ios_color` fall back to the first
    bezel color in `store-specs.md` (Black).
  - `ios_color` (optional, layout `single`) — iPhone bezel color for this scene, one of the
    `colors` in `store-specs.md` "Devices" (same values as a combo part's `ios_color`). Ignored on
    `play-phone`.
  - `layout` — `"single"` (default, one device) or `"combo"` (two devices, `01-hero` only so far).
    A `single` scene needs `source`/`crop_top_px`; a `combo` scene needs `combo` instead of both.
  - `source.<locale>.<theme>` (layout `single`) — project-relative path to the source screen PNG.
    `<theme>` is normally `light`; a scene can point at `dark` instead (e.g. `07-tasks`, "uses the
    dark source") to render that screen's dark-mode capture. A scene without a source for a
    configured locale/theme fails pre-flight (Edge Cases).
  - `sheen` (optional, boolean, portrait formats) — replaces the default background glow with a diagonal 160deg brand sheen (18% white wash top-left to the background color to 6% black).
  - `native_status_bar` (optional, boolean, `single` scene or combo part, iPhone) — the source already shows a native status bar: no crop, no sampled-color band, no status-bar overlay; the shot sits at the top of the screen.
  - `crop_top_px` (layout `single`) — how many pixels to hide from the top of the source
    screenshot (its own page header), in the device's own native pixel space (the whole device,
    screenshot included, is later scaled down as one unit, so this number is canvas-size
    independent, unlike Round 1's canvas-relative version). `0` when the screenshot needs no
    cropping. The hidden strip is backfilled by the real status-bar overlay, not left blank
    (`store-specs.md` "Devices").
  - `combo` (layout `combo`) — `front`/`back`, each `{ source, crop_top_px, ios_color }`. `source`
    has the same `<locale>.<theme>` shape as a `single` scene's own `source` field. `ios_color` is
    ignored on `play-phone` (Android has no bezel color variants); on Play the same two-device
    composition renders with Pixel frames instead of iPhone frames.
  - `source_ipad.<locale>.<theme>` — required for every scene when `formats` has `ios-ipad-13`;
    same shape as `source`, but pointing at iPad screenshots (the iPhone `source` is never
    stretched onto the iPad canvas). On a `combo` scene it goes on `combo.front` instead: the iPad
    renders only the front part's `source_ipad` as one frameless device (the back part is
    ignored). `source` is then only needed if another format is configured.
  - `source_mac.<locale>.<theme>` — the macOS window capture for format `mac` (same shape as
    `source`; about 2200 px wide, a 1100x688 pt window at 2x, `screencapture -o -l <windowid>`;
    the alpha in the transparent corners is fine, the render flattens it onto the background). A
    scene without `source_mac` is simply not rendered for `mac` (default `formats`); a mac-only
    substitute scene has `source_mac` (on `combo.front` for a combo) but no `source` and no
    `source_ipad`, and no `formats`: it renders for `mac` only, with its own `text` and
    background (put it where you want it via `format_options.mac.scene_order`); a scene with
    an explicit `formats` list naming `mac` but no `source_mac` fails pre-flight. On a `combo`
    scene it goes on `combo.front` (front-only, like `source_ipad`). iOS-only scene fields
    (`crop_top_px`, `ios_color`, `native_status_bar`, `crop_top_px_ipad`) are ignored for `mac`.
  - `ipad_width_pct` / `ipad_top_pct` (optional, scene) — per-scene iPad device width (40-100) and
    top edge (25-60), both in percent (canvas width / height); win over `format_options`. They do not
    apply to `mac`.
  - `crop_top_px_ipad` (optional, scene or `combo.front`) — source pixels to hide from the top of
    the iPad screenshot, default `0` (the iPad source keeps its own status bar). Separate from
    `crop_top_px` because that value is tuned for the iPhone source.
  - `pills` (optional, any layout) — `{ "<locale>": [pill1, pill2] }`, up to two short badges
    below the subline (`08-expenses` only, so far). Absent on every other scene; the template
    renders nothing when absent (Edge Cases).
  - `text.<locale>.headline` — the rendered headline. Required.
  - `text.<locale>.subline` — optional; omitted entirely on the `01-hero` combo scene (headline
    only) and on `play-feature` (`templates/scene.html`'s `isLandscape` branch never renders one).
  - `text.<locale>.reviewed` — `true` only once a human has approved this exact headline/subline
    pair (Gate 1). Renders never happen against `reviewed: false` text in the full-render step
    (Muster/Vollrender still run against it for preview purposes, the validator is what blocks).
  - `text.<locale>.reviewed_hash` — SHA-256 of `headline + subline` at the moment of approval. If
    the current text's hash no longer matches, `reviewed` is treated as `false` regardless of the
    stored boolean (Edge Cases: "Headline nach Freigabe geändert").
- `video.scene_order` / `video.duration_per_scene_s` — Meilenstein B only: the sequence and timing
  `templates/preview.html` reads once it exists.
- `runtime.hyperframes` — exact HyperFrames version this project's video render is pinned to
  (Meilenstein B). The top-level `runtime` object is required: `render.mjs` fails without it, although stills never read
  its values.

`play-feature` is not scene-driven: `bin/render.mjs` always renders it once per locale from
the hero scene (the first scene with a phone source, `scenes[0]` if none has one), reusing that
scene's `background`/`foreground`/`headline` plus the project logo, since Play accepts exactly one Feature Graphic (`store-specs.md`).

## Optional presentation fields (all default off)

- `format_options.<format-id>` (top level) — `{ "edge": true, "headline_scale": 0.85, "width_pct": 92, "top_pct": 30 }`. `edge` draws a
  hairline (12% of the scene foreground) plus a soft shadow around the frameless iPad screenshot;
  `headline_scale` multiplies the headline font size (shrink-to-fit still applies); `width_pct` /
  `top_pct` (iPad formats and `mac`) set the device width (percent of canvas width, 40-100) and top
  edge (percent of canvas height, 25-60; `mac`: 10-60), defaults in `store-specs.md` "Devices".
  `scene_order` (any format) — array of scene ids: those scenes come first, in that order, the
  rest follow in `scenes[]` order; ids the format skips are ignored; every id must exist in
  `scenes[]`, no duplicates (pre-flight). With a `scene_order` the output file id is renumbered to
  `<NN>-<id without its numeric prefix>` (`03-plan` first becomes `01-plan.jpg`, `01-hero`
  becomes `02-hero.jpg`) so a filename sort, which is the upload order, matches. Without it,
  file ids are the scene ids, unchanged. Example: `"format_options": { "mac": { "scene_order":
  ["03-plan", "01-hero"] } }` makes the Mac set lead with `03-plan`.
  `mac` always draws its hairline and shadow, `edge` is ignored there; a `mac` window runs off the
  canvas bottom (only its top corners are rounded).
- `device_dy_pct` (scene) — shifts the single phone device (not the frameless iPad) vertically by this percent of the canvas
  height (negative = up), e.g. to make the bottom crop fall between rows.
- `combo.geometry` (combo scene) — `{ offset_x, offset_y, rotate_front, rotate_back, zone_top_pct, margin_pct }`
  overriding the back phone's offset (device widths/heights), the rotations, the pair's top edge
  (percent of canvas height, default 36) and the side margin the pair is fitted into (percent of
  canvas width, default 5; negative lets the pair run off both sides, larger and cropped).
- `props.<format-id>` (scene) — cut-out PNGs (ingredients, utensils) placed around the device:
  `[{ src, x_pct, y_pct, w_pct, rotate, layer, blur_pct, brightness, saturate, shadow, opacity }]`.
  `src` is project-relative; `x_pct`/`y_pct` are the center (percent of canvas width/height),
  `w_pct` the width (percent of canvas width), `rotate` in degrees. `layer` `"front"` draws above
  the devices, anything else behind. `blur_pct` (percent of canvas width) fakes depth of field,
  `brightness`/`saturate` set exposure, `shadow` scales the two-layer drop shadow (contact plus
  ambient; `0` = none). Pre-flight fails on a missing `src`; the render fails when a prop's
  rotated rectangle comes within 1.5% of the canvas width of a headline or subline line box.
  Cut-outs are trimmed to the object, so the rectangle hugs it. Licensed stock photos must stay
  out of git (gitignore the props folder). Tooling: `bin/props/mask.swift` writes a full-size
  Vision foreground mask per photo, `bin/props/refine.py` keys white-background studio shots
  (white gaps, grey/pale cast shadows, colour unmixing, 1px choke) and exports trimmed PNGs at up
  to 3200 px; a project-side generator (topf-secret: `.store-assets/props.mjs`) writes the
  `props` arrays from real object sizes in cm, so items on one depth plane share scale and blur.

## CLI flags (`bin/render.mjs`)

- `--project <path>`, `--scene <id>`, `--format <id>`, `--locale <code>` — as before (Step 4).
- `--background <hex>` — forces every rendered scene's `background` to this value and `foreground`
  to `#ffffff` for this invocation only (never edits the config file); the iPhone bezel color still
  follows `IPHONE_COLOR_BY_BG`, so this is how a uniform-palette variant strip gets rendered without
  hand-editing every scene. A `combo` scene's `ios_color` per phone is overridden the same way (both
  phones use the derived color instead of their own configured ones).
- `--out <dir>` — writes directly into `<dir>` (project-relative) instead of
  `<output_dir>/<format>/<locale>/`, and skips the `generated/index.html` rewrite
  (a `--out` run is a partial/variant run, not the project's main catalog).
