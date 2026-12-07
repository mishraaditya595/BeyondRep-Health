import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';

// The site follows the app's copper palette (docs/DESIGN_SYSTEM.md).
const css = readFileSync(new URL('../src/styles/global.css', import.meta.url), 'utf8');
const [dark, light] = css.split('@media (prefers-color-scheme: light)');
const token = (block, name) => (new RegExp(`${name}:\\s*(#[0-9a-f]{6})`, 'i').exec(block) || [])[1]?.toLowerCase();

test('dark tokens are the copper palette', () => {
  assert.equal(token(dark, '--canvas'), '#171513');
  assert.equal(token(dark, '--surface'), '#23211f');
  assert.equal(token(dark, '--ink'), '#f5f3f0');
  assert.equal(token(dark, '--ink-2'), '#b5aa9f');
  assert.equal(token(dark, '--performance'), '#e49160');
  assert.equal(token(dark, '--copper'), '#e49160');
  assert.equal(token(dark, '--surface-soft'), '#2d2a27');
  assert.equal(token(dark, '--border'), '#383431');
  assert.equal(token(dark, '--accent-soft'), '#382c25');
  assert.equal(token(dark, '--on-accent-soft'), '#e49160');
});

test('light tokens are the warm cream palette', () => {
  assert.equal(token(light, '--canvas'), '#f5f0ea');
  assert.equal(token(light, '--surface'), '#ffffff');
  assert.equal(token(light, '--ink'), '#2a1f18');
  assert.equal(token(light, '--ink-2'), '#6f5f54');
  assert.equal(token(light, '--performance'), '#a05228');
  assert.equal(token(light, '--surface-soft'), '#f4eee7');
  assert.equal(token(light, '--border'), '#e6dacd');
  assert.equal(token(light, '--accent-soft'), '#faebdf');
  assert.equal(token(light, '--on-accent-soft'), '#8f4a24');
});

test('the always-dark intro pins the same dark tokens', () => {
  const motion = readFileSync(new URL('../src/styles/home-motion.css', import.meta.url), 'utf8');
  for (const [cine, global] of [['--cine-canvas', '--canvas'], ['--cine-surface', '--surface'], ['--cine-ink', '--ink'], ['--cine-muted', '--ink-2'], ['--cine-border', '--border']]) {
    assert.equal(token(motion, cine), token(dark, global), cine);
  }
  assert.equal(token(motion, '--cine-light-canvas'), token(light, '--canvas'));
  assert.equal(token(motion, '--cine-light-accent'), token(light, '--performance'));
});

test('every data-backdrop in the pages is a colour the backdrop knows', () => {
  const backdrop = readFileSync(new URL('../src/scripts/backdrop.mjs', import.meta.url), 'utf8');
  const keys = /const colors = \{([^}]*)\}/.exec(backdrop)[1].split(',').map(k => k.trim());
  const pages = new URL('../src/pages/', import.meta.url).pathname;
  for (const f of readdirSync(pages).filter(n => n.endsWith('.astro'))) {
    for (const [, key] of readFileSync(join(pages, f), 'utf8').matchAll(/data-backdrop="([^"]+)"/g)) {
      assert.ok(keys.includes(key), `${f}: ${key}`);
    }
  }
});

const lum = hex => {
  const c = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255)
    .map(v => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
};
const contrast = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };

test('text pairs pass WCAG AA in both schemes', () => {
  for (const block of [dark, light]) {
    const t = n => token(block, n) ?? token(dark, n);
    for (const bg of ['--canvas', '--surface', '--surface-soft']) {
      assert.ok(contrast(t('--ink-2'), t(bg)) >= 4.5, `ink-2 on ${bg}`);
      assert.ok(contrast(t('--performance'), t(bg)) >= 4.5, `performance on ${bg}`);
    }
    assert.ok(contrast(t('--on-accent-soft'), t('--accent-soft')) >= 4.5, 'accent-soft chip');
  }
  assert.ok(contrast('#171513', '#e49160') >= 4.5, 'dark text on copper button');
  assert.ok(contrast('#ffffff', '#a05228') >= 4.5, 'white text on light copper button');
});

function files(dir) {
  return readdirSync(dir).flatMap(n => {
    const p = join(dir, n);
    return statSync(p).isDirectory() ? files(p) : [p];
  });
}

test('no lime or cool blue-grey colour is left in the site', () => {
  const old = /#(d6ff60|0b0f13|171e24|202932|a5b0b8|34404a|316946|f2f5f1|eaf0ea|d7e2d8|172b22|586e62|253d2e|0d2225|cfd8d3|a0cbab|c7ff45|b9ff60|a6ff33)|214 255 96|245, 247, 246|--lime|data-backdrop="(lime|teal)"/i;
  const root = new URL('..', import.meta.url).pathname;
  const art = ['public/concept-phones.svg', '../../docs/assets/prototype-mobile.svg', '../../docs/assets/prototype-tablet-watch.svg'];
  const hits = [...files(join(root, 'src')), ...art.map(a => join(root, a))]
    .filter(p => /\.(css|astro|mjs|ts|svg)$/.test(p))
    .filter(p => old.test(readFileSync(p, 'utf8')));
  assert.deepEqual(hits, []);
});
