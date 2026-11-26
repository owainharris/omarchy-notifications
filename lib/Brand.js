// WatchOut brand: name, copy, and the bar icon.
//
// The icon is concept B from issue #4: a bell with a lightning-bolt clapper,
// drawn on a 24px grid with a 2px stroke on whole pixels so it stays crisp at
// 16, 20 and 24px. Every state keeps the same silhouette:
//   normal  neutral ink
//   unread  theme accent + a filled dot (so colour is never the only signal)
//   ask     theme accent + a dot inside a ring (a prompt is waiting for you)
//   muted   muted ink + a slash
// The dot and slash cut a gap out of the bell with a mask, so they read on any
// background. assets/icons/*.svg are generated from iconSvg() and checked by
// tests/brand.test.mjs.

var NAME = "WatchOut"
var TAGLINE = "Beyond notifications."
var DESCRIPTION = "An extensible notification center for Omarchy that turns incoming events into actions, from clipboard and AI handoffs to webhooks and custom scripts."

var GEOMETRY = {
  bell: "M5 15h14l-2-3V9a5 5 0 0 0-10 0v3z",
  hanger: "M12 2v2",
  bolt: "M14 16.5 8.5 20.5H12L10 23.5l5.5-4.25H12z",
  dot: { cx: 19.5, cy: 4.5, r: 2.75 },
  ring: { cx: 19.5, cy: 4.5, r: 4.25 },
  slash: "M3.5 3.5l17 17"
}
var STATES = ["normal", "unread", "ask", "muted"]
// Amber fallbacks from the issue, used when the theme accent is too faint on the bar.
var AMBER_ON_LIGHT = "#b45309"
var AMBER_ON_DARK = "#fbbf24"

function iconState(opts) {
  var o = opts || {}
  if (o.muted) return "muted"
  if (Number(o.pendingAsks || 0) > 0) return "ask"
  if (Number(o.unread || 0) > 0) return "unread"
  return "normal"
}

function cleanColor(value, fallback) {
  var text = String(value === undefined || value === null ? "" : value).trim().toLowerCase()
  if (/^#[0-9a-f]{6}$/.test(text)) return text
  if (/^#[0-9a-f]{8}$/.test(text)) return "#" + text.slice(3) // Qt's #aarrggbb
  if (text === "currentcolor") return "currentColor"
  return fallback
}

// ink: bell colour; accent: dot / ring colour. Unread and ask draw the bell in the
// accent too, so the whole mark lights up.
function iconSvg(state, colors) {
  var c = colors || {}
  var s = STATES.indexOf(state) >= 0 ? state : "normal"
  var ink = cleanColor(c.ink, "currentColor")
  var accent = cleanColor(c.accent, AMBER_ON_LIGHT)
  var markInk = (s === "unread" || s === "ask") ? accent : ink
  var g = GEOMETRY
  var cut = ""
  var extra = ""
  if (s === "unread" || s === "ask") {
    var cutR = (s === "ask" ? g.ring.r + 1.5 : g.dot.r + 1.5)
    cut = '<circle cx="' + g.dot.cx + '" cy="' + g.dot.cy + '" r="' + cutR + '" fill="#000"/>'
    extra = '<circle cx="' + g.dot.cx + '" cy="' + g.dot.cy + '" r="' + (s === "ask" ? 2.25 : g.dot.r) + '" fill="' + accent + '"/>'
    if (s === "ask")
      extra += '<circle cx="' + g.ring.cx + '" cy="' + g.ring.cy + '" r="' + g.ring.r + '" fill="none" stroke="' + accent + '" stroke-width="1.5"/>'
  } else if (s === "muted") {
    cut = '<path d="' + g.slash + '" stroke="#000" stroke-width="5" stroke-linecap="round"/>'
    extra = '<path d="' + g.slash + '" stroke="' + ink + '" stroke-width="2" stroke-linecap="round"/>'
  }
  var mask = cut
    ? '<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="24" height="24"><rect width="24" height="24" fill="#fff"/>' + cut + '</mask>'
    : ""
  return '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">'
    + mask
    + '<g' + (mask ? ' mask="url(#m)"' : '') + '>'
    + '<path d="' + g.bell + '" fill="none" stroke="' + markInk + '" stroke-width="2" stroke-linejoin="round"/>'
    + '<path d="' + g.hanger + '" fill="none" stroke="' + markInk + '" stroke-width="2" stroke-linecap="round"/>'
    + '<path d="' + g.bolt + '" fill="' + markInk + '"/>'
    + '</g>' + extra + '</svg>'
}

function iconDataUrl(state, colors) {
  return "data:image/svg+xml;utf8," + encodeURIComponent(iconSvg(state, colors))
}

function channel(v) {
  v = v / 255
  return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
}
function luminance(hex) {
  var h = cleanColor(hex, "")
  if (!/^#[0-9a-f]{6}$/.test(h)) return 0
  return 0.2126 * channel(parseInt(h.slice(1, 3), 16)) + 0.7152 * channel(parseInt(h.slice(3, 5), 16)) + 0.0722 * channel(parseInt(h.slice(5, 7), 16))
}
function contrast(a, b) {
  var la = luminance(a), lb = luminance(b)
  return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05)
}

// Colours for the bar icon. ink is the bar's own text colour; background is the
// bar fill, or empty when the bar is transparent (then the ink's opposite is assumed).
// The accent must reach 3:1 against the bar or the amber fallback is used.
function barIconColors(opts) {
  var o = opts || {}
  var ink = cleanColor(o.ink, "#e5e7eb")
  var darkBar = luminance(ink) > 0.4
  var bg = cleanColor(o.background, "") || (darkBar ? "#111318" : "#f4f4f5")
  var accent = cleanColor(o.accent, "")
  if (!accent || contrast(accent, bg) < 3) accent = darkBar ? AMBER_ON_DARK : AMBER_ON_LIGHT
  return { ink: ink, accent: accent, muted: ink }
}

if (typeof module !== "undefined") module.exports = { NAME, TAGLINE, DESCRIPTION, GEOMETRY, STATES, iconState, iconSvg, iconDataUrl, contrast, barIconColors }
