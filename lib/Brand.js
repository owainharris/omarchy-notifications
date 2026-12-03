// WatchOut brand: name, copy, and the bar icon.
//
// The bar icon comes in the three families proposed in issue #4, all drawn on a
// 24px grid with 2px strokes on whole pixels so they stay crisp at 16, 20 and 24px:
//   bell   concept B (default): a bell with a lightning-bolt clapper
//   eye    concept A: an eye with a lightning-bolt pupil
//   radar  concept C: a radar ring with a sweep and a signal point
// Every family keeps one silhouette across the four states:
//   normal  neutral ink
//   unread  theme accent + a filled dot (so colour is never the only signal)
//   ask     theme accent + a dot inside a ring (a prompt is waiting for you)
//   muted   muted ink + a slash
// The dot and slash cut a gap out of the mark with a mask, so they read on any
// background. assets/icons/*.svg are generated from iconSvg() by
// tools/gen-icons.mjs and checked by tests/brand.test.mjs.

var NAME = "WatchOut"
var TAGLINE = "Notifications of tomorrow"
var DESCRIPTION = "Turn incoming webhooks and desktop notifications into automated actions. Capture a sample payload, map its fields to a notification, and match rules by sender, urgency or text. Have AI explain a failed build, run a local script, copy a field to your clipboard, or forward the event to another webhook. Receive events locally or use Tailscale Funnel for public HTTPS delivery. The drawer groups alerts by app and lets you reply, snooze or approve requests inline."

var GEOMETRY = {
  bell: "M5 15h14l-2-3V9a5 5 0 0 0-10 0v3z",
  hanger: "M12 2v2",
  bolt: "M14 16.5 8.5 20.5H12L10 23.5l5.5-4.25H12z",
  eye: "M2 12c2.5-4.5 6-7 10-7s7.5 2.5 10 7c-2.5 4.5-6 7-10 7s-7.5-2.5-10-7z",
  pupil: "M13 8 9.25 12.6h2.5L11 16l3.75-4.6h-2.5z",
  radar: { cx: 12, cy: 12, r: 9 },
  radarInner: { cx: 12, cy: 12, r: 5 },
  sweep: "M12 12l5.5-5.5",
  blip: { cx: 12, cy: 12, r: 2 },
  dot: { cx: 19.5, cy: 4.5, r: 2.75 },
  ring: { cx: 19.5, cy: 4.5, r: 4.25 },
  slash: "M3.5 3.5l17 17"
}
var STATES = ["normal", "unread", "ask", "muted"]
var FAMILIES = ["bell", "eye", "radar"]
var FAMILY_LABELS = { bell: "Bell", eye: "Eye", radar: "Radar" }
var DEFAULT_FAMILY = "bell"

function iconFamily(value) {
  var f = String(value === undefined || value === null ? "" : value).trim().toLowerCase()
  return FAMILIES.indexOf(f) >= 0 ? f : DEFAULT_FAMILY
}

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

function circle(c, attrs) {
  return '<circle cx="' + c.cx + '" cy="' + c.cy + '" r="' + c.r + '" ' + attrs + '/>'
}

// The mark itself, without state decoration, in one ink.
function markSvg(family, ink) {
  var g = GEOMETRY
  var line = 'fill="none" stroke="' + ink + '" stroke-width="2"'
  if (family === "eye")
    return '<path d="' + g.eye + '" ' + line + ' stroke-linejoin="round"/>'
      + '<path d="' + g.pupil + '" fill="' + ink + '"/>'
  if (family === "radar")
    return circle(g.radar, line)
      + circle(g.radarInner, line + ' stroke-opacity=".5"')
      + '<path d="' + g.sweep + '" ' + line + ' stroke-linecap="round"/>'
      + circle(g.blip, 'fill="' + ink + '"')
  return '<path d="' + g.bell + '" ' + line + ' stroke-linejoin="round"/>'
    + '<path d="' + g.hanger + '" ' + line + ' stroke-linecap="round"/>'
    + '<path d="' + g.bolt + '" fill="' + ink + '"/>'
}

// ink: mark colour; accent: dot / ring colour. Unread and ask draw the mark in the
// accent too, so the whole icon lights up. family: bell (default), eye or radar.
function iconSvg(state, colors, family) {
  var c = colors || {}
  var s = STATES.indexOf(state) >= 0 ? state : "normal"
  var f = iconFamily(family)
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
    + markSvg(f, markInk)
    + '</g>' + extra + '</svg>'
}

function iconDataUrl(state, colors, family) {
  return "data:image/svg+xml;utf8," + encodeURIComponent(iconSvg(state, colors, family))
}

// An uploaded bar icon lives in WatchOut's state folder as
// bar-icon-<12 hex>.png|svg (bin/bar-icon-import checks and names it).
function isCustomIconPath(path) {
  return /^\/[^\0]*\/bar-icon-[0-9a-f]{12}\.(png|svg)$/.test(String(path || ""))
}

// The bar icon to draw for `design` (policy.design): the uploaded image when
// "custom" is picked, else the chosen family drawn for `state`. An uploaded
// image is the same in every state; callers mark unread/ask and muted on it.
function barIconSource(state, colors, design) {
  var d = design || {}
  if (d.barIcon === "custom" && isCustomIconPath(d.customIcon)) return "file://" + encodeURI(String(d.customIcon))
  return iconDataUrl(state, colors, d.barIcon)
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

if (typeof module !== "undefined") module.exports = { NAME, TAGLINE, DESCRIPTION, GEOMETRY, STATES, FAMILIES, FAMILY_LABELS, DEFAULT_FAMILY, iconFamily, iconState, iconSvg, iconDataUrl, isCustomIconPath, barIconSource, contrast, barIconColors }
