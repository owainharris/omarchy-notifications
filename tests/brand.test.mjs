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

test('icon assets are generated from Brand.iconSvg for every family and state', () => {
  const colors = {ink: 'currentColor', accent: '#b45309'}
  assert.deepEqual([...Brand.FAMILIES], ['bell', 'eye', 'radar'])
  for (const family of Brand.FAMILIES) {
    for (const state of Brand.STATES) {
      const name = `watchout-${family}-${state}`
      const file = read(`assets/icons/${name}.svg`)
      assert.equal(file, Brand.iconSvg(state, colors, family) + '\n', name + ' is stale: run node tools/gen-icons.mjs')
      assert.match(file, /viewBox="0 0 24 24"/, name)
      assert.match(file, /stroke-width="2"/, name)
      if (state === 'normal' || state === 'muted') assert.match(file, /currentColor/, name)
    }
  }
  // The unprefixed assets stay the default bell, so existing references keep working.
  for (const state of Brand.STATES) {
    assert.equal(read(`assets/icons/watchout-${state}.svg`), read(`assets/icons/watchout-bell-${state}.svg`), state)
    assert.equal(Brand.iconSvg(state, colors), Brand.iconSvg(state, colors, 'bell'), state)
  }
})

test('every family keeps one silhouette and adds the same dot, ring or slash', () => {
  const marks = {
    bell: Brand.GEOMETRY.bell,
    eye: Brand.GEOMETRY.eye,
    radar: Brand.GEOMETRY.sweep
  }
  for (const family of Brand.FAMILIES) {
    const svg = state => Brand.iconSvg(state, {ink: '#e5e7eb', accent: '#7aa2f7'}, family)
    for (const state of Brand.STATES) assert.ok(svg(state).includes(marks[family]), `${family} ${state}`)
    // Families differ only in the mark: no family draws another's.
    for (const other of Brand.FAMILIES) if (other !== family) assert.ok(!svg('normal').includes(marks[other]), `${family} has ${other}`)
    assert.doesNotMatch(svg('normal'), /mask|#7aa2f7/, family)
    assert.match(svg('normal'), /stroke="#e5e7eb"/, family)
    assert.match(svg('unread'), /<circle cx="19.5" cy="4.5" r="2.75" fill="#7aa2f7"\/>/, family)
    assert.doesNotMatch(svg('unread'), /#e5e7eb/, `${family} unread is all accent`)
    assert.match(svg('ask'), /<circle cx="19.5" cy="4.5" r="4.25" fill="none" stroke="#7aa2f7" stroke-width="1.5"\/>/, family)
    assert.match(svg('muted'), new RegExp('<path d="' + Brand.GEOMETRY.slash + '" stroke="#e5e7eb" stroke-width="2"'), family)
    assert.match(svg('muted'), /mask="url\(#m\)"/, family)
    // Whole-pixel 2px strokes: circles sit on integer radii so their edges land on pixels.
    for (const [, r] of svg('normal').matchAll(/<circle cx="12" cy="12" r="([\d.]+)" fill="none"/g)) assert.ok(Number.isInteger(Number(r)), `${family} r=${r}`)
  }
  assert.equal(Brand.iconSvg('bogus', {}), Brand.iconSvg('normal', {}))
  assert.equal(Brand.iconSvg('normal', {}, 'bogus'), Brand.iconSvg('normal', {}, 'bell'))
  // Colours and families are sanitised: no markup can reach the data URL.
  assert.doesNotMatch(Brand.iconSvg('unread', {ink: '"/><script>', accent: 'red;x'}, 'eye'), /script|red;x/)
  assert.doesNotMatch(Brand.iconSvg('unread', {}, '"><script>'), /script/)
  assert.match(Brand.iconDataUrl('normal', {ink: '#ffffff'}), /^data:image\/svg\+xml;utf8,%3Csvg/)
  assert.notEqual(Brand.iconDataUrl('normal', {ink: '#ffffff'}, 'radar'), Brand.iconDataUrl('normal', {ink: '#ffffff'}, 'eye'))
})

test('icon family names are normalised with bell as the default', () => {
  assert.equal(Brand.iconFamily('Eye'), 'eye')
  assert.equal(Brand.iconFamily(' radar '), 'radar')
  assert.equal(Brand.iconFamily(''), 'bell')
  assert.equal(Brand.iconFamily(undefined), 'bell')
  assert.equal(Brand.iconFamily('rocket'), 'bell')
  for (const family of Brand.FAMILIES) assert.ok(Brand.FAMILY_LABELS[family], family)
  // Policy keeps the same list, since it cannot import Brand.js in QML.
  assert.equal(Policy.normalizeDesign({}).barIcon, 'bell')
  for (const family of Brand.FAMILIES) assert.equal(Policy.normalizeDesign({barIcon: family.toUpperCase()}).barIcon, family)
  assert.equal(Policy.normalizeDesign({barIcon: '<b>'}).barIcon, 'bell')
  assert.equal(Policy.normalizePolicy({design: {barIcon: 'radar'}}).design.barIcon, 'radar')
})

test('the bar widget and settings draw the chosen family or the uploaded icon', () => {
  const panel = read('Panel.qml')
  assert.match(panel, /Brand\.barIconSource\(root\.barIconState, root\.barIconColors, root\.svc \? root\.svc\.design : null\)/)
  const settings = read('components/SettingsWindow.qml')
  assert.match(settings, /designField\("barIcon"/)
  assert.match(settings, /source: Brand\.barIconSource\(iconState, win\.barPreviewColors, win\.d\)/)
  // Reset appearance keeps the icon, the upload and drawer layout the user picked.
  assert.match(read('Service.qml'), /normalizeDesign\(\{ barIcon: design\.barIcon, customIcon: design\.customIcon, drawerLayout: design\.drawerLayout \}\)/)
})

test('"custom" needs an uploaded icon in the state folder', () => {
  const icon = '/home/me/.local/state/kudos-notifications/bar-icon-0123456789ab.svg'
  assert.deepEqual([Policy.normalizeDesign({barIcon: 'custom'}).barIcon, Policy.normalizeDesign({barIcon: 'custom'}).customIcon], ['bell', ''])
  const d = Policy.normalizeDesign({barIcon: 'custom', customIcon: icon})
  assert.deepEqual([d.barIcon, d.customIcon], ['custom', icon])
  // Only files bin/bar-icon-import names are accepted.
  for (const bad of ['/etc/passwd', 'bar-icon-0123456789ab.svg', '/tmp/bar-icon-0123456789ab.gif', '/tmp/x/bar-icon-zz23456789ab.png'])
    assert.equal(Policy.normalizeDesign({barIcon: 'custom', customIcon: bad}).barIcon, 'bell', bad)
  // A family pick keeps the upload so Custom can be picked again.
  assert.deepEqual([Policy.normalizeDesign({barIcon: 'eye', customIcon: icon}).barIcon, Policy.normalizeDesign({barIcon: 'eye', customIcon: icon}).customIcon], ['eye', icon])
  assert.equal(Brand.barIconSource('unread', {}, d), 'file://' + icon)
  assert.match(Brand.barIconSource('unread', {}, {barIcon: 'eye', customIcon: icon}), /^data:image\/svg\+xml/)
  assert.ok(Brand.isCustomIconPath(icon) && !Brand.isCustomIconPath('/etc/passwd'))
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

test('webhook deliveries are tagged as such and keep that through history', () => {
  const hook = {app: 'GitHub', category: 'x-watchout.webhook', summary: 'PR ready', ts: 1, key: 'n-1-1'}
  assert.equal(Policy.entrySource(hook), 'webhook')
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
