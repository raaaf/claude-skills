// boxes.ts: shared DOM box collector for the /screens web drivers
// (screens/references/platform-web.md "Box sidecars").
//
// A driver imports it and calls it right before each catalog screenshot:
//
//   const boxes = await collectBoxes(page).catch(() => null);
//   await page.screenshot({ path, fullPage: true });
//   if (boxes) writeBoxes(path, boxes);
//
// `collectBoxes` returns the sidecar object (without `pngSha256`);
// `writeBoxes` adds the PNG's sha256 and size and writes `<png>.boxes.json`.
// Neither may ever fail a capture: callers catch, `writeBoxes` swallows.
//
// Coordinates are PNG pixels of a `fullPage: true` shot: CSS px times
// `scale` (the context's deviceScaleFactor), plus the page scroll offset.
// Chromium renders fixed and sticky elements of a full-page shot at their
// viewport position plus the scroll offset, so `getBoundingClientRect() +
// scroll` is right for them too. Boxes are clipped to their visible
// overflow ancestors; display:none, visibility:hidden (which is how the
// manifest `mask` hides nodes) and opacity 0 nodes are skipped.
import type { Page } from '@playwright/test';
import { readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

export type Box = { x: number; y: number; w: number; h: number };
export type BoxComponent = { id: string; kind: string; label: string; box: Box };
export type BoxChrome = { kind: string; box: Box };
export type BoxText = { text: string; box: Box };
export type Boxes = {
  v: 1;
  size: { w: number; h: number };
  scale: number;
  components: BoxComponent[];
  chrome: BoxChrome[];
  text: BoxText[];
  pngSha256?: string;
};

export const MAX_COMPONENTS = 60;
export const MAX_TEXT_LINES = 300;
export const MIN_COMPONENT_PX = 48;

export async function collectBoxes(page: Page, opts: { scale?: number } = {}): Promise<Boxes> {
  return page.evaluate(collectInPage, {
    scale: opts.scale ?? 0,
    maxComponents: MAX_COMPONENTS,
    maxText: MAX_TEXT_LINES,
    minPx: MIN_COMPONENT_PX,
  });
}

// Adds `pngSha256` and the real PNG size, then writes `<png>.boxes.json`.
export function writeBoxes(pngPath: string, boxes: Boxes): void {
  try {
    const buf = readFileSync(pngPath);
    const size = { w: buf.readUInt32BE(16), h: buf.readUInt32BE(20) };
    const out = { ...boxes, size, pngSha256: createHash('sha256').update(buf).digest('hex') };
    writeFileSync(`${pngPath}.boxes.json`, JSON.stringify(out));
  } catch (err) {
    console.warn(`boxes: sidecar for ${pngPath} not written: ${(err as Error).message}`);
  }
}

// Runs inside the page: self-contained, no outer references.
function collectInPage(o: { scale: number; maxComponents: number; maxText: number; minPx: number }): Boxes {
  const scale = o.scale || window.devicePixelRatio || 1;
  const doc = document.documentElement;
  const sx = window.scrollX;
  const sy = window.scrollY;
  const vw = window.innerWidth;
  const vh = window.innerHeight;
  const sizeW = Math.round(Math.max(doc.scrollWidth, document.body ? document.body.scrollWidth : 0, vw) * scale);
  const sizeH = Math.round(Math.max(doc.scrollHeight, document.body ? document.body.scrollHeight : 0, vh) * scale);

  type R = { l: number; t: number; r: number; b: number };
  const styleCache = new Map<Element, CSSStyleDeclaration>();
  const style = (el: Element) => {
    let s = styleCache.get(el);
    if (!s) { s = getComputedStyle(el); styleCache.set(el, s); }
    return s;
  };

  const hiddenCache = new Map<Element, boolean>();
  const isHidden = (el: Element | null): boolean => {
    if (!el) return false;
    const cached = hiddenCache.get(el);
    if (cached !== undefined) return cached;
    const s = style(el);
    const hidden = s.display === 'none' || s.visibility === 'hidden' || s.visibility === 'collapse'
      || parseFloat(s.opacity) === 0 || isHidden(el.parentElement);
    hiddenCache.set(el, hidden);
    return hidden;
  };

  // Intersects `rect` (viewport coordinates) with every overflow-clipping
  // ancestor. A fixed element escapes the clips above it, and clips of
  // ancestors beyond a fixed ancestor do not apply to its children.
  const clip = (start: Element, rect: R, includeSelf: boolean): R | null => {
    let cur: R = rect;
    let el: Element | null = includeSelf ? start : start.parentElement;
    let fixed = false;
    for (; el && el !== document.body && el !== doc; el = el.parentElement) {
      const s = style(el);
      if (s.position === 'fixed') { fixed = true; break; }
      if (s.overflowX !== 'visible' || s.overflowY !== 'visible') {
        const b = el.getBoundingClientRect();
        const clipX = s.overflowX !== 'visible';
        const clipY = s.overflowY !== 'visible';
        cur = {
          l: clipX ? Math.max(cur.l, b.left) : cur.l,
          r: clipX ? Math.min(cur.r, b.right) : cur.r,
          t: clipY ? Math.max(cur.t, b.top) : cur.t,
          b: clipY ? Math.min(cur.b, b.bottom) : cur.b,
        };
        if (cur.r <= cur.l || cur.b <= cur.t) return null;
      }
    }
    if (fixed || style(start).position === 'fixed') {
      cur = { l: Math.max(cur.l, 0), t: Math.max(cur.t, 0), r: Math.min(cur.r, vw), b: Math.min(cur.b, vh) };
      if (cur.r <= cur.l || cur.b <= cur.t) return null;
    }
    return cur;
  };

  const toBox = (r: R): Box => {
    const x = Math.max(0, Math.floor((r.l + sx) * scale));
    const y = Math.max(0, Math.floor((r.t + sy) * scale));
    const x2 = Math.min(sizeW, Math.ceil((r.r + sx) * scale));
    const y2 = Math.min(sizeH, Math.ceil((r.b + sy) * scale));
    return { x, y, w: x2 - x, h: y2 - y };
  };

  const rectOf = (el: Element): R | null => {
    if (isHidden(el)) return null;
    const b = el.getBoundingClientRect();
    if (b.width <= 0 || b.height <= 0) return null;
    return clip(el, { l: b.left, t: b.top, r: b.right, b: b.bottom }, false);
  };

  const clean = (t: string | null | undefined, max: number) => (t || '').replace(/\s+/g, ' ').trim().slice(0, max);

  // ---- components ----
  const SELECTOR = [
    'main', 'nav', 'header', 'footer', 'aside', 'section', 'article', 'form', 'table', 'li', 'dialog',
    '[role=main]', '[role=navigation]', '[role=banner]', '[role=contentinfo]', '[role=complementary]',
    '[role=region]', '[role=dialog]', '[role=alertdialog]', '[role=toolbar]', '[data-testid]',
  ].join(',');
  const HEADING = 'h1,h2,h3,h4,h5,h6,[role=heading]';

  const kindOf = (el: Element): string => {
    const tag = el.tagName.toLowerCase();
    const role = el.getAttribute('role') || '';
    if (tag === 'dialog' || role === 'dialog' || role === 'alertdialog') return 'dialog';
    if (tag === 'form') return 'form';
    if (tag === 'table') return 'table';
    if (tag === 'nav' || role === 'navigation') return 'nav';
    if (tag === 'header' || tag === 'footer' || role === 'toolbar' || role === 'banner' || role === 'contentinfo') return 'toolbar';
    if (tag === 'li') return 'list-row';
    if (['img', 'picture', 'svg', 'canvas', 'video'].includes(tag)) return 'image';
    if (tag === 'button' || role === 'button' || (tag === 'input' && ['button', 'submit'].includes((el as HTMLInputElement).type))) return 'button';
    if (['section', 'main', 'aside'].includes(tag) || ['main', 'region', 'complementary'].includes(role)) return 'section';
    return 'card';
  };

  const labelOf = (el: Element): string => {
    const h = el.querySelector(HEADING);
    return clean(el.getAttribute('aria-label') || (h && h.textContent) || el.textContent, 60);
  };

  const idOf = (el: Element): string => {
    const testId = el.getAttribute('data-testid');
    if (testId) return testId;
    const parts: string[] = [];
    let cur: Element | null = el;
    while (cur && cur !== document.body && cur !== doc && parts.length < 4) {
      const tid = cur.getAttribute('data-testid');
      if (tid && cur !== el) { parts.unshift(tid); break; }
      const tag = cur.tagName.toLowerCase();
      const sameTag = cur.parentElement ? Array.from(cur.parentElement.children).filter((c) => c.tagName === cur!.tagName) : [];
      parts.unshift(sameTag.length > 1 ? `${tag}[${sameTag.indexOf(cur) + 1}]` : tag);
      cur = cur.parentElement;
    }
    return parts.join('>');
  };

  const candidates = new Set<Element>(Array.from(document.querySelectorAll(SELECTOR)));
  for (const h of Array.from(document.querySelectorAll(HEADING))) {
    if (h.parentElement && h.parentElement !== document.body) candidates.add(h.parentElement);
  }

  type Comp = BoxComponent & { area: number; tid: boolean };
  const comps: Comp[] = [];
  for (const el of candidates) {
    const r = rectOf(el);
    if (!r) continue;
    const box = toBox(r);
    if (box.w < o.minPx || box.h < o.minPx) continue;
    comps.push({ id: idOf(el), kind: kindOf(el), label: labelOf(el), box, area: box.w * box.h, tid: el.hasAttribute('data-testid') });
  }
  // Same box twice (section > article of equal size): keep the data-testid one, else the first in document order.
  const byBox = new Map<string, Comp>();
  for (const c of comps) {
    const key = `${c.box.x},${c.box.y},${c.box.w},${c.box.h}`;
    const prev = byBox.get(key);
    if (!prev || (c.tid && !prev.tid)) byBox.set(key, c);
  }
  const kept = Array.from(byBox.values()).sort((a, b) => b.area - a.area).slice(0, o.maxComponents);
  const seen = new Map<string, number>();
  const components: BoxComponent[] = kept.map((c) => {
    const n = (seen.get(c.id) || 0) + 1;
    seen.set(c.id, n);
    return { id: n > 1 ? `${c.id}~${n}` : c.id, kind: c.kind, label: c.label, box: c.box };
  });

  // ---- chrome: fixed/sticky bars at the top or bottom, horizontal peeks ----
  const chrome: BoxChrome[] = [];
  for (const el of Array.from(document.querySelectorAll('body *'))) {
    const s = style(el);
    if (s.position !== 'fixed' && s.position !== 'sticky') continue;
    if (isHidden(el)) continue;
    const b = el.getBoundingClientRect();
    if (b.width < vw * 0.5 || b.height <= 0 || b.height > vh * 0.4) continue;
    const topStuck = b.top <= (s.position === 'sticky' ? (parseFloat(s.top) || 0) : 0) + 1 && b.top < vh / 2;
    const bottomStuck = b.bottom >= vh - (s.position === 'sticky' ? (parseFloat(s.bottom) || 0) : 0) - 1 && b.bottom > vh / 2;
    if (!topStuck && !bottomStuck) continue;
    const r = clip(el, { l: b.left, t: b.top, r: b.right, b: b.bottom }, false);
    if (!r) continue;
    chrome.push({ kind: topStuck ? 'sticky-header' : 'tab-bar', box: toBox(r) });
  }
  for (const el of Array.from(document.querySelectorAll('body *'))) {
    const s = style(el);
    if ((s.overflowX !== 'auto' && s.overflowX !== 'scroll') || el.scrollWidth <= el.clientWidth + 1) continue;
    if (isHidden(el)) continue;
    const cb = el.getBoundingClientRect();
    for (const child of Array.from(el.children)) {
      if (isHidden(child)) continue;
      const b = child.getBoundingClientRect();
      if (b.width <= 0 || b.height <= 0) continue;
      const cutRight = b.right > cb.right + 1 && b.left < cb.right - 1;
      const cutLeft = b.left < cb.left - 1 && b.right > cb.left + 1;
      if (!cutRight && !cutLeft) continue;
      const r = clip(child, { l: Math.max(b.left, cb.left), t: b.top, r: Math.min(b.right, cb.right), b: b.bottom }, false);
      if (r) chrome.push({ kind: 'peek', box: toBox(r) });
    }
  }

  // ---- visible text lines ----
  type Frag = { text: string; l: number; t: number; r: number; b: number };
  const frags: Frag[] = [];
  const walker = document.createTreeWalker(document.body || doc, NodeFilter.SHOW_TEXT);
  const textCap = o.maxText * 6;
  for (let node = walker.nextNode() as Text | null; node && frags.length < textCap; node = walker.nextNode() as Text | null) {
    const parent = node.parentElement;
    if (!parent || /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE)$/.test(parent.tagName) || isHidden(parent)) continue;
    const value = node.nodeValue || '';
    if (!value.trim()) continue;
    // Group characters into visual lines by the top of their client rect.
    const range = document.createRange();
    let line: { text: string; rect: R } | null = null;
    const flush = () => {
      if (!line) return;
      const text = clean(line.text, 200);
      const rr = clip(parent, line.rect, true);
      if (text && rr && rr.b - rr.t >= 4) frags.push({ text, l: rr.l, t: rr.t, r: rr.r, b: rr.b });
      line = null;
    };
    for (let i = 0; i < value.length; i++) {
      range.setStart(node, i);
      range.setEnd(node, i + 1);
      const rects = range.getClientRects();
      if (!rects.length) continue;
      const cr = rects[0];
      if (cr.width === 0 && cr.height === 0) continue;
      if (line && Math.abs(cr.top - line.rect.t) > 2) flush();
      if (!line) line = { text: '', rect: { l: cr.left, t: cr.top, r: cr.right, b: cr.bottom } };
      line.text += value[i];
      line.rect.l = Math.min(line.rect.l, cr.left);
      line.rect.r = Math.max(line.rect.r, cr.right);
      line.rect.b = Math.max(line.rect.b, cr.bottom);
    }
    flush();
  }
  frags.sort((a, b) => (Math.abs(a.t - b.t) > 2 ? a.t - b.t : a.l - b.l));
  const lines: Frag[] = [];
  for (const f of frags) {
    const last = lines[lines.length - 1];
    if (last && Math.abs(last.t - f.t) <= 2 && f.l - last.r <= 8 && f.l >= last.l) {
      last.text = `${last.text} ${f.text}`;
      last.r = Math.max(last.r, f.r);
      last.b = Math.max(last.b, f.b);
    } else {
      lines.push({ ...f });
    }
  }
  const text: BoxText[] = lines.slice(0, o.maxText).map((f) => ({ text: f.text.slice(0, 200), box: toBox(f) }));

  return { v: 1, size: { w: sizeW, h: sizeH }, scale, components, chrome, text };
}
