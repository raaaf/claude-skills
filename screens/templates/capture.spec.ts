// capture.spec.ts: generic Playwright driver for /screens (screens/references/platform-web.md).
//
// Copied verbatim into `<project>/.screens/web/capture.spec.ts` by the Phase 2 scaffold executor
// (repo CLAUDE.md "Reviewer: every generated driver must read the manifest at runtime instead of
// hard-coding entries" -- this file never hard-codes a project's views). Reads
// `.screens/config.json` and `.screens/manifest.json` from `process.cwd()` at test-collection time,
// so the same file works unmodified for every Laravel/web pilot.
//
// Invocation: `npx playwright test .screens/web/capture.spec.ts --config
// .screens/web/playwright.config.ts --workers=4 [--grep <pattern>]` from the
// project root, after `screens.mjs up --platform web` succeeded.

import { test } from '@playwright/test';
import { readFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { collectBoxes, writeBoxes } from './boxes';

// GPU-accelerated rasterization is a known source of run-to-run sub-pixel
// anti-aliasing jitter in headless Chromium screenshots (a handful of text
// edge pixels rounding differently between runs, nothing to do with app
// state). Forcing software rendering makes glyph rasterization deterministic.
test.use({ launchOptions: { args: ['--disable-gpu', '--force-color-profile=srgb'] } });

const ROOT = process.cwd();

// `${PROJECT_ROOT}` placeholder (config-schema.md): a manifest/config string
// value may reference the project root symbolically (e.g. a fixture path)
// instead of an absolute path baked in at discovery time. Own equivalent of
// screens.mjs's `expandProjectRoot` since this file runs outside that
// module; an unknown `${X}` placeholder is left untouched.
function expandProjectRoot(value, root) {
  if (typeof value === 'string') return value.replaceAll('${PROJECT_ROOT}', root);
  if (Array.isArray(value)) return value.map((v) => expandProjectRoot(v, root));
  if (value && typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value)) out[k] = expandProjectRoot(v, root);
    return out;
  }
  return value;
}

const config = expandProjectRoot(JSON.parse(readFileSync(join(ROOT, '.screens/config.json'), 'utf8')), ROOT);
const manifest = expandProjectRoot(JSON.parse(readFileSync(join(ROOT, '.screens/manifest.json'), 'utf8')), ROOT);

// Per-machine demo password (security fix: no demo password in any repo),
// written by `screens.mjs up`'s seed step, never in config.json. Missing
// file fails the whole spec at collection time, before any test runs --
// the file is required, not optional, whenever a login is needed.
let secrets;
try {
  secrets = JSON.parse(readFileSync(join(ROOT, '.screens/secrets.local.json'), 'utf8'));
} catch {
  throw new Error('Kein lokales Demo-Passwort, zuerst den Seed-Schritt laufen lassen.');
}

const BASE_URL = process.env.SCREENS_BASE_URL || `http://127.0.0.1:${config.web.port}`;
const OUT_DIR = join(ROOT, '.screens/.incoming/web');
mkdirSync(OUT_DIR, { recursive: true });

// `marketing.source_scale` (config-schema.md, default 2): entries listed in
// `marketing.entries` additionally get a deviceScaleFactor-2 desktop +
// mobile capture written straight to `.screens/.marketing-src/`, bypassing
// `promote` entirely so the catalog PNGs this file already writes into
// OUT_DIR never change. `screens.mjs`'s `findMarketingSourceSet` reads
// these back by the same `<entryId>__desktop.png` / `<entryId>__mobile.png`
// names.
const marketingEntryIds = new Set((config.marketing && config.marketing.entries || []).map((e) => e.source || e.id));
const sourceScale = (config.marketing && config.marketing.source_scale) ?? 2;
const MARKETING_SRC_DIR = join(ROOT, '.screens/.marketing-src');
if (marketingEntryIds.size && sourceScale > 1) mkdirSync(MARKETING_SRC_DIR, { recursive: true });

// Fixed clock (topf-secret's `-ScreensFixedDate` convention, web equivalent) plus disabled
// animations/transitions and a localhost-only route allowlist make an identical render produce
// identical PNG bytes (plan's Approach: no pixel decoder needed).
const FIXED_TIME = '2026-05-12T09:41:00+02:00';
const DISABLE_ANIMATIONS_CSS = '*, *::before, *::after { animation-duration: 0s !important; animation-delay: 0s !important; transition-duration: 0s !important; }';

function parseViewport(spec) {
  const [width, height] = spec.split('x').map(Number);
  return { width, height };
}

// Capture efficiency (plan section, revised 2026-09-24 after the user
// reported earlier runs overloading the machine): a `setViewportSize` or a
// class/cookie theme toggle is a client-side change, not a navigation, so
// two animation frames is enough settle time instead of a full page load.
async function waitTwoRaf(page) {
  await page.evaluate(() => new Promise((resolve) => {
    requestAnimationFrame(() => requestAnimationFrame(resolve));
  }));
}

// State axes "empty": a role can have a second demo login in
// config.demo_logins_empty (a per-role account seeded with no data, e.g.
// onboarding completed but zero projects/entries); falls back to the
// regular (filled) login when no empty-state login is configured for that
// role, so an entry that lists "empty" without an empty login just
// captures the same account twice under different state labels instead of
// failing.
async function loginAs(page, role, state, locale = primaryLocale) {
  if (role === 'guest') return;
  const emptyLogins = config.demo_logins_empty || {};
  const usingEmptyLogin = state === 'empty' && emptyLogins[role];
  const email = usingEmptyLogin || (config.demo_logins && config.demo_logins[role]);
  // The empty-state account is frequently a project's own pre-existing
  // secondary test user (not created by ScreensDemoSeeder), so its
  // password can differ from the primary demo_password.
  const password = (usingEmptyLogin && secrets.demo_password_empty) || secrets.demo_password;
  if (!email || !password) {
    throw new Error(`no demo login configured for role "${role}" (config.demo_logins / .screens/secrets.local.json)`);
  }
  await loginWith(page, email, password, locale);
}

// The app locale is server-side state of each demo USER (the filled and the empty-state
// login are different users), so the applied locale is tracked per login email: the
// first login of a user in a pass sets the app locale. `password` is kept for the reset.
async function loginWith(page, email, password, locale) {
  await page.goto(`${BASE_URL}/login`);
  await page.fill('input[name=email]', email);
  await page.fill('input[name=password]', password);
  await submitScopedForm(page);
  const known = appliedLocales.get(email);
  if (!known || known.locale !== locale) {
    await setAppLocale(page, locale);
    appliedLocales.set(email, { locale, password });
  }
}

// Submits by pressing Enter in the form's last field rather than clicking
// the submit button: a bare `button[type=submit]` click can match/land on
// an unrelated element (e.g. a language switcher earlier in the DOM) or,
// verified against this project's own `<x-button>` component, silently
// fail to fire the form's `wire:submit.prevent` handler at all (no
// network request), while Enter in the last field reliably submits the
// same form. `lastFieldSelector` defaults to the login form's password
// field; submitErrorState passes the last entry.error_fill selector so a
// multi-field form (e.g. register's password_confirmation) submits from
// the field a real user would actually be on when they hit Enter.
async function submitScopedForm(page, lastFieldSelector = 'input[name=password]') {
  await page.locator(lastFieldSelector).press('Enter');
  await page.waitForLoadState('networkidle');
  // A small settle wait after the Livewire response: networkidle resolves
  // once the request finishes, but the client-side DOM morph that renders
  // the validation error happens a tick after that.
  await page.waitForTimeout(300);
}

// State axis "error": fills entry.error_fill ({selector, value} pairs,
// manifest-driven so this stays generic per repo CLAUDE.md "every
// generated driver must read the manifest at runtime instead of
// hard-coding entries") and submits by pressing Enter in the LAST listed
// field, so the page renders its own server-side validation error state
// instead of a synthetic one.
async function submitErrorState(page, entry) {
  const fields = entry.error_fill || [];
  for (const field of fields) {
    await page.fill(field.selector, field.value);
  }
  const lastSelector = fields.length ? fields[fields.length - 1].selector : 'input[name=password]';
  await submitScopedForm(page, lastSelector);
}

// Readiness gate (config-schema.md): `entry.ready` is a CSS selector,
// `entry.ready_text` is a visible-text match (Playwright's built-in
// `getByText`, `exact: false` so a longer sentence like a German empty-state
// copy still matches on substring) -- a manifest entry authored for the
// Maestro/Android driver (which matches by visible text) uses `ready_text`
// instead of hand-writing a `[data-testid=...]` the app may not even carry.
// Both may be set; both are waited for. `.filter({ visible: true })` before
// `.first()` (live STOP, events pilot): a name repeated in a hidden
// duplicate -- e.g. a mobile-nav/sidebar copy of the same user/menu text --
// otherwise lets `.first()` lock onto the DOM-order-first match regardless
// of visibility, which then never becomes visible and times out forever;
// filtering to visible matches first picks the one that actually renders.
// (Not `.locator('visible=true')`: that selector-engine string form
// resolves to zero matches on Playwright 1.63.0 -- verified against
// events -- `filter({ visible: true })` is the supported API for this.)
async function waitForReady(page, entry) {
  if (entry.ready) {
    await page.waitForSelector(entry.ready, { timeout: 15000 });
  }
  if (entry.ready_text) {
    await page.getByText(entry.ready_text, { exact: false }).filter({ visible: true }).first()
      .waitFor({ state: 'visible', timeout: 15000 });
  }
}

const viewports = (config.axes && config.axes.viewports && config.axes.viewports.web) || ['1440x900'];
const themes = (config.axes && config.axes.themes) || ['light'];
const primaryLocale = (config.axes && config.axes.locales && config.axes.locales.primary) || 'en';
// Catalog locales (axes.locales.catalog, default [primary]): passes run strictly
// serially, primary first, then each extra locale. Only the primary keeps an
// unsuffixed filename. Serial because the app locale is server-side state of the
// demo user: this file must stay one Playwright file without `fullyParallel`
// (tests of one file run in order in one worker), so passes can never overlap.
const catalogLocales = [primaryLocale, ...((config.axes && config.axes.locales && config.axes.locales.catalog) || []).filter((l) => l !== primaryLocale)];
const localeTag = (locale) => `${locale}-${locale.toUpperCase()}`;
const appliedLocales = new Map(); // login email -> { locale, password }

// Per-project hook: sets the app locale of the logged-in demo user. Called once per
// pass, right after the first login of that pass (not per entry: apps may throttle a
// locale endpoint). The default throws for a non-primary locale: a no-op would save
// primary-language screens as `__<locale>`. A project copy overrides it.
async function setAppLocale(page, locale) {
  if (locale !== primaryLocale) throw new Error(`setAppLocale is not implemented: implement it in the project's .screens/web/capture.spec.ts to capture the "${locale}" catalog locale`);
}

// Reset to the primary locale after the last pass, also when a pass failed. Every pass
// sets its own locale at its start, so a crashed run cannot leak into a later capture.
// A language's own demo account (config.demo_logins_<locale>) stays in its language.
test.afterAll(async ({ browser }) => {
  for (const [email, { locale, password }] of [...appliedLocales]) {
    if (locale === primaryLocale) continue;
    if (Object.values(config[`demo_logins_${locale}`] || {}).includes(email)) continue;
    const context = await browser.newContext({ locale: localeTag(primaryLocale) });
    await loginWith(await context.newPage(), email, password, primaryLocale);
    await context.close();
  }
});

// Capture efficiency (plan section, revised 2026-09-24 after the user
// reported earlier runs overloading the machine): one navigation per
// (entry, state, role) instead of one per (entry, state, role, viewport,
// theme). All device-class x theme shots are taken inside that same page by
// switching viewport (setViewportSize) and theme (emulateMedia + the
// project's own client-side dark-mode toggle) without reloading; only an
// entry marked `reload_per_viewport: true` in the manifest (verified by an
// ImageMagick compare between the two capture paths, screens/references
// platform-web.md) gets a fresh `page.goto` per viewport.
async function applyMaskAndErrorState(page, entry, state) {
  if (state === 'error') {
    await submitErrorState(page, entry);
  }
  for (const selector of entry.mask || []) {
    await page.locator(selector).evaluateAll((els) => els.forEach((el) => { el.style.visibility = 'hidden'; }));
  }
}

// Marketing 2x source capture (`marketing.source_scale`, config-schema.md):
// a fresh context/page at `deviceScaleFactor: 2` (Playwright fixes the
// scale factor at context creation, so the shared per-viewport `page` above
// cannot be reused for this), replaying the same login/navigate/mask
// sequence the catalog capture above already ran, then one screenshot per
// device class ("desktop"/"mobile" only, light theme, filled state -- the
// combo the marketing renders actually use) into `.screens/.marketing-src/`,
// bypassing `promote`/OUT_DIR entirely.
async function captureMarketingSource2x(browser, entry, state, role, urlHost) {
  const context = await browser.newContext({
    deviceScaleFactor: 2,
    locale: localeTag(primaryLocale),
  });
  await context.route('**/*', (route) => {
    const url = new URL(route.request().url());
    if (url.hostname === 'localhost' || url.hostname === '127.0.0.1') return route.continue();
    return route.abort();
  });
  await context.addInitScript((css) => {
    const style = document.createElement('style');
    style.textContent = css;
    (document.head || document.documentElement).appendChild(style);
  }, DISABLE_ANIMATIONS_CSS);

  const page = await context.newPage();
  await page.emulateMedia({ reducedMotion: 'reduce', colorScheme: 'light' });
  await page.clock.setFixedTime(FIXED_TIME);
  await loginAs(page, role, state);
  await page.goto(`${BASE_URL}${entry.reach}`);
  await page.waitForLoadState('networkidle');
  await waitForReady(page, entry);
  await applyMaskAndErrorState(page, entry, state);
  await context.addCookies([{ name: 'dark_mode', value: 'false', domain: urlHost, path: '/' }]);

  const deviceClasses = (config.axes && config.axes.device_classes && config.axes.device_classes.web) || {};
  for (const viewport of viewports) {
    const deviceClass = deviceClasses[viewport] || viewport;
    if (deviceClass !== 'desktop' && deviceClass !== 'mobile') continue;
    await page.setViewportSize(parseViewport(viewport));
    await waitTwoRaf(page);
    await page.waitForLoadState('networkidle');
    await page.screenshot({ path: join(MARKETING_SRC_DIR, `${entry.id}__${deviceClass}.png`), fullPage: true });
  }
  await context.close();
}

for (const locale of catalogLocales) {
 test.describe(`locale ${locale}`, () => {
const suffix = locale === primaryLocale ? '' : `__${locale}`;
for (const entry of manifest.entries || []) {
  const states = entry.states && entry.states.length ? entry.states : ['filled'];
  const roles = entry.roles && entry.roles.length ? entry.roles : ['guest'];

  for (const state of states) {
    for (const role of roles) {
      test(`${entry.id} ${state} ${role}${suffix}`, async ({ browser }) => {
        const urlHost = new URL(BASE_URL).hostname;
        const context = await browser.newContext({
          // One context per test, in the pass's locale. Without this, a guest-facing
          // page whose locale middleware reads Accept-Language (no session yet)
          // renders in the browser's default language instead.
          locale: localeTag(locale),
        });
        // External hosts blocked (plan's "Dynamic content" edge case): allowlist
        // localhost/127.0.0.1 only, abort everything else.
        await context.route('**/*', (route) => {
          const url = new URL(route.request().url());
          if (url.hostname === 'localhost' || url.hostname === '127.0.0.1') return route.continue();
          return route.abort();
        });

        // Applied before any navigation (init script + reduced-motion media
        // emulation, not just a post-render style tag): a JS-driven mount
        // animation (e.g. a number count-up) that starts before the style
        // tag lands gets frozen mid-frame by the fixed clock below and
        // screenshots as visibly garbled overlapping digits. Appended
        // synchronously (not on DOMContentLoaded) so the override is
        // guaranteed to land before any of the page's own scripts run,
        // including deferred bundles (Alpine) that mount and start their
        // own x-transition before DOMContentLoaded fires: a
        // DOMContentLoaded-gated style tag lost that race intermittently,
        // leaving a handful of sub-pixel anti-aliasing diffs around fading
        // nav-scroll-gradient overlays.
        await context.addInitScript((css) => {
          const style = document.createElement('style');
          style.textContent = css;
          (document.head || document.documentElement).appendChild(style);
        }, DISABLE_ANIMATIONS_CSS);

        const page = await context.newPage();
        await page.emulateMedia({ reducedMotion: 'reduce' });
        await page.clock.setFixedTime(FIXED_TIME);
        await loginAs(page, role, state, locale);

        await page.goto(`${BASE_URL}${entry.reach}`);
        await page.waitForLoadState('networkidle');
        await waitForReady(page, entry);
        await applyMaskAndErrorState(page, entry, state);

        for (const viewport of viewports) {
          if (entry.reload_per_viewport) {
            await page.setViewportSize(parseViewport(viewport));
            await page.goto(`${BASE_URL}${entry.reach}`);
            await page.waitForLoadState('networkidle');
            await waitForReady(page, entry);
            await applyMaskAndErrorState(page, entry, state);
          } else {
            await page.setViewportSize(parseViewport(viewport));
            await waitTwoRaf(page);
            await page.waitForLoadState('networkidle');
          }

          for (const theme of themes) {
            // zeit's dark mode is not prefers-color-scheme-driven: every
            // layout reads a `dark_mode` cookie server-side (`session('dark_mode',
            // request()->cookie('dark_mode') === 'true')`) to decide the
            // `dark` class on <html>. A cookie only takes effect on the NEXT
            // navigation, so toggling it without a reload additionally
            // drives the client-side class directly (the same class the
            // server would have rendered), matching the project's own
            // Tailwind `dark:` variant. colorScheme is still emulated for
            // any OS-level media-query fallback elsewhere.
            await page.emulateMedia({ colorScheme: theme === 'dark' ? 'dark' : 'light' });
            await context.addCookies([{
              name: 'dark_mode', value: theme === 'dark' ? 'true' : 'false',
              domain: urlHost, path: '/',
            }]);
            await page.evaluate((isDark) => {
              document.documentElement.classList.toggle('dark', isDark);
            }, theme === 'dark');
            await waitTwoRaf(page);

            const filename = `${entry.id}__${state}__${role}__${viewport}__${theme}${suffix}.png`;
            // Box sidecar (platform-web.md "Box sidecars"): collected right
            // before the shot, never fails the capture.
            const boxes = await collectBoxes(page).catch((err) => { console.warn(`boxes: ${filename}: ${err.message}`); return null; });
            await page.screenshot({ path: join(OUT_DIR, filename), fullPage: true });
            if (boxes) writeBoxes(join(OUT_DIR, filename), boxes);
          }
        }

        if (marketingEntryIds.has(entry.id) && sourceScale > 1 && state === 'filled' && role === roles[0] && locale === primaryLocale) {
          await captureMarketingSource2x(browser, entry, state, role, urlHost);
        }

        await context.close();
      });
    }
  }
}
 });
}
