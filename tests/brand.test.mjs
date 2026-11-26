import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import vm from 'node:vm'
import { createRequire } from 'node:module'

const root = path.join(import.meta.dirname, '..')
const Brand = createRequire(import.meta.url)('../lib/Brand.js')
const Policy = (() => {
  const sandbox = { Date, Math, Array, Object, String, Number, RegExp, isFinite }
  vm.createContext(sandbox)
  vm.runInContext(fs.readFileSync(path.join(root, 'lib/Policy.js'), 'utf8'), sandbox)
  return sandbox
})()
const read = file => fs.readFileSync(path.join(root, file), 'utf8')
const qmlFiles = ['Panel.qml', 'Service.qml', ...fs.readdirSync(path.join(root, 'components'))
  .filter(f => f.endsWith('.qml')).map(f => 'components/' + f)]

test('icon assets are generated from Brand.iconSvg for every state', () => {
  for (const state of Brand.STATES) {
    const file = read(`assets/icons/watchout-${state}.svg`)
    assert.equal(file, Brand.iconSvg(state, {ink: 'currentColor', accent: '#b45309'}) + '\n', state)
    assert.match(file, /viewBox="0 0 24 24"/)
    assert.match(file, /stroke-width="2"/)
  }
})

test('icon states keep one silhouette and add a dot, ring or slash', () => {
  const svg = state => Brand.iconSvg(state, {ink: '#e5e7eb', accent: '#7aa2f7'})
  for (const state of Brand.STATES) assert.ok(svg(state).includes(Brand.GEOMETRY.bell), state)
  assert.doesNotMatch(svg('normal'), /circle|mask/)
  assert.match(svg('unread'), /<circle cx="19.5" cy="4.5" r="2.75" fill="#7aa2f7"\/>/)
  assert.match(svg('ask'), /stroke="#7aa2f7" stroke-width="1.5"/)
  assert.ok(svg('muted').includes(Brand.GEOMETRY.slash))
  assert.equal(Brand.iconSvg('bogus', {}), Brand.iconSvg('normal', {}))
  // Colours are sanitised: no markup can reach the data URL.
  assert.doesNotMatch(Brand.iconSvg('unread', {ink: '"/><script>', accent: 'red;x'}), /script|red;x/)
  assert.match(Brand.iconDataUrl('normal', {ink: '#ffffff'}), /^data:image\/svg\+xml;utf8,%3Csvg/)
})

test('icon state priority: muted, then prompts, then unread', () => {
  assert.equal(Brand.iconState({muted: true, unread: 3, pendingAsks: 1}), 'muted')
  assert.equal(Brand.iconState({unread: 3, pendingAsks: 1}), 'ask')
  assert.equal(Brand.iconState({unread: 3}), 'unread')
  assert.equal(Brand.iconState({}), 'normal')
})

test('bar icon uses the theme accent when it is legible, amber otherwise, never red', () => {
  const dark = Brand.barIconColors({ink: '#e5e7eb', background: '#1a1b26', accent: '#7aa2f7'})
  assert.equal(dark.accent, '#7aa2f7')
  assert.equal(dark.ink, '#e5e7eb')
  assert.equal(Brand.barIconColors({ink: '#e5e7eb', background: '#1a1b26', accent: '#1e2030'}).accent, '#fbbf24')
  assert.equal(Brand.barIconColors({ink: '#24262b', background: '#f4f4f5', accent: '#fff8e0'}).accent, '#b45309')
  // Transparent bar: the background is inferred from the ink.
  assert.equal(Brand.barIconColors({ink: '#24262b', accent: '#ffff00'}).accent, '#b45309')
  // Qt's #aarrggbb colour strings are understood.
  assert.equal(Brand.barIconColors({ink: '#ffe5e7eb', background: '#ff1a1b26', accent: '#ff7aa2f7'}).accent, '#7aa2f7')
  assert.ok(Brand.contrast('#b45309', '#f4f4f5') >= 3)
  assert.ok(Brand.contrast('#fbbf24', '#111318') >= 3)
})

test('cards label webhook deliveries and keep that through history', () => {
  const hook = {app: 'GitHub', category: 'x-watchout.webhook', summary: 'PR ready', ts: 1, key: 'n-1-1'}
  assert.equal(Policy.entrySource(hook), 'webhook')
  assert.equal(Policy.cardSourceLabel(hook), 'GitHub · Webhook')
  assert.equal(Policy.cardSourceLabel({app: 'Slack'}), 'Slack')
  assert.equal(Policy.cardSourceLabel({app: '  '}), 'System')
  assert.equal(Policy.entrySource({category: 'im.received'}), '')
  assert.equal(Policy.fromHistoryRecord(hook, '').source, 'webhook')
  assert.equal(Policy.fromHistoryRecord({app: 'x', source: '<b>'}, '').source, '')
})

test('every QML Text renders plain text and every file pins QtQuick 6.11', () => {
  for (const file of qmlFiles) {
    const src = read(file)
    assert.match(src, /^import QtQuick 6\.11$/m, file)
    const re = /(^|[\s{;:])Text\s*\{/g
    let m
    while ((m = re.exec(src))) {
      const open = src.indexOf('{', m.index)
      let depth = 0, end = open, top = ''
      for (; end < src.length; end++) {
        const ch = src[end]
        if (ch === '{') depth++
        else if (ch === '}' && --depth === 0) break
        else if (depth === 1) top += ch
      }
      const line = src.slice(0, m.index).split('\n').length
      assert.match(top, /textFormat:\s*Text\.PlainText/, `${file}:${line}`)
    }
  }
})

test('every translation key the UI asks for exists in i18n/en.json', () => {
  const en = JSON.parse(read('i18n/en.json'))
  for (const file of qmlFiles) {
    for (const [, key] of read(file).matchAll(/(?:strings|root)\.tn?\("([\w.]+)"/g))
      assert.ok(key in en, `${file}: ${key}`)
  }
  assert.equal(en.title, Brand.NAME)
  assert.equal(en.tagline, Brand.TAGLINE)
})

test('manifest carries WatchOut store metadata and keeps the legacy id', () => {
  const manifest = JSON.parse(read('manifest.json'))
  assert.equal(manifest.id, 'kudos.notifications')
  assert.equal(manifest.name, Brand.NAME)
  assert.equal(manifest.tagline, Brand.TAGLINE)
  assert.equal(manifest.description, Brand.DESCRIPTION)
  assert.match(manifest.version, /^\d+\.\d+\.\d+$/)
  assert.notEqual(manifest.version, '1.0.0')
  assert.ok(manifest.categories.length > 0)
  assert.equal(manifest.barWidget.displayName, Brand.NAME)
  assert.equal(manifest.compatibility.pluginId, manifest.id)
  for (const field of manifest.barWidget.schema) {
    assert.ok(field.key in manifest.barWidget.defaults || field.defaultValue !== undefined, field.key)
    assert.ok(field.label && field.description, field.key)
  }
})
