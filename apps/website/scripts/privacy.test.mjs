import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';

// The privacy page must match what the app on main does with health data
// (docs/HEALTH_DATA.md, ADR-0024 and its 2026-12-14 amendment, ADR-0012
// decision 4): widgets and watches keep today's summaries on the user's own
// devices, and Android reads Health Connect in the background for them.
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const page = read('../src/pages/privacy.astro');
const inputs = read('../../../docs/PRIVACY_POLICY_INPUTS.md');
const manifest = read('../../mobile/android/app/src/main/AndroidManifest.xml');

const section = (heading, next) => {
  const start = page.indexOf(`<h2>${heading}</h2>`);
  const end = page.indexOf(`<h2>${next}</h2>`, start);
  assert.ok(start >= 0 && end > start, `missing section ${heading}`);
  return page.slice(start, end);
};

test('the page no longer says health values are never stored or never leave the phone', () => {
  assert.doesNotMatch(page, /never written to disk/i);
  assert.doesNotMatch(page, /never leave your phone and are never saved/i);
  assert.doesNotMatch(page, /Health data stays on your phone/i);
});

test('no page says health values are never saved or stay on the phone', () => {
  const dir = new URL('../src/pages/', import.meta.url);
  for (const name of readdirSync(dir).filter((f) => f.endsWith('.astro'))) {
    const text = readFileSync(new URL(name, dir), 'utf8');
    assert.doesNotMatch(text, /never (saved|written) to disk/i, name);
    assert.doesNotMatch(text, /(Health Connect data|These) stay on your phone/i, name);
  }
});

test('the health section says what the watches read and what disconnecting does', () => {
  const health = section('Apple Health and Health Connect', 'Service providers');
  assert.match(health, /Apple Watch also reads today/i);
  assert.match(health, /If you disconnect health, the watch stops getting new values/i);
});

test('the health section explains the widget and watch copies', () => {
  const health = section('Apple Health and Health Connect', 'Service providers');
  assert.match(health, /widget/i);
  assert.match(health, /watch/i);
  assert.match(health, /midnight/i);
  assert.match(health, /sign out/i);
  assert.match(health, /background/i);
});

test('the retention table gives a lifetime for the summaries kept for widgets and watches', () => {
  const keep = section('How long we keep data', 'This website and emails you send us');
  const row = keep.split('\n').find((line) => /Apple Health and Health Connect/.test(line));
  assert.ok(row, 'no retention row for health values');
  assert.doesNotMatch(row, /<td>Not kept<\/td>/);
  assert.match(row, /midnight/i);
});

test('the policy inputs do not deny the background read the app declares', () => {
  assert.match(manifest, /READ_HEALTH_DATA_IN_BACKGROUND/);
  assert.doesNotMatch(inputs, /No background read\./);
  assert.doesNotMatch(inputs, /no background read permission/);
});
