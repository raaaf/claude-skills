#!/usr/bin/env node
// Renders store stills from a project's `.store-assets/store-assets.json` +
// `templates/scene.html`, using real device bezels + real status-bar
// capture overlays (references/store-specs.md "Devices"). Pre-flight
// validates the config and every source/asset file before any render
// happens (SKILL.md Ablauf, step 4 / Edge Cases).
//
// Usage:
//   node bin/render.mjs --project <path> [--scene <id>] [--format <id>] [--locale <code>]
//                        [--background <hex>] [--out <dir>]
//
// Without --scene/--format/--locale, renders every scene x locale x format
// combination in the config. `play-feature` is not per-scene: it always
// renders once per locale from the config's first scene (the app's hero
// identity), regardless of --scene. `--background`/`--out`: see
// references/config-schema.md "CLI flags".

import { existsSync, mkdirSync, readFileSync, unlinkSync, readdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { execFileSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { reviewedHash, parseArgs, fontFormat, pickIphoneColor, outputRoot, FRAMELESS_FORMATS, sourceKeyFor, framelessPart, framelessOverrides, hasPhoneSource, sceneFormats, formatScenes } from './lib.mjs';

const SKILL_DIR = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..');
const STORE_SPECS_PATH = path.join(SKILL_DIR, 'references', 'store-specs.md');

// Device choice follows the store format, never the scene: ios-6.9 always
// shows an iPhone screen, play-phone always an Android screen, play-feature
// never shows a device at all (scene.html's own `format === 'play-feature'`
// branch drops it). ios-ipad-13 shows a frameless iPad screenshot (the
// "ipad" Devices entry has `frameless: true`: no bezel, no status-bar
// overlay, rounded corners + shadow instead).
// ios-ipad-13-landscape is the optional landscape iPad format: same frameless
// device, its own Devices entry ("ipad-landscape") with landscape defaults.
// mac (2880x1800) shows a frameless macOS window capture (`source_mac`): no
// device frame, 1 px hairline + strong shadow ("mac" Devices entry).
const DEVICE_BY_FORMAT = {
  'ios-6.9': 'iphone',
  'play-phone': 'android',
  'ios-ipad-13': 'ipad',
  'ios-ipad-13-landscape': 'ipad-landscape',
  mac: 'mac',
};
// Formats with the optional `width_pct` / `top_pct` device overrides.
const IPAD_FORMATS = Object.keys(FRAMELESS_FORMATS);

// Ranges for the optional iPad overrides (`format_options.<id>.width_pct` /
// `top_pct`, scene `ipad_width_pct` / `ipad_top_pct`).
const IPAD_WIDTH_PCT_RANGE = [40, 100];
const IPAD_TOP_PCT_RANGE = [25, 60];
const MAC_TOP_PCT_RANGE = [10, 60]; // the mac window starts higher: its text zone is compact

// iPhone bezel color by scene background (store-specs.md "Devices"), a
// skill-level rule. A scene's own `ios_color` (single scene) or a combo
// part's `ios_color` overrides this, except under --background (variant
// renders want one uniform color across the whole strip). Backgrounds not
// listed here fall back to the first color in store-specs.md "Devices".
const IPHONE_COLOR_BY_BG = { '#04081f': 'Silver', '#f7f7f7': 'Black', '#f7f2ea': 'Black', '#e0452f': 'Glacier' };

function fail(message) {
  console.error(`FAIL: ${message}`);
  process.exit(1);
}

function resolveHome(p) {
  return p.startsWith('~') ? path.join(os.homedir(), p.slice(1)) : p;
}

function absFileUrl(absPath) {
  return pathToFileURL(path.resolve(absPath)).href;
}

function projectFileUrl(projectRoot, relPath) {
  return absFileUrl(path.join(projectRoot, relPath));
}

// Extracts the devices spec from references/store-specs.md's "## Devices"
// section (the first ```json fence under that heading) instead of
// hardcoding bezel/status-bar paths in this script (SKILL.md Conventions:
// no brand/machine values in the skill).
function loadDevicesSpec() {
  const text = readFileSync(STORE_SPECS_PATH, 'utf-8');
  const section = text.split(/^## Devices$/m)[1];
  if (!section) fail(`store-specs.md has no "## Devices" section`);
  const match = section.match(/```json\n([\s\S]*?)\n```/);
  if (!match) fail(`store-specs.md's "## Devices" section has no fenced json block`);
  return JSON.parse(match[1]);
}

function devicePaths(devicesSpec, deviceKind, { color, theme }) {
  const spec = devicesSpec[deviceKind];
  const bezelPath = resolveHome(
    color ? spec.bezel_path_pattern.replace('{color}', color) : spec.bezel_path_pattern
  );
  const statusBarPath = resolveHome(spec.status_bar_path_pattern.replace('{theme}', theme));
  const maskPath = spec.mask_path ? resolveHome(spec.mask_path) : null;
  return { bezelPath, statusBarPath, maskPath };
}

function sampleTopColor(pngPath, cropTopPx) {
  const y = cropTopPx + 4;
  const raw = execFileSync('magick', [pngPath, '-format', `%[pixel:p{20,${y}}]`, 'info:'], {
    encoding: 'utf-8',
  });
  return raw.replace(/srgba/g, 'rgba').replace(/srgb/g, 'rgb').trim();
}

function luminance(colorStr) {
  const [r, g, b] = (colorStr.match(/[\d.]+/g) || [0, 0, 0]).map(Number);
  return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
}

function loadConfig(projectRoot) {
  const configPath = path.join(projectRoot, '.store-assets', 'store-assets.json');
  if (!existsSync(configPath)) fail(`config not found: ${configPath}`);
  let config;
  try {
    config = JSON.parse(readFileSync(configPath, 'utf-8'));
  } catch (err) {
    fail(`config is not valid JSON: ${err.message}`);
  }
  for (const key of ['brand', 'locales', 'formats', 'scenes', 'runtime']) {
    if (!(key in config)) fail(`config missing required top-level field: ${key}`);
  }
  return config;
}

function scenePartSources(scene, sourceKey = 'source') {
  // Every (locale, theme, path) a scene references, whether a `single`
  // scene's own `source` or a `combo` scene's `front`/`back` sources.
  // Another `sourceKey` (`source_ipad`, `source_mac`): that frameless map
  // of the scene (or of a combo's front part) instead.
  const sourceMaps = sourceKey !== 'source'
    ? [framelessPart(scene)[sourceKey]]
    : scene.layout === 'combo' ? [scene.combo.front.source, scene.combo.back.source] : [scene.source];
  const entries = [];
  for (const sourceMap of sourceMaps) {
    for (const [locale, byTheme] of Object.entries(sourceMap || {})) {
      for (const [theme, relPath] of Object.entries(byTheme)) entries.push({ locale, theme, relPath });
    }
  }
  return entries;
}

function preflight(projectRoot, config, devicesSpec) {
  const problems = [];
  const missingSources = [];

  for (const font of [config.brand.headline_font, config.brand.subline_font]) {
    const fontPath = path.join(projectRoot, font.path);
    if (!existsSync(fontPath)) problems.push(`font not found: ${font.path}`);
  }
  for (const scene of config.scenes) {
    for (const [fmt, list] of Object.entries(scene.props || {})) {
      if (!Array.isArray(list)) { problems.push(`props.${fmt} is not an array (${scene.id})`); continue; }
      for (const p of list) {
        if (typeof p?.src !== 'string') problems.push(`prop without src in props.${fmt} (${scene.id})`);
        else if (!existsSync(path.join(projectRoot, p.src))) problems.push(`prop not found: ${p.src} (${scene.id})`);
      }
    }
  }
  if (config.brand.logo) {
    const logoPath = path.join(projectRoot, config.brand.logo);
    if (!existsSync(logoPath)) problems.push(`logo not found: ${config.brand.logo}`);
  }

  const checkRange = (label, value, [min, max]) => {
    if (typeof value !== 'number' || !Number.isFinite(value) || value < min || value > max) {
      problems.push(`${label} must be a number between ${min} and ${max}, got ${JSON.stringify(value)}`);
    }
  };
  for (const [formatId, opts] of Object.entries(config.format_options ?? {})) {
    for (const [key, range] of [['width_pct', IPAD_WIDTH_PCT_RANGE], ['top_pct', formatId === 'mac' ? MAC_TOP_PCT_RANGE : IPAD_TOP_PCT_RANGE]]) {
      if (!(key in (opts ?? {}))) continue;
      if (!IPAD_FORMATS.includes(formatId)) problems.push(`format_options.${formatId}.${key} only applies to frameless formats (iPad, mac)`);
      else checkRange(`format_options.${formatId}.${key}`, opts[key], range);
    }
  }
  for (const [formatId, opts] of Object.entries(config.format_options ?? {})) {
    if (opts?.scene_order === undefined) continue;
    const ids = config.scenes.map((s) => s.id);
    const order = opts.scene_order;
    if (!Array.isArray(order) || order.some((id) => !ids.includes(id)) || new Set(order).size !== order.length) {
      problems.push(`format_options.${formatId}.scene_order must be an array of distinct scene ids from scenes[]`);
    }
  }
  for (const scene of config.scenes) {
    for (const [key, range] of [['ipad_width_pct', IPAD_WIDTH_PCT_RANGE], ['ipad_top_pct', IPAD_TOP_PCT_RANGE]]) {
      if (key in scene) checkRange(`${scene.id}.${key}`, scene[key], range);
    }
    if (scene.formats !== undefined) {
      if (!Array.isArray(scene.formats) || scene.formats.length === 0) {
        problems.push(`${scene.id}.formats must be a non-empty array of format ids`);
      } else {
        for (const id of scene.formats) {
          if (!(id in config.formats)) problems.push(`${scene.id}.formats lists "${id}", which is not in the config's formats`);
        }
      }
    }
  }
  if (problems.length) {
    for (const p of problems) console.error(`FAIL: ${p}`);
    process.exit(1);
  }

  // Phone sources are needed by every format except the frameless ones, which
  // read `source_ipad` / `source_mac` instead. Checked per scene: a scene
  // limited to some formats (scene `formats`) needs only those sources.
  for (const label of ['source', 'source_ipad', 'source_mac']) {
    for (const scene of config.scenes) {
      const wanted = sceneFormats(scene, config).filter((id) => id in config.formats && sourceKeyFor(id) === label);
      if (wanted.length === 0) continue;
      const parts = scenePartSources(scene, label);
      for (const locale of config.locales) {
        const forLocale = parts.filter((p) => p.locale === locale);
        if (forLocale.length === 0) {
          missingSources.push(`${scene.id} ${locale} (no ${label} entry)`);
          continue;
        }
        for (const { theme, relPath } of forLocale) {
          const abs = path.join(projectRoot, relPath);
          if (!existsSync(abs)) missingSources.push(`${scene.id} ${locale}/${theme}: ${relPath}`);
        }
      }
    }
  }
  for (const missing of missingSources) problems.push(`MISSING_SOURCE ${missing}`);

  const usedDeviceKinds = new Set(
    Object.entries(DEVICE_BY_FORMAT)
      .filter(([formatId]) => formatId in config.formats)
      .map(([, deviceKind]) => deviceKind)
  );
  for (const deviceKind of usedDeviceKinds) {
    const spec = devicesSpec[deviceKind];
    if (!spec) {
      problems.push(`devices spec missing entry for "${deviceKind}"`);
      continue;
    }
    if (spec.frameless) continue; // no bezel/status-bar/mask assets
    const colors = spec.colors || [null];
    for (const color of colors) {
      const bezelPath = resolveHome(color ? spec.bezel_path_pattern.replace('{color}', color) : spec.bezel_path_pattern);
      if (!existsSync(bezelPath)) problems.push(`bezel asset not found: ${bezelPath}`);
    }
    for (const theme of ['light', 'dark']) {
      const statusBarPath = resolveHome(spec.status_bar_path_pattern.replace('{theme}', theme));
      if (!existsSync(statusBarPath)) problems.push(`status-bar asset not found: ${statusBarPath}`);
    }
    if (spec.mask_path && !existsSync(resolveHome(spec.mask_path))) {
      problems.push(`mask asset not found: ${resolveHome(spec.mask_path)}`);
    }
  }

  for (const scene of config.scenes) {
    for (const locale of config.locales) {
      const text = scene.text?.[locale];
      if (!text) continue;
      const currentHash = reviewedHash(text.headline, text.subline);
      const effectivelyReviewed = text.reviewed === true && text.reviewed_hash === currentHash;
      if (!effectivelyReviewed) {
        console.error(`INFO: ${scene.id} ${locale} not reviewed (reviewed=${text.reviewed}, hash ${text.reviewed_hash === currentHash ? 'matches' : 'mismatch'})`);
      }
    }
  }

  if (problems.length) {
    for (const p of problems) console.error(`FAIL: ${p}`);
    process.exit(1);
  }
}

const PLAYWRIGHT_PIN = '1.63.0'; // references/store-specs.md "Pinned tool versions"
const CACHE_ROOT = path.join(os.homedir(), '.cache', 'store-assets');

// Project's own playwright wins. Otherwise the pinned version is installed
// once into a private prefix under ~/.cache/store-assets/npm (never the
// project's or the skill's node_modules) and its Chromium into
// ~/.cache/store-assets/browsers, only when not already cached.
async function resolvePlaywright(projectRoot) {
  const projectPkg = path.join(projectRoot, 'node_modules', 'playwright');
  if (existsSync(projectPkg)) return import(pathToFileURL(path.join(projectPkg, 'index.mjs')).href);
  const testPkg = path.join(projectRoot, 'node_modules', '@playwright/test');
  if (existsSync(testPkg)) return import(pathToFileURL(path.join(testPkg, 'index.mjs')).href);

  const prefix = path.join(CACHE_ROOT, 'npm');
  const pkgDir = path.join(prefix, 'node_modules', 'playwright');
  mkdirSync(prefix, { recursive: true });
  if (!existsSync(pkgDir)) {
    console.error(`INFO: installing playwright@${PLAYWRIGHT_PIN} into ${prefix}`);
    execFileSync('npm', ['install', '--prefix', prefix, '--no-save', '--no-audit', '--no-fund', `playwright@${PLAYWRIGHT_PIN}`], { stdio: 'inherit' });
  }
  const browsersPath = path.join(CACHE_ROOT, 'browsers');
  process.env.PLAYWRIGHT_BROWSERS_PATH = browsersPath;
  const hasChromium = existsSync(browsersPath) && readdirSync(browsersPath).some((d) => d.startsWith('chromium'));
  if (!hasChromium) {
    console.error(`INFO: installing chromium into ${browsersPath}`);
    execFileSync('node', [path.join(pkgDir, 'cli.js'), 'install', 'chromium'], { stdio: 'inherit', env: process.env });
  }
  return import(pathToFileURL(path.join(pkgDir, 'index.mjs')).href);
}

function buildPhoneSpec({ projectRoot, devicesSpec, deviceKind, part, locale, iosColor }) {
  const byTheme = part.source[locale];
  const theme = byTheme.light ? 'light' : Object.keys(byTheme)[0];
  const screenPath = path.join(projectRoot, byTheme[theme]);
  const native = !!part.native_status_bar;
  const cropTopPx = native ? 0 : part.crop_top_px ?? 0;
  const topColor = native ? '' : sampleTopColor(screenPath, cropTopPx);
  const barTheme = luminance(topColor) < 0.5 ? 'light' : 'dark';
  const { bezelPath, statusBarPath, maskPath } = devicePaths(devicesSpec, deviceKind, {
    color: deviceKind === 'iphone' ? iosColor : undefined,
    theme: native ? 'light' : barTheme,
  });
  return {
    screenSrc: absFileUrl(screenPath),
    cropTopPx,
    topColor,
    native,
    bezelSrc: absFileUrl(bezelPath),
    statusBarSrc: native ? '' : absFileUrl(statusBarPath),
    maskSrc: maskPath ? absFileUrl(maskPath) : '',
  };
}

// Frameless device (no bezel): the source screenshot itself, cropped by the
// format's optional crop field (`crop_top_px_ipad`; none for mac), no
// status-bar overlay or sampled color.
function buildFramelessSpec({ projectRoot, part, locale, formatId }) {
  const { sourceKey, cropKey } = FRAMELESS_FORMATS[formatId];
  const byTheme = part[sourceKey][locale];
  const theme = byTheme.light ? 'light' : Object.keys(byTheme)[0];
  return {
    screenSrc: absFileUrl(path.join(projectRoot, byTheme[theme])),
    cropTopPx: cropKey ? part[cropKey] ?? 0 : 0,
  };
}

// `overrides`: { widthPct, topPct } for a frameless device (config
// `format_options` / scene `ipad_*_pct`), falling back to the Devices entry.
function deviceSpecParam(devicesSpec, deviceKind, overrides = {}) {
  const spec = devicesSpec[deviceKind];
  if (spec.frameless) {
    return JSON.stringify({
      frameless: true,
      widthPct: overrides.widthPct ?? spec.width_pct,
      topPct: overrides.topPct ?? spec.top_pct ?? 40,
      cornerRadiusPct: spec.corner_radius_pct,
      shadow: spec.shadow,
      // mac window look (absent for iPad): hairline color, top-only rounded corners.
      ...(spec.window && { window: true, hairline: spec.hairline }),
    });
  }
  return JSON.stringify({
    w: spec.bezel_size.width,
    h: spec.bezel_size.height,
    sx: spec.screen_rect.x,
    sy: spec.screen_rect.y,
    sw: spec.screen_rect.width,
    sh: spec.screen_rect.height,
    r: spec.corner_radius,
    sb: spec.status_bar_band_height,
    widthPct: spec.width_pct,
    screenOverBezel: !!spec.screen_over_bezel,
  });
}

function baseParams(projectRoot, config, format, scene, locale) {
  const text = scene.text[locale];
  if (!text) fail(`scene ${scene.id} has no text for locale ${locale}`);
  const params = {
    format: format.id,
    width: String(format.width),
    height: String(format.height),
    bg: scene.background,
    fg: scene.foreground,
    headlineFont: projectFileUrl(projectRoot, config.brand.headline_font.path),
    headlineFamily: config.brand.headline_font.family,
    headlineFormat: fontFormat(config.brand.headline_font.path),
    sublineFont: projectFileUrl(projectRoot, config.brand.subline_font.path),
    sublineFamily: config.brand.subline_font.family,
    sublineFormat: fontFormat(config.brand.subline_font.path),
    headline: text.headline,
    subline: text.subline || '',
    logoSrc: projectFileUrl(projectRoot, config.brand.logo),
    pillAccent: config.brand.pill_accent ?? '',
    // Data URL, not file://: Chromium blocks CSS mask-image from file:// (CORS-mode fetch).
    iconSrc: scene.icon
      ? `data:image/svg+xml;base64,${readFileSync(path.join(projectRoot, scene.icon)).toString('base64')}`
      : '',
  };
  if (scene.sheen) params.sheen = '1';
  // Optional, default off: `format_options.<format-id>` = { edge: bool, headline_scale: number }
  // and per-scene `device_dy_pct` (shifts the device vertically, % of canvas height).
  const fmtOpts = config.format_options?.[format.id];
  if (fmtOpts?.edge) params.edge = '1';
  if (fmtOpts?.headline_scale) params.headlineScale = String(fmtOpts.headline_scale);
  if (scene.device_dy_pct) params.deviceDy = String(scene.device_dy_pct);
  if (scene.layout === 'combo' && scene.combo.geometry) params.comboGeometry = JSON.stringify(scene.combo.geometry);
  const props = scene.props?.[format.id];
  if (props) params.props = JSON.stringify(props.map((p) => ({ ...p, src: projectFileUrl(projectRoot, p.src) })));
  if (scene.pills?.[locale]) {
    params.pill1 = scene.pills[locale][0] || '';
    params.pill2 = scene.pills[locale][1] || '';
  }
  return params;
}

async function shootScene(sceneUrl, format, outDir, fileId, chromium) {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: format.width, height: format.height } });
  await page.goto(sceneUrl);
  await page.waitForFunction(() => document.body.dataset.ready !== undefined, { timeout: 15000 });
  const ready = await page.evaluate(() => document.body.dataset.ready);
  if (ready !== 'true') {
    await browser.close();
    fail(`font failed to load for ${fileId}: document.fonts.check returned false`);
  }
  // Every bezel/status-bar/screenshot/mask image must be fully decoded
  // before capture; scene.html's readiness flag only covers fonts + the
  // headline shrink-to-fit.
  await page.evaluate(() =>
    Promise.all(
      Array.from(document.images)
        .filter((img) => !img.complete)
        .map((img) => new Promise((resolve) => {
          img.addEventListener('load', resolve, { once: true });
          img.addEventListener('error', resolve, { once: true });
        }))
    )
  );

  // Props must never touch the headline, subline or pills: test the rotated prop
  // rectangle (cut-outs are trimmed, so it hugs the object) against every
  // text line box and pill box (separating-axis test), inflated by a margin of 1.5% of the canvas width.
  const textHits = await page.evaluate(() => {
    const W = window.innerWidth;
    const m = 0.015 * W;
    const lines = [];
    for (const id of ['headline', 'subline']) {
      const el = document.getElementById(id);
      if (!el || !el.textContent.trim()) continue;
      const range = document.createRange();
      range.selectNodeContents(el);
      for (const r of range.getClientRects()) {
        if (r.width && r.height) lines.push({ l: r.left - m, r: r.right + m, t: r.top - m, b: r.bottom + m });
      }
    }
    for (const pill of document.querySelectorAll('#pills > *')) {
      const r = pill.getBoundingClientRect();
      if (r.width && r.height) lines.push({ l: r.left - m, r: r.right + m, t: r.top - m, b: r.bottom + m });
    }
    const hits = [];
    for (const img of document.querySelectorAll('.props img')) {
      const w = img.offsetWidth, h = img.offsetHeight;
      const cx = img.offsetLeft, cy = img.offsetTop; // translate(-50%,-50%) puts the center here
      const a = (parseFloat((img.style.transform.match(/rotate\((-?[\d.]+)deg\)/) || [])[1]) || 0) * Math.PI / 180;
      // Separating-axis test: rotated prop rectangle vs axis-aligned line box.
      const c = Math.cos(a), s = Math.sin(a);
      const corners = [[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([kx, ky]) => {
        const x = kx * w / 2, y = ky * h / 2;
        return [cx + x * c - y * s, cy + x * s + y * c];
      });
      const overlaps = (L) => {
        const box = [[L.l, L.t], [L.r, L.t], [L.r, L.b], [L.l, L.b]];
        for (const [ax, ay] of [[1, 0], [0, 1], [c, s], [-s, c]]) {
          const p1 = corners.map(([x, y]) => x * ax + y * ay), p2 = box.map(([x, y]) => x * ax + y * ay);
          if (Math.max(...p1) < Math.min(...p2) || Math.max(...p2) < Math.min(...p1)) return false;
        }
        return true;
      };
      if (lines.some(overlaps)) hits.push(img.src.split('/').pop());
    }
    return hits;
  });
  if (textHits.length) {
    await browser.close();
    fail(`props overlap the text in ${fileId}: ${textHits.join(', ')}`);
  }

  mkdirSync(outDir, { recursive: true });
  const pngPath = path.join(outDir, `${fileId}.png`);
  const jpgPath = path.join(outDir, `${fileId}.jpg`);
  await page.screenshot({ path: pngPath });
  await browser.close();

  execFileSync('sips', [
    '-s', 'format', 'jpeg',
    '-s', 'formatOptions', '95',
    '-m', '/System/Library/ColorSync/Profiles/sRGB Profile.icc',
    pngPath,
    '--out', jpgPath,
  ], { stdio: 'inherit' });
  unlinkSync(pngPath);

  return jpgPath;
}

function sceneUrlFor(params) {
  return pathToFileURL(path.join(SKILL_DIR, 'templates', 'scene.html')).href + '?' + new URLSearchParams(params).toString();
}

async function renderOne({ projectRoot, config, devicesSpec, scene, format, locale, backgroundOverride }) {
  const deviceKind = DEVICE_BY_FORMAT[format.id];
  const background = backgroundOverride ?? scene.background;
  const foreground = backgroundOverride ? '#ffffff' : scene.foreground;
  const effectiveScene = { ...scene, background, foreground };

  const frameless = !!devicesSpec[deviceKind].frameless;
  // Frameless (iPad, mac) renders one device: a combo scene shows its front part only.
  const params = { ...baseParams(projectRoot, config, format, effectiveScene, locale), layout: frameless ? 'single' : scene.layout || 'single', device: deviceKind };
  params.deviceSpec = deviceSpecParam(devicesSpec, deviceKind, framelessOverrides(config, format, scene));

  if (frameless) {
    const shot = buildFramelessSpec({ projectRoot, part: framelessPart(scene), locale, formatId: format.id });
    Object.assign(params, { screenSrc: shot.screenSrc, cropTopPx: String(shot.cropTopPx) });
    return { sceneUrl: sceneUrlFor(params) };
  }

  const pickColor = (explicit) =>
    deviceKind === 'iphone'
      ? pickIphoneColor({ explicit, background, byBackground: IPHONE_COLOR_BY_BG, validColors: devicesSpec.iphone.colors })
      : undefined;

  if (scene.layout === 'combo') {
    // Under --background the variant's uniform color wins over per-phone ios_color.
    const front = buildPhoneSpec({ projectRoot, devicesSpec, deviceKind, part: scene.combo.front, locale, iosColor: pickColor(backgroundOverride ? null : scene.combo.front.ios_color) });
    const back = buildPhoneSpec({ projectRoot, devicesSpec, deviceKind, part: scene.combo.back, locale, iosColor: pickColor(backgroundOverride ? null : scene.combo.back.ios_color) });
    params.front = JSON.stringify(front);
    params.back = JSON.stringify(back);
  } else {
    const iosColor = pickColor(backgroundOverride ? null : scene.ios_color);
    const single = buildPhoneSpec({ projectRoot, devicesSpec, deviceKind, part: scene, locale, iosColor });
    Object.assign(params, {
      screenSrc: single.screenSrc,
      cropTopPx: String(single.cropTopPx),
      topColor: single.topColor,
      nativeStatusBar: single.native ? '1' : '',
      bezelSrc: single.bezelSrc,
      statusBarSrc: single.statusBarSrc,
      maskSrc: single.maskSrc,
    });
  }

  return { sceneUrl: sceneUrlFor(params) };
}

async function renderFeatureGraphic({ projectRoot, config, devicesSpec, format, locale, backgroundOverride }) {
  const heroScene = config.scenes.find(hasPhoneSource) ?? config.scenes[0];
  const params = baseParams(projectRoot, config, format, heroScene, locale);
  // --background applies here too, so a light store set can keep a brand-colored Feature Graphic.
  if (backgroundOverride) {
    params.bg = backgroundOverride;
    params.fg = '#ffffff';
  }
  // Fills play-feature's otherwise-empty right half with the hero's own
  // front phone (Pixel-framed, config-schema.md "CLI flags" neighbor
  // section "Devices"); a project whose hero isn't a combo scene simply
  // gets no device here (scene.html's isLandscape branch handles absence).
  if (heroScene.layout === 'combo') {
    const front = buildPhoneSpec({
      projectRoot,
      devicesSpec,
      deviceKind: 'android',
      part: heroScene.combo.front,
      locale,
      iosColor: null,
    });
    params.device = 'android';
    params.deviceSpec = deviceSpecParam(devicesSpec, 'android');
    params.front = JSON.stringify(front);
  }
  return { sceneUrl: sceneUrlFor(params) };
}

async function writeIndex(projectRoot, config, generatedRoot) {
  const rows = [];
  for (const formatId of Object.keys(config.formats)) {
    for (const locale of config.locales) {
      const dir = path.join(generatedRoot, formatId, locale);
      if (!existsSync(dir)) continue;
      const files = readdirSync(dir).filter((f) => f.endsWith('.jpg')).sort();
      rows.push({ formatId, locale, files });
    }
  }
  const html = `<!doctype html>
<html lang="en">
<head><meta charset="UTF-8"><title>store-assets contact sheet</title>
<style>
  body { font-family: system-ui, sans-serif; margin: 24px; background: #111; color: #eee; }
  h2 { margin-top: 32px; }
  .grid { display: flex; flex-wrap: wrap; gap: 12px; }
  .grid img { height: 320px; border-radius: 8px; border: 1px solid #333; }
  figure { margin: 0; text-align: center; }
  figcaption { font-size: 12px; color: #999; margin-top: 4px; }
</style></head>
<body>
<h1>store-assets contact sheet</h1>
${rows
  .map(
    (row) => `<h2>${row.formatId} / ${row.locale}</h2><div class="grid">${row.files
      .map((f) => `<figure><img src="${row.formatId}/${row.locale}/${f}" alt="${f}"><figcaption>${f}</figcaption></figure>`)
      .join('')}</div>`
  )
  .join('\n')}
</body>
</html>
`;
  writeFileSync(path.join(generatedRoot, 'index.html'), html);
  return path.join(generatedRoot, 'index.html');
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  if (!args.project) fail('--project <path> is required');
  const projectRoot = path.resolve(args.project);
  if (!existsSync(projectRoot)) fail(`project not found: ${projectRoot}`);

  const config = loadConfig(projectRoot);
  const devicesSpec = loadDevicesSpec();
  preflight(projectRoot, config, devicesSpec);

  if (args.scene && !config.scenes.some((s) => s.id === args.scene)) fail(`unknown scene: ${args.scene}`);
  const formatIds = args.format ? [args.format] : Object.keys(config.formats);
  const locales = args.locale ? [args.locale] : config.locales;
  const backgroundOverride = args.background || null;

  const { chromium } = await resolvePlaywright(projectRoot);

  const written = [];
  for (const formatId of formatIds) {
    const format = { id: formatId, ...config.formats[formatId] };
    const outDirFor = (locale) =>
      args.out ? path.resolve(projectRoot, args.out) : path.join(outputRoot(projectRoot, config), formatId, locale);

    if (formatId === 'play-feature') {
      for (const locale of locales) {
        const { sceneUrl } = await renderFeatureGraphic({ projectRoot, config, devicesSpec, format, locale, backgroundOverride });
        const out = await shootScene(sceneUrl, format, outDirFor(locale), 'feature-graphic', chromium);
        console.log(`WROTE ${out}`);
        written.push(out);
      }
      continue;
    }
    for (const { scene, fileId } of formatScenes(config, formatId)) {
      if (args.scene && scene.id !== args.scene) continue;
      for (const locale of locales) {
        const { sceneUrl } = await renderOne({ projectRoot, config, devicesSpec, scene, format, locale, backgroundOverride });
        const out = await shootScene(sceneUrl, format, outDirFor(locale), fileId, chromium);
        console.log(`WROTE ${out}`);
        written.push(out);
      }
    }
  }
  if (args.scene && written.length === 0) fail(`scene ${args.scene} is rendered by none of the selected formats`);
  console.log(`OK rendered=${written.length}`);

  if (!args.out && !args.scene && !args.format && !args.locale) {
    const generatedRoot = outputRoot(projectRoot, config);
    const indexPath = await writeIndex(projectRoot, config, generatedRoot);
    console.log(`INDEX ${indexPath}`);
  }
}

main().catch((err) => fail(err.stack || err.message));
