// boxes.test.mjs: ground-truth test for templates/boxes.ts. A fixture page
// is rendered by Playwright at deviceScaleFactor 3, scrolled, with a sticky
// header, a fixed bottom bar, a masked node and an overflow row; solid
// colours let the test find each element in the real PNG and compare the
// collected boxes against those pixels (tolerance 2 px).
//
// Playwright comes from the environment (`@playwright/test` or
// `playwright`, resolved from the repo or from NODE_PATH); without it the
// test skips with a message.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { mkdtempSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { createHash } from 'node:crypto';
import { collectBoxes, writeBoxes } from '../templates/boxes.ts';

const require = createRequire(import.meta.url);
function loadChromium() {
  const extra = (process.env.NODE_PATH || '').split(':').filter(Boolean);
  for (const name of ['playwright', '@playwright/test', 'playwright-core']) {
    try { return require(name).chromium; } catch { /* next */ }
    for (const dir of extra) {
      try { return require(require.resolve(name, { paths: [dir] })).chromium; } catch { /* next */ }
    }
  }
  return null;
}

const HTML = `<!doctype html><html><body style="margin:0;font:16px/20px sans-serif;background:#fff">
<header data-testid="top" style="position:sticky;top:0;height:56px;background:#00ff00">Top</header>
<section data-testid="hero" style="height:300px;background:#ff0000;color:#fff"><h2 style="margin:0">Hero title</h2><p>Hello world</p></section>
<div data-testid="secret" style="visibility:hidden;height:100px;background:#888">SECRET</div>
<div data-testid="row" style="overflow-x:auto;white-space:nowrap;width:390px;height:120px">
  <div data-testid="card-1" style="display:inline-block;margin-left:16px;width:200px;height:100px;background:#ff00ff"></div><div data-testid="card-2" style="display:inline-block;margin-left:16px;width:200px;height:100px;background:#00ffff"></div>
</div>
<div style="height:1500px"></div>
<div data-testid="bar" style="position:fixed;bottom:0;left:0;right:0;height:64px;background:#0000ff"></div>
</body></html>`;

// Bounding box of every pixel of `rgb` in the PNG, decoded in the browser.
async function colorBox(page, png, rgb) {
  return page.evaluate(async ([b64, [r, g, b]]) => {
    const img = new Image();
    img.src = `data:image/png;base64,${b64}`;
    await img.decode();
    const c = document.createElement('canvas');
    c.width = img.width; c.height = img.height;
    const ctx = c.getContext('2d');
    ctx.drawImage(img, 0, 0);
    const d = ctx.getImageData(0, 0, img.width, img.height).data;
    let x0 = 1e9, y0 = 1e9, x1 = -1, y1 = -1;
    for (let y = 0; y < img.height; y++) {
      for (let x = 0; x < img.width; x++) {
        const i = (y * img.width + x) * 4;
        if (d[i] === r && d[i + 1] === g && d[i + 2] === b) {
          if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
        }
      }
    }
    return { x: x0, y: y0, w: x1 - x0 + 1, h: y1 - y0 + 1 };
  }, [png.toString('base64'), rgb]);
}

const near = (a, b, msg) => {
  for (const k of ['x', 'y', 'w', 'h']) assert.ok(Math.abs(a[k] - b[k]) <= 2, `${msg}.${k}: ${a[k]} vs ${b[k]}`);
};

const chromium = loadChromium();

test('collectBoxes: boxes match the PNG pixels at deviceScaleFactor 3 (scrolled, fixed bar, sticky header, mask, overflow row)', { skip: chromium ? false : 'Playwright not available' }, async () => {
  const browser = await chromium.launch({ args: ['--disable-gpu'] });
  try {
    const context = await browser.newContext({ viewport: { width: 390, height: 800 }, deviceScaleFactor: 3 });
    const page = await context.newPage();
    await page.setContent(HTML);
    await page.evaluate(() => window.scrollTo(0, 100));

    const boxes = await collectBoxes(page, { scale: 3 });
    const png = await page.screenshot({ fullPage: true });
    const dir = mkdtempSync(join(tmpdir(), 'boxes-'));
    const pngPath = join(dir, 'shot.png');
    (await import('node:fs')).writeFileSync(pngPath, png);
    writeBoxes(pngPath, boxes);
    const sidecar = JSON.parse(readFileSync(`${pngPath}.boxes.json`, 'utf8'));

    assert.equal(sidecar.v, 1);
    assert.equal(sidecar.scale, 3);
    assert.equal(sidecar.pngSha256, createHash('sha256').update(png).digest('hex'));
    assert.equal(sidecar.size.w, png.readUInt32BE(16));
    assert.equal(sidecar.size.h, png.readUInt32BE(20));

    const comp = (id) => sidecar.components.find((c) => c.id === id);
    near(comp('hero').box, await colorBox(page, png, [255, 0, 0]), 'hero');
    assert.equal(comp('hero').kind, 'section');
    near(comp('top').box, await colorBox(page, png, [0, 255, 0]), 'sticky header');
    near(comp('card-1').box, await colorBox(page, png, [255, 0, 255]), 'card-1 in overflow row');
    // card-2 is cut by the row at x = 390 css px: only its visible part counts.
    const card2 = await colorBox(page, png, [0, 255, 255]);
    near(comp('card-2').box, card2, 'card-2 clipped');
    assert.ok(comp('card-2').box.x + comp('card-2').box.w <= 390 * 3 + 2);

    const bar = await colorBox(page, png, [0, 0, 255]);
    const barChrome = sidecar.chrome.find((c) => c.kind === 'tab-bar');
    assert.ok(barChrome, 'fixed bottom bar listed as chrome');
    near(barChrome.box, bar, 'fixed bar');
    const header = sidecar.chrome.find((c) => c.kind === 'sticky-header');
    assert.ok(header, 'sticky header listed as chrome');
    near(header.box, await colorBox(page, png, [0, 255, 0]), 'sticky chrome');
    const peek = sidecar.chrome.find((c) => c.kind === 'peek');
    assert.ok(peek, 'overflow row peek listed');
    near(peek.box, card2, 'peek');

    assert.ok(!sidecar.components.some((c) => c.id === 'secret'), 'masked node skipped');
    assert.ok(!sidecar.text.some((t) => t.text.includes('SECRET')), 'masked text skipped');
    const hello = sidecar.text.find((t) => t.text === 'Hello world');
    assert.ok(hello, 'visible text line collected');
    const hb = comp('hero').box;
    assert.ok(hello.box.x >= hb.x - 2 && hello.box.y >= hb.y - 2 && hello.box.y + hello.box.h <= hb.y + hb.h + 2, 'text inside hero');
    assert.ok(sidecar.components.every((c) => c.box.w >= 48 && c.box.h >= 48));
  } finally {
    await browser.close();
  }
});
