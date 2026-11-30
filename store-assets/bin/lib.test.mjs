import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fontFormat, pickIphoneColor, outputRoot, sourceKeyFor, framelessPart, sceneFormats, formatScenes, formatSizeProblem, framelessOverrides } from './lib.mjs';

test('fontFormat maps extensions to CSS format hints', () => {
  assert.equal(fontFormat('a/b.woff2'), 'woff2');
  assert.equal(fontFormat('a/b.woff'), 'woff');
  assert.equal(fontFormat('a/B.TTF'), 'truetype');
  assert.equal(fontFormat('a/b.otf'), 'opentype');
  assert.throws(() => fontFormat('a/b.eot'));
});

test('pickIphoneColor: explicit > background lookup > first valid color', () => {
  const args = { byBackground: { '#f7f7f7': 'Black', '#04081f': 'Silver' }, validColors: ['Black', 'Silver'] };
  assert.equal(pickIphoneColor({ ...args, explicit: 'Silver', background: '#f7f7f7' }), 'Silver');
  assert.equal(pickIphoneColor({ ...args, explicit: null, background: '#04081f' }), 'Silver');
  assert.equal(pickIphoneColor({ ...args, explicit: null, background: '#abcdef' }), 'Black');
});

test('outputRoot defaults and honours output_dir', () => {
  assert.equal(outputRoot('/p', {}), '/p/native/store-assets/generated');
  assert.equal(outputRoot('/p', { output_dir: '.store-assets/generated' }), '/p/.store-assets/generated');
});

const cfg = (scenes) => ({ formats: { 'ios-6.9': {}, 'ios-ipad-13': {}, mac: {} }, scenes });

test('formatSizeProblem pins mac to 2880x1800 and leaves other formats alone', () => {
  assert.equal(formatSizeProblem('mac', { width: 2880, height: 1800 }), null);
  assert.match(formatSizeProblem('mac', { width: 2560, height: 1600 }), /requires 2880x1800/);
  assert.equal(formatSizeProblem('ios-6.9', { width: 1, height: 1 }), null);
});

test('sourceKeyFor: mac and iPad read their own source field', () => {
  assert.equal(sourceKeyFor('mac'), 'source_mac');
  assert.equal(sourceKeyFor('ios-ipad-13'), 'source_ipad');
  assert.equal(sourceKeyFor('ios-6.9'), 'source');
});

test('scene without source_mac is skipped for mac, others render everywhere', () => {
  const config = cfg([
    { id: 'a', source: {}, source_mac: {} },
    { id: 'b', source: {} },
  ]);
  assert.deepEqual(formatScenes(config, 'mac').map((e) => e.scene.id), ['a']);
  assert.deepEqual(formatScenes(config, 'ios-6.9').map((e) => e.scene.id), ['a', 'b']);
});

test('explicit scene formats win over the source_mac default', () => {
  const config = cfg([{ id: 'a', formats: ['ios-6.9'], source_mac: {} }]);
  assert.deepEqual(sceneFormats(config.scenes[0], config), ['ios-6.9']);
});

test('combo scene renders front-only for mac: source_mac comes from combo.front', () => {
  const front = { source: { de: {} }, source_mac: { de: {} } };
  const scene = { id: 'h', layout: 'combo', combo: { front, back: {} } };
  assert.equal(framelessPart(scene), front);
  assert.deepEqual(sceneFormats(scene, cfg([scene])), ['ios-6.9', 'ios-ipad-13', 'mac']);
  const noMac = { id: 'h', layout: 'combo', combo: { front: { source: {} }, back: { source_mac: {} } } };
  assert.ok(!sceneFormats(noMac, cfg([noMac])).includes('mac'));
});

test('mac-only substitute scene (only source_mac) renders for mac alone', () => {
  const config = cfg([{ id: 'm', source_mac: {} }, { id: 'p', source: {} }]);
  assert.deepEqual(sceneFormats(config.scenes[0], config), ['mac']);
  assert.deepEqual(formatScenes(config, 'ios-6.9').map((e) => e.scene.id), ['p']);
  assert.deepEqual(formatScenes(config, 'mac').map((e) => e.scene.id), ['m']);
});

test('scene_order leads with the listed scenes and renumbers file ids; other formats keep config order', () => {
  const config = {
    ...cfg([
      { id: '01-hero', source: {}, source_mac: {} },
      { id: '02-list', source: {}, source_mac: {} },
      { id: '03-plan', source: {}, source_mac: {} },
    ]),
    format_options: { mac: { scene_order: ['03-plan', '01-hero'] } },
  };
  assert.deepEqual(
    formatScenes(config, 'mac').map((e) => [e.scene.id, e.fileId]),
    [['03-plan', '01-plan'], ['01-hero', '02-hero'], ['02-list', '03-list']],
  );
  assert.deepEqual(formatScenes(config, 'ios-6.9').map((e) => e.fileId), ['01-hero', '02-list', '03-plan']);
});

test('scene_order ignores scenes the format skips', () => {
  const config = {
    ...cfg([{ id: 'a', source: {}, source_mac: {} }, { id: 'b', source: {} }]),
    format_options: { mac: { scene_order: ['b', 'a'] } },
  };
  assert.deepEqual(formatScenes(config, 'mac').map((e) => e.fileId), ['01-a']);
});

test('framelessOverrides: on iPad the scene value beats format_options', () => {
  const config = { format_options: { 'ios-ipad-13': { width_pct: 70, top_pct: 30 } } };
  assert.deepEqual(
    framelessOverrides(config, { id: 'ios-ipad-13' }, { ipad_width_pct: 80, ipad_top_pct: 40 }),
    { widthPct: 80, topPct: 40 },
  );
});

test('framelessOverrides: mac ignores scene ipad_* keys and uses format_options.mac', () => {
  const config = { format_options: { mac: { width_pct: 90, top_pct: 35 } } };
  assert.deepEqual(
    framelessOverrides(config, { id: 'mac' }, { ipad_width_pct: 80, ipad_top_pct: 40 }),
    { widthPct: 90, topPct: 35 },
  );
});
