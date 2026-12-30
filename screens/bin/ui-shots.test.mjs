// Tests for ui-shots.mjs argument handling and login detection. Run with `node --test screens/bin/`.
import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, symlinkSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { parseArgs, isLoginUrl, measureBoxes, loadPlaywright } from './ui-shots.mjs';

const creds = join(mkdtempSync(join(tmpdir(), 'ui-shots-test-')), 'creds');
writeFileSync(creds, 'user\npass\n');

test('parseArgs reads url, out and a dev login url', () => {
  assert.deepEqual(parseArgs(['--url', 'http://x/', '--out', '/o', '--login-url', 'http://x/dev']), {
    url: 'http://x/', out: '/o', loginUrl: 'http://x/dev',
  });
});

test('parseArgs reads a form login with its creds file path, never the credentials', () => {
  const opts = parseArgs(['--url', 'http://x/', '--form-login', 'http://x/in', 'email', 'password', '--creds-file', creds]);
  assert.deepEqual(opts.formLogin, { url: 'http://x/in', userField: 'email', passField: 'password' });
  assert.equal(opts.credsFile, creds);
});

test('parseArgs rejects credentials on the command line and other unknown arguments', () => {
  assert.throws(() => parseArgs(['--url', 'http://x/', '--password', 'secret']), /unknown argument/);
  assert.throws(() => parseArgs(['--url', 'http://x/', '--user', 'me']), /unknown argument/);
});

test('parseArgs validates required and incomplete arguments', () => {
  assert.throws(() => parseArgs([]), /--url is required/);
  assert.throws(() => parseArgs(['--url']), /needs a value/);
  assert.throws(() => parseArgs(['--url', 'http://x/', '--form-login', 'http://x/in', 'email', 'password']), /needs --creds-file/);
  assert.throws(() => parseArgs(['--url', 'http://x/', '--form-login', 'http://x/in', 'email']), /needs <url>/);
  assert.throws(() => parseArgs(['--url', 'http://x/', '--creds-file', creds]), /only belongs/);
  assert.throws(() => parseArgs(['--url', 'http://x/', '--login-url', 'http://x/d', '--form-login', 'http://x/in', 'a', 'b', '--creds-file', creds]), /either/);
  assert.throws(() => parseArgs(['--url', 'http://x/', '--form-login', 'http://x/in', 'a', 'b', '--creds-file', '/nonexistent/creds']), /not found/);
});

test('isLoginUrl matches each login path pattern', () => {
  for (const p of ['/login', '/signin', '/sign-in', '/sign_in', '/anmelden', '/session/new', '/auth', '/auth/callback', '/login?next=/a']) {
    assert.equal(isLoginUrl(`http://x${p}`), true, p);
  }
});

test('isLoginUrl leaves ordinary pages alone', () => {
  for (const p of ['/', '/settings', '/family', '/authors', '/loginfo']) {
    assert.equal(isLoginUrl(`http://x${p}`), false, p);
  }
  assert.equal(isLoginUrl('not a url'), false);
});

test('parseArgs collects repeatable --measure selectors', () => {
  assert.deepEqual(parseArgs(['--url', 'http://x/', '--measure', '.a', '--measure', '#b > i']).measure, ['.a', '#b > i']);
  assert.throws(() => parseArgs(['--url', 'http://x/', '--measure']), /needs a value/);
});

test('measureBoxes reports the centre offset to the parent element and count 0 for no match', async () => {
  const { chromium } = await loadPlaywright();
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage();
    await page.setContent(`<body style="margin:0"><div id="box" style="position:relative;display:flex;align-items:center;justify-content:center;width:200px;height:100px">
      <i id="centred" style="width:50px;height:20px"></i></div>
      <div id="box2" style="position:relative;width:200px;height:100px"><i id="off" style="position:absolute;left:10px;top:40px;width:50px;height:20px"></i></div></body>`);
    const centred = await measureBoxes(page, '#centred');
    assert.equal(centred.count, 1);
    assert.ok(Math.abs(centred.boxes[0].centerOffsetX) <= 0.5 && Math.abs(centred.boxes[0].centerOffsetY) <= 0.5);
    assert.equal(centred.boxes[0].width, 50);
    const off = await measureBoxes(page, '#off');
    assert.ok(Math.abs(off.boxes[0].centerOffsetX - (10 + 25 - 100)) <= 0.5);
    assert.ok(Math.abs(off.boxes[0].centerOffsetY) <= 0.5);
    const shifted = await measureBoxes(page, '#nope');
    assert.deepEqual(shifted, { count: 0, boxes: [] });
    await page.setContent(`<body style="margin:0"><div style="position:relative;width:400px;height:200px">
      <div style="display:flex;align-items:center;justify-content:center;width:200px;height:100px;margin-left:150px;margin-top:70px">
      <i id="inStatic" style="width:50px;height:20px"></i></div></div></body>`);
    const inStatic = await measureBoxes(page, '#inStatic');
    assert.ok(Math.abs(inStatic.boxes[0].centerOffsetX) <= 0.5 && Math.abs(inStatic.boxes[0].centerOffsetY) <= 0.5);
  } finally {
    await browser.close();
  }
});

test('main runs when the script is called through a symlinked directory', () => {
  const link = join(mkdtempSync(join(tmpdir(), 'ui-shots-link-')), 'bin');
  symlinkSync(fileURLToPath(new URL('.', import.meta.url)), link);
  const res = spawnSync('node', [join(link, 'ui-shots.mjs')], { encoding: 'utf8' });
  assert.match(res.stdout + res.stderr, /--url is required/);
});
