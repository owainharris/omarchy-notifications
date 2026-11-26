// Regenerates assets/icons/*.svg from lib/Brand.js: node tools/gen-icons.mjs
// watchout-<family>-<state>.svg for every family, plus watchout-<state>.svg for
// the default bell so existing references keep working.
import fs from 'node:fs'
import path from 'node:path'
import { createRequire } from 'node:module'

const Brand = createRequire(import.meta.url)('../lib/Brand.js')
const dir = path.join(import.meta.dirname, '..', 'assets', 'icons')
const colors = { ink: 'currentColor', accent: '#b45309' }
for (const state of Brand.STATES) {
  fs.writeFileSync(path.join(dir, `watchout-${state}.svg`), Brand.iconSvg(state, colors, Brand.DEFAULT_FAMILY) + '\n')
  for (const family of Brand.FAMILIES)
    fs.writeFileSync(path.join(dir, `watchout-${family}-${state}.svg`), Brand.iconSvg(state, colors, family) + '\n')
}
