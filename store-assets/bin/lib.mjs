// Shared helpers for render.mjs and validate.mjs.
import { createHash } from 'node:crypto';
import path from 'node:path';

// SHA-256 of headline+subline, the `reviewed_hash` contract in
// references/config-schema.md ("Headline nach Freigabe geändert").
export function reviewedHash(headline, subline) {
  return createHash('sha256').update(headline + subline).digest('hex');
}

// Minimal `--key value` CLI parser shared by both bin scripts.
export function parseArgs(argv) {
  const out = {};
  for (let i = 0; i < argv.length; i++) {
    if (argv[i].startsWith('--')) {
      out[argv[i].slice(2)] = argv[i + 1];
      i++;
    }
  }
  return out;
}

// CSS `format()` hint for an @font-face src, derived from the font file's
// extension (scene.html must not hardcode one).
const FONT_FORMATS = { woff2: 'woff2', woff: 'woff', ttf: 'truetype', otf: 'opentype' };
export function fontFormat(fontPath) {
  const ext = fontPath.split('.').pop().toLowerCase();
  const format = FONT_FORMATS[ext];
  if (!format) throw new Error(`unsupported font extension ".${ext}" (use woff2, woff, ttf or otf): ${fontPath}`);
  return format;
}

// iPhone bezel color: explicit color (scene/part `ios_color` or a variant
// override) wins, then the background lookup, then the first color listed in
// store-specs.md "Devices" (never undefined).
export function pickIphoneColor({ explicit, background, byBackground, validColors }) {
  return explicit || byBackground[String(background).toLowerCase()] || validColors[0];
}

// Project-relative output root for rendered stills; `output_dir` in the
// config overrides the default.
export const DEFAULT_OUTPUT_DIR = 'native/store-assets/generated';
export function outputRoot(projectRoot, config) {
  return path.join(projectRoot, config.output_dir || DEFAULT_OUTPUT_DIR);
}

// Frameless formats show the source screenshot itself (no bezel). Each reads
// its own source field from the scene (or from `combo.front` of a combo
// scene, which renders front-only); `cropKey` is the optional top-crop field
// (null: never cropped, a macOS window capture has no status bar to hide).
export const FRAMELESS_FORMATS = {
  'ios-ipad-13': { sourceKey: 'source_ipad', cropKey: 'crop_top_px_ipad' },
  'ios-ipad-13-landscape': { sourceKey: 'source_ipad', cropKey: 'crop_top_px_ipad' },
  mac: { sourceKey: 'source_mac', cropKey: null },
};

// Scene field that carries the source PNGs for a format.
export function sourceKeyFor(formatId) {
  return FRAMELESS_FORMATS[formatId]?.sourceKey ?? 'source';
}

// The part that supplies a frameless source: the scene itself, or a `combo`
// scene's front part (frameless formats render only that one device).
export function framelessPart(scene) {
  return scene.layout === 'combo' ? scene.combo.front : scene;
}

// Whether a scene carries a phone source (`source`), for `single` and `combo`.
export function hasPhoneSource(scene) {
  return scene.layout === 'combo' ? Boolean(framelessPart(scene).source || scene.combo.back?.source) : Boolean(scene.source);
}

// Width/top overrides for a frameless device. The scene's `ipad_*_pct` keys
// are iPad-only (they beat `format_options`); `mac` reads `format_options` only.
export function framelessOverrides(config, format, scene) {
  const opts = config.format_options?.[format.id] ?? {};
  const isIpad = sourceKeyFor(format.id) === 'source_ipad';
  return {
    widthPct: (isIpad ? scene.ipad_width_pct : undefined) ?? opts.width_pct,
    topPct: (isIpad ? scene.ipad_top_pct : undefined) ?? opts.top_pct,
  };
}

// Format ids a scene renders in: its own `formats` list, else every
// configured format, except `mac`, which a scene joins only when it has a
// `source_mac` (a scene without one is simply skipped for mac). A mac-only
// substitute scene (`source_mac` but no phone `source` and no `source_ipad`)
// renders for `mac` alone.
export function sceneFormats(scene, config) {
  if (scene.formats !== undefined) return scene.formats;
  const part = framelessPart(scene);
  const hasMacSource = Boolean(part.source_mac);
  if (hasMacSource && !hasPhoneSource(scene) && !part.source_ipad) return ['mac'].filter((id) => id in config.formats);
  return Object.keys(config.formats).filter((id) => id !== 'mac' || hasMacSource);
}

// Scenes rendered for one format, in output order, with their output file id.
// `format_options.<format>.scene_order` (scene ids) lists scenes first, in
// that order; the rest follow in config order; ids the format skips are
// ignored. With an order, the file id is renumbered (`<NN>-<id without its own
// numeric prefix>`) so a filename sort matches the order.
export function formatScenes(config, formatId) {
  const eligible = config.scenes.filter((scene) => sceneFormats(scene, config).includes(formatId));
  const order = config.format_options?.[formatId]?.scene_order;
  if (!order) return eligible.map((scene) => ({ scene, fileId: scene.id }));
  const listed = order.map((id) => eligible.find((s) => s.id === id)).filter(Boolean);
  const ordered = [...listed, ...eligible.filter((s) => !listed.includes(s))];
  return ordered.map((scene, i) => ({
    scene,
    fileId: `${String(i + 1).padStart(2, '0')}-${scene.id.replace(/^\d+-/, '')}`,
  }));
}

// Per-format limits: store image cap, plus the exact store size where the
// store accepts only one (Mac App Store: 2880x1800 is the one we ship).
export const LIMITS = {
  'ios-6.9': { maxCount: 10 },
  'ios-ipad-13': { maxCount: 10 },
  'ios-ipad-13-landscape': { maxCount: 10 },
  mac: { maxCount: 10, size: { width: 2880, height: 1800 } },
  'play-phone': { maxCount: 8 },
  'play-feature': { maxCount: 1 },
};

// Problem string when a configured format's size differs from the store's
// exact size for that format, else null.
export function formatSizeProblem(formatId, format) {
  const size = LIMITS[formatId]?.size;
  if (!size || (format.width === size.width && format.height === size.height)) return null;
  return `${formatId}: configured ${format.width}x${format.height}, store requires ${size.width}x${size.height}`;
}
