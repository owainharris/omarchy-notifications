import QtQuick 6.11
import qs.Commons
import "../lib/Policy.js" as Policy

// The WatchOut color ladder, derived from a few base colors: a panel surface,
// text ink, an accent and an urgent color. Service.qml builds one for the
// Settings window (always Modern) and one for the cards and drawer (the chosen
// card style). Leave card, muted or the status inks null to derive them.
QtObject {
  id: pal

  property color surface: "#1a1b26"
  property color ink: "#c0caf5"
  property color accent: "#7aa2f7"
  property color danger: "#f7768e"
  property var card: null
  property var muted: null
  property var warn: null
  property var ok: null
  property var alt: null
  // Darken a theme accent or urgent color that is too faint on a light card.
  property bool adjustContrast: false

  readonly property bool lightSurface: Policy.luminance(surface) > 0.179
  readonly property color canvasSurface: lightSurface ? Qt.tint(surface, Util.alpha("#000000", 0.04)) : Qt.tint(surface, Util.alpha("#000000", 0.15))
  readonly property color cardSurface: card !== null && card !== undefined ? card
    : (lightSurface ? "#ffffff" : Qt.tint(surface, Util.alpha(ink, 0.04)))
  readonly property color hoverSurface: lightSurface ? Qt.tint(cardSurface, Util.alpha(ink, 0.03)) : Qt.tint(surface, Util.alpha(ink, 0.07))
  readonly property color selectedSurface: lightSurface ? Qt.tint(surface, Util.alpha(ink, 0.06)) : Qt.tint(surface, Util.alpha(ink, 0.10))
  readonly property color wellSurface: lightSurface ? Qt.tint(surface, Util.alpha(ink, 0.04)) : Qt.tint(surface, Util.alpha("#000000", 0.18))
  readonly property color peekSurface1: lightSurface ? Qt.tint(cardSurface, Util.alpha(ink, 0.04)) : Qt.tint(cardSurface, Util.alpha("#000000", 0.16))
  readonly property color peekSurface2: lightSurface ? Qt.tint(cardSurface, Util.alpha(ink, 0.08)) : Qt.tint(cardSurface, Util.alpha("#000000", 0.30))

  // Three readable ink tiers plus a disabled-only ink4.
  readonly property color ink2: muted !== null && muted !== undefined ? muted : Qt.tint(ink, Util.alpha(cardSurface, lightSurface ? 0.24 : 0.25))
  readonly property color ink3: Qt.tint(ink, Util.alpha(cardSurface, 0.36))
  readonly property color ink4: Qt.tint(ink, Util.alpha(cardSurface, 0.60))

  readonly property color hairline: Util.alpha(ink, lightSurface ? 0.08 : 0.06)
  readonly property color borderLine: Util.alpha(ink, lightSurface ? 0.12 : 0.10)
  readonly property color strongLine: Util.alpha(ink, lightSurface ? 0.20 : 0.16)

  readonly property color accentInk: adjustContrast && lightSurface && Policy.contrastRatio(accent, cardSurface) < 4.5 ? Qt.darker(accent, 1.45) : accent
  readonly property color dangerInk: adjustContrast && lightSurface && Policy.contrastRatio(danger, cardSurface) < 4.5 ? Qt.darker(danger, 1.35) : danger
  readonly property color warnInk: warn !== null && warn !== undefined ? warn : (lightSurface ? "#8a5b00" : "#e0af68")
  readonly property color okInk: ok !== null && ok !== undefined ? ok : (lightSurface ? "#286b37" : "#9ece6a")
  readonly property color altInk: alt !== null && alt !== undefined ? alt : (lightSurface ? "#6941c6" : "#bb9af7")

  // Dark ink on bright accents, white on deep ones.
  readonly property color onAccent: Policy.luminance(accentInk) > 0.179 ? (lightSurface ? "#1a1b26" : surface) : "#ffffff"
  readonly property color onDanger: Policy.luminance(dangerInk) > 0.179 ? (lightSurface ? "#1a1b26" : surface) : "#ffffff"
  readonly property color accentHover: lightSurface ? Qt.darker(accentInk, 1.08) : Qt.tint(accentInk, Util.alpha("#ffffff", 0.12))

  // Soft (14% chip), wash (6% card tint) and line (30% tinted stroke).
  readonly property color accentSoft: Qt.tint(cardSurface, Util.alpha(accentInk, 0.14))
  readonly property color accentWash: Qt.tint(cardSurface, Util.alpha(accentInk, 0.06))
  readonly property color accentLine: Qt.tint(cardSurface, Util.alpha(accentInk, 0.30))
  readonly property color dangerSoft: Qt.tint(cardSurface, Util.alpha(dangerInk, 0.14))
  readonly property color dangerWash: Qt.tint(cardSurface, Util.alpha(dangerInk, 0.06))
  readonly property color dangerLine: Qt.tint(cardSurface, Util.alpha(dangerInk, 0.30))
  readonly property color warnSoft: Qt.tint(cardSurface, Util.alpha(warnInk, 0.14))
  readonly property color warnLine: Qt.tint(cardSurface, Util.alpha(warnInk, 0.30))
  readonly property color okSoft: Qt.tint(cardSurface, Util.alpha(okInk, 0.14))
  readonly property color okLine: Qt.tint(cardSurface, Util.alpha(okInk, 0.30))
  readonly property color altSoft: Qt.tint(cardSurface, Util.alpha(altInk, 0.14))
}
