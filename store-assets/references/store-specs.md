# Store specs

Stand: 2026-10-07. Re-verify against the source URLs below before any full render once this date
is older than 6 months (`SKILL.md` Ablauf, step 4).

## iOS App Store (App Store Connect)

- Format id `ios-6.9`: 1320 x 2868 px, portrait, iPhone 6.9" display class (iPhone 16 Pro Max and
  successors). JPEG or PNG, no alpha channel, sRGB or Display P3.
- Up to 10 screenshots per locale.
- Format id `ios-ipad-13`: 2064 x 2752 px, portrait, iPad 13" display class. Same file rules (JPEG
  or PNG, no alpha, sRGB or Display P3), up to 10 per locale. Apple also accepts 2752 x 2064,
  2048 x 2732 and 2732 x 2048 for 13" displays; the skill renders the first (portrait) size only,
  a project may set another accepted portrait size in its `formats` entry. Device frame: none, the
  screenshot is drawn frameless (see "Devices", `ipad`).
- Format id `ios-ipad-13-landscape` (optional): 2752 x 2064 px, landscape, iPad 13" display class.
  Same file rules as `ios-ipad-13`, counts toward the same up-to-10 limit per locale. Not rendered
  unless the project lists it in `formats`; a scene opts in via its `formats` list
  (`config-schema.md`). Device frame: none (see "Devices", `ipad-landscape`).
- Source (both iOS formats): https://developer.apple.com/help/app-store-connect/reference/screenshot-specifications/
  (verified 2026-10-07).

## Mac App Store (App Store Connect)

- Format id `mac`: 2880 x 1800 px, landscape (16:10), the largest accepted Mac size. JPEG or PNG,
  no alpha channel, sRGB. Up to 10 screenshots per locale. `bin/validate.mjs` fails a config whose
  `mac` size is anything but 2880 x 1800 (`bin/lib.mjs` `LIMITS`). Not rendered unless the project
  lists it in `formats`. Device frame: none, a macOS window capture with hairline and shadow (see
  "Devices", `mac`).
- Source: https://developer.apple.com/help/app-store-connect/reference/screenshot-specifications/
  (Mac section, not re-verified when `mac` was added 2026-11-29; re-check before the first upload).

## Google Play (Play Console)

- Format id `play-phone`: 1440 x 2560 px, portrait phone screenshot. JPEG or 24-bit PNG, no alpha.
- Up to 8 phone screenshots per locale, minimum 2.
- Format id `play-feature`: 1024 x 500 px, Feature Graphic. JPEG or 24-bit PNG, no alpha. Exactly 1
  per locale (Play only accepts one).
- Source: https://support.google.com/googleplay/android-developer/answer/9866151

## App Preview (Meilenstein B, not yet implemented)

- Apple App Preview video: H.264, 15-30 s. Exact target resolution to be confirmed against
  https://developer.apple.com/help/app-store-connect/reference/app-preview-specifications/ before
  Step 10 is implemented (plan Step 10: "vor Umsetzung gegen Apple-Doku prüfen, Wert + Quelle in
  store-specs.md").
- YouTube companion export: 1920 x 1080 px, H.264.

## Devices

`bin/render.mjs` never hardcodes a bezel/status-bar path: it extracts the fenced JSON block below
(the first ` ```json ` fence under this heading) and resolves every `~`-prefixed path against
`os.homedir()`. Real device bezels and real status-bar captures, real machine assets under
`~/.cache/store-assets/` and the Android SDK, not the CSS-drawn frames from the previous round.

```json
{
  "iphone": {
    "bezel_size": { "width": 1470, "height": 3000 },
    "screen_rect": { "x": 75, "y": 66, "width": 1320, "height": 2868 },
    "corner_radius": 190,
    "bezel_path_pattern": "~/.cache/store-assets/bezels/iphone-18-pro-max/iPhone 18 Pro Max - {color} - Portrait.png",
    "colors": ["Black", "Silver", "Glacier", "Burgundy"],
    "screen_over_bezel": true,
    "status_bar_path_pattern": "~/.cache/store-assets/statusbar/ios-27-statusbar-{theme}.png",
    "status_bar_band_height": 186,
    "width_pct": 80
  },
  "android": {
    "bezel_size": { "width": 1408, "height": 2974 },
    "screen_rect": { "x": 60, "y": 61, "width": 1280, "height": 2856 },
    "corner_radius": 109,
    "bezel_path_pattern": "~/Library/Android/sdk/skins/pixel_9_pro/back.webp",
    "mask_path": "~/Library/Android/sdk/skins/pixel_9_pro/mask.webp",
    "screen_over_bezel": false,
    "status_bar_path_pattern": "~/.cache/store-assets/statusbar/android-37-statusbar-{theme}.png",
    "status_bar_band_height": 140,
    "width_pct": 74
  },
  "ipad": {
    "frameless": true,
    "corner_radius_pct": 3.5,
    "width_pct": 80,
    "top_pct": 40,
    "shadow": "0 calc(var(--w) * 0.015) calc(var(--w) * 0.04) rgba(0, 0, 0, 0.3)"
  },
  "ipad-landscape": {
    "frameless": true,
    "corner_radius_pct": 3.5,
    "width_pct": 62,
    "top_pct": 34,
    "shadow": "0 calc(var(--w) * 0.015) calc(var(--w) * 0.04) rgba(0, 0, 0, 0.3)"
  },
  "mac": {
    "frameless": true,
    "window": true,
    "corner_radius_pct": 2.4,
    "width_pct": 76.4,
    "top_pct": 30.4,
    "hairline": "rgba(128, 128, 128, 0.55)",
    "shadow": "0 calc(var(--w) * 0.012) calc(var(--w) * 0.03) rgba(0, 0, 0, 0.55), 0 calc(var(--w) * 0.003) calc(var(--w) * 0.007) rgba(0, 0, 0, 0.4)"
  }
}
```

- `bezel_path_pattern` — `{color}` is substituted with one of `colors` (iPhone only; Android's
  `back.webp` has no color variants). Stack order: `screen_over_bezel: true` (iPhone) paints the
  screen first, the bezel on top (the bezel PNG's screen window is transparent, its Dynamic Island
  is opaque); `false` (Android) paints the bezel first, the screen on top, then `mask_path`'s webp
  (corners + punch-hole) as a final image overlay on top of the screen -- not a CSS mask.
- `screen_rect` — where the screenshot + status-bar overlay sit inside the bezel's own pixel grid;
  `corner_radius` is the screen container's own border-radius (matches the bezel art's screen
  window corners).
- `status_bar_path_pattern` — `{theme}` is `light` or `dark`. `bin/render.mjs` samples the source
  screenshot's own pixel color at `(20, crop_top_px + 4)` (`magick <path> -format
  "%[pixel:p{20,${crop+4}}]" info:`, converting the `srgb()`/`srgba()` string to `rgb()`/`rgba()`),
  computes luminance (`0.2126*r + 0.7152*g + 0.0722*b`, 0-255), and uses the `light` overlay when
  luminance < 0.5 (a dark screenshot needs light-colored status-bar icons). That sampled color also
  fills the status-bar band behind the (transparent) overlay image, and is the screen container's
  own background (visible where `crop_top_px` shifts the screenshot down instead of up). Source
  screenshot placement inside the screen: `top: status_bar_band_height - crop_top_px` (px, can go
  negative when `crop_top_px` exceeds the band height, which clips that much off the screenshot's
  own top instead).
- `width_pct` — the device's width as a percent of the canvas (`ios-6.9`/`play-phone`), the same
  role as Round-1's device-width constants, now per-device-kind here instead of in `scene.html`.
- iPhone bezel color by scene background (`bin/render.mjs`'s `IPHONE_COLOR_BY_BG`, a skill-level
  rule): `#04081f` (navy) -> Silver, `#f7f7f7` (light) -> Black, `#f7f2ea` -> Black, `#e0452f`
  (brand) -> Glacier. Any other background falls back to the first entry of `colors` above
  (Black). A `single` scene's own `ios_color` field overrides the lookup; a combo layout
  (`config-schema.md` "layout: combo") overrides it per phone via each part's `ios_color`. Android has no color variants (one `back.webp`).

- `ipad` (`ios-ipad-13`) — `frameless: true`: no bezel PNG, no status-bar overlay, no mask, no
  asset cache needed (`bin/render.mjs` pre-flight skips the asset checks for it). The source
  screenshot is drawn as a rounded rectangle: `corner_radius_pct` is the corner radius as a percent
  of the device width, `width_pct` the device width as a percent of the canvas, `shadow` a CSS
  `box-shadow` value (may use `var(--w)`, the canvas width). `top_pct` is the device's top edge in
  percent of the canvas height. Default portrait grid is the same as `ios-6.9` (40%, runs off the
  bottom). Both `width_pct` and `top_pct` can be overridden per project and per scene (see
  "iPad overrides" below). The iPad source keeps its own status bar (capture it with
  `xcrun simctl status_bar <udid> override`, as for iPhone sources); `crop_top_px_ipad` (default
  0) can hide a top strip. iPad sources come from the scene's `source_ipad`, never the iPhone
  `source`.

- `ipad-landscape` (`ios-ipad-13-landscape`) — same frameless device with landscape defaults:
  `width_pct` 62 and `top_pct` 34 keep the whole landscape screenshot inside the canvas below the
  text zone (0-30%). Headline and subline size off `height * 0.75` instead of the canvas width
  (the portrait-equivalent width), so the text zone stays the same size as on portrait iPad.

- `mac` (`mac`) — a macOS window capture on the brand background, no device frame. Frameless like
  the iPad, plus `window: true`: a 1 px `hairline` ring (mid-gray, readable on `#1C1917` and on
  `#E7E5E4`) around the window and a stronger two-layer `shadow` than the iPad's, so the edge
  stays visible on both. `width_pct` 76.4 puts a 2200 px wide capture (1100 x 688 pt window at 2x)
  at 1:1 on the 2880 px canvas; `top_pct` 30.4 starts it below a compact text zone (4%-21.4% of the
  height, text bottom-aligned, headline/subline sized off `height * 0.6`), centring the text
  between the canvas top and the window (equal space above the headline and below the subline,
  about 9.2% of the canvas height each, close to the iPad's 10.4% text-to-device gap). The window runs off the canvas bottom like the phone and iPad devices, so only its
  top-left and top-right corners (and the hairline/shadow on the top and sides) are visible; it
  is never scaled down.
  `corner_radius_pct` 2.4 matches the macOS window corner (the capture's transparent corners show
  the background). Source from the scene's `source_mac`. Capture the window with
  `screencapture -o -l <windowid> out.png` (`-o`: no system shadow; the capture still carries
  alpha in the corners). Alpha is flattened by the render itself: the capture is composited onto
  the opaque background in the browser and the JPEG output has no alpha channel.

### iPad overrides

Defaults above apply to every project that sets nothing, so existing output is unchanged. A
project's `.store-assets/store-assets.json` may override them (ranges are checked in pre-flight,
out of range fails before any render):

- `format_options.<ios-ipad-13 | ios-ipad-13-landscape>.width_pct` — device width in percent of
  the canvas, 40 to 100.
- `format_options.<...>.top_pct` — device top edge in percent of the canvas height, 25 to 60
  (the text zone ends at 30%, going below 30 trades headline room for device size).
- Per scene `ipad_width_pct` / `ipad_top_pct` — same meaning and ranges, win over `format_options`
  for that scene on either iPad format.

### Asset provenance (rebuilding on another machine)

None of this is downloaded or generated by the skill itself; it is prepared once per machine.

- **iPhone bezels**: Apple's own bezel DMG,
  https://devimages-cdn.apple.com/design/resources/download/Bezel-iPhone-18.dmg -- mount it, and
  accept the license in Finder (a GUI step, not scriptable), then copy the four
  `iPhone 18 Pro Max - <color> - Portrait.png` files into
  `~/.cache/store-assets/bezels/iphone-18-pro-max/`.
- **iOS status bar**: `xcrun simctl status_bar <udid> override ...` on an iPhone 18 Pro Max
  simulator, iOS 27, locale `en_US` (matches the `9:41` App-Store-marketing convention), then a
  screenshot of the empty status bar area cropped to `1320x200` per theme (light/dark), saved as
  `~/.cache/store-assets/statusbar/ios-27-statusbar-{light,dark}.png`.
- **Android status bar**: a Pixel 9 Pro AVD, SystemUI demo mode
  (`adb shell am broadcast -a com.android.systemui.demo -e command enter` then `... -e command
  network -e mobile false` to hide the mobile signal/data icons per the mock, so the bar shows only
  clock + wifi + battery), booted with `-gpu host` (headless/software rendering shows no status bar
  at all), cropped to `1280x140` per theme, saved as
  `~/.cache/store-assets/statusbar/android-37-statusbar-{light,dark}.png`.
- **Android bezel**: ships with the SDK, `~/Library/Android/sdk/skins/pixel_9_pro/{back,mask}.webp`
  (installed by the Pixel 9 Pro system image / AVD skin, nothing to rebuild).

## Pinned tool versions

- HyperFrames (video, Meilenstein B only): `0.8.72` (`video-generator/node_modules/hyperframes/package.json`,
  confirmed 2026-09-27). Always invoke as `npx -y hyperframes@0.8.72 ...` (or the project's own
  config value under `runtime.hyperframes`, never a floating `npx hyperframes`).
- Playwright fallback pin (only when the target project has no own `playwright`/`@playwright/test`
  dependency): `1.63.0`, matching the pattern already used by `screens/templates/render-marketing.mjs`
  and `events`' own `package.json` (`playwright: ^1.63.0`).
