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
});

test('light tokens are the warm cream palette', () => {
  assert.equal(token(light, '--canvas'), '#f5f0ea');
  assert.equal(token(light, '--surface'), '#ffffff');
  assert.equal(token(light, '--ink'), '#2a1f18');
  assert.equal(token(light, '--ink-2'), '#6f5f54');
  assert.equal(token(light, '--performance'), '#a05228');
});

function files(dir) {
  return readdirSync(dir).flatMap(n => {
    const p = join(dir, n);
    return statSync(p).isDirectory() ? files(p) : [p];
  });
}

test('no lime or cool blue-grey colour is left in the site', () => {
  const old = /#(d6ff60|0b0f13|171e24|a5b0b8|34404a|316946|f2f5f1|172b22|586e62)|214 255 96|--lime|data-backdrop="lime"/i;
  const root = new URL('..', import.meta.url).pathname;
  const hits = [...files(join(root, 'src')), join(root, 'public/concept-phones.svg')]
    .filter(p => /\.(css|astro|mjs|ts|svg)$/.test(p))
    .filter(p => old.test(readFileSync(p, 'utf8')));
  assert.deepEqual(hits, []);
});
