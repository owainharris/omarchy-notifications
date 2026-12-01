import QtQuick 6.11
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "../lib/Policy.js" as Policy

// macOS-style notification group as a physical deck of cards.
// - 1 item: renders directly as a single NotificationCard.
// - 2+ items: front card with up to 2 peeking layers stepped +8 / +16 px below
//   and inset 8 / 16 px. Clicking the deck asks the drawer to drill into it
//   (Panel.qml shows only that group, cascading its cards in).
Item {
  id: root
  readonly property color themeSurface: service ? service.surface : Commons.Color.popups.background
  readonly property color themeInk: service ? service.ink : Commons.Color.popups.text
  readonly property color themeOnAccent: service ? service.onAccent : Commons.Color.background
  readonly property color themeDangerInk: service ? service.dangerInk : Commons.Color.urgent
  readonly property color themeAccentInk: service ? service.accentInk : Commons.Color.accent
  readonly property color cardSurface: service ? service.cardSurface : themeSurface
  readonly property color peekSurface1: service ? service.peekSurface1 : Qt.darker(cardSurface, 1.10)
  readonly property color peekSurface2: service ? service.peekSurface2 : Qt.darker(cardSurface, 1.20)
  readonly property bool lightSurface: service ? service.lightSurface : false
  readonly property color hairline: service ? service.hairline : Util.alpha(themeInk, 0.06)

  property var group: ({ items: [] })
  property var service: null
  property var strings: null
  property double now: Date.now()
  property double readMark: 0
  property bool showBody: true

  signal focusRequested()
  signal clearGroupRequested(string groupKey)
  signal clearItemRequested(string key)
  signal snoozeRequested(var keys, int minutes)
  signal muteAppRequested(string appKey, string appName)
  signal actionTriggered(string key, string actionId)
  signal replySubmitted(string key, string text)
  signal openItemRequested(var entry)

  readonly property var items: (group && group.items && group.items.length !== undefined) ? group.items : []
  readonly property int count: items.length
  readonly property bool isStack: count > 1
  readonly property var topItem: count > 0 ? items[0] : ({})
  readonly property real cardRadius: Style.space(service && service.cardRadiusPt !== undefined ? service.cardRadiusPt : 12)
  readonly property int peekLayers: Math.min(2, Math.max(0, count - 1))
  readonly property real peekStep: Style.space(6)
  readonly property real peekInset: Style.space(10)
  readonly property bool floating: !!service && service.showDrawerBackground === false

  // ---- distinct card entrance matching Open animation setting (Fan | Slide | Scale | None)
  readonly property string animMode: service ? service.openAnimation : "Fan"
  // Slide and Scale come in from the edge the drawer opens on; full screen scales from the middle.
  readonly property string drawerLayout: service && service.drawerLayout ? service.drawerLayout : "Right"
  readonly property real slideDir: drawerLayout === "Left" ? -1 : 1
  readonly property real scaleOriginX: drawerLayout === "Left" ? 0 : drawerLayout === "Full screen" ? width / 2 : width
  function motion(ms) { return service && typeof service.motion === "function" ? service.motion(ms) : Style.duration(ms) }
  property int cardIndex: 0
  property real reveal: 1
  opacity: Math.min(1, reveal * 1.35)
  transform: [
    Scale {
      origin.x: root.animMode === "Scale" ? root.scaleOriginX : root.width / 2
      origin.y: 0
      xScale: root.animMode === "Scale" ? (0.82 + 0.18 * root.reveal)
            : (root.animMode === "Fan" ? (0.90 + 0.10 * root.reveal) : 1)
      yScale: root.animMode === "Scale" ? (0.82 + 0.18 * root.reveal)
            : (root.animMode === "Fan" ? (0.90 + 0.10 * root.reveal) : 1)
    },
    Rotation {
      origin.x: root.width / 2
      origin.y: 0
      angle: root.animMode === "Fan"
        ? ((root.cardIndex === 0 ? 0 : (root.cardIndex % 2 === 1 ? -1.4 : 1.4)) * (1 - root.reveal))
        : 0
    },
    Translate {
      x: root.animMode === "Slide" ? root.slideDir * Style.space(110) * (1 - root.reveal) : 0
      y: root.animMode === "Fan"
        ? -(Style.space(22) + Math.min(root.cardIndex, 5) * Style.space(38)) * (1 - root.reveal)
        : 0
    }
  ]
  function play(index, step) {
    cardIndex = index
    revealAnim.stop()
    if (root.animMode === "None") { reveal = 1; return }
    revealPause.duration = root.motion(Policy.fanDelay(index, step))
    revealNumAnim.duration = root.motion(root.animMode === "Fan" ? 260 : 210)
    revealNumAnim.easing.type = Easing.OutQuart
    reveal = 0
    revealAnim.start()
  }
  function settle() { revealAnim.stop(); reveal = 1 }
  SequentialAnimation {
    id: revealAnim
    PauseAnimation { id: revealPause; duration: 0 }
    NumberAnimation {
      id: revealNumAnim
      target: root
      property: "reveal"
      from: 0
      to: 1
      duration: 320
      easing.type: Easing.OutBack
      easing.overshoot: 0.45
    }
  }

  implicitHeight: root.isStack ? collapsedWrap.implicitHeight : singleCard.implicitHeight
  height: implicitHeight

  // --------------------------------------------------- Collapsed stack view
  Item {
    id: collapsedWrap
    anchors.left: parent.left
    anchors.right: parent.right
    visible: root.isStack
    implicitHeight: frontCard.implicitHeight + root.peekLayers * root.peekStep

    // Recessed unstroked peeking layers (back to front): darken behind front card for depth without triple outlines.
    Repeater {
      model: root.peekLayers
      Rectangle {
        required property int index
        readonly property int depth: root.peekLayers - index
        x: root.peekInset * depth
        y: root.peekStep * depth
        z: 3 - depth
        width: Math.max(Style.space(60), collapsedWrap.width - 2 * root.peekInset * depth)
        height: frontCard.implicitHeight
        radius: root.cardRadius
        color: depth === 1 ? root.peekSurface1 : root.peekSurface2
        border.width: root.lightSurface ? 1 : 0
        border.color: root.hairline
      }
    }

    NotificationCard {
      id: frontCard
      anchors.left: parent.left
      anchors.right: parent.right
      y: 0
      z: 3
      entry: root.topItem
      service: root.service
      strings: root.strings
      now: root.now
      compact: true
      showBody: root.showBody
      showStackHint: true
      stackExtraCount: Math.max(0, root.count - 1)
      stackHasPendingAsk: !!group.hasPendingAsk
      unread: !root.topItem.quiet && Number(root.topItem.ts || 0) > root.readMark

      onCardClicked: root.focusRequested()
      onClearRequested: root.clearGroupRequested(String(group.groupKey || ""))
      onSnoozeRequested: function(minutes) { root.snoozeRequested(root.items.map(function(e) { return String(e.key || "") }), minutes) }
      onMuteAppRequested: root.muteAppRequested(String(group.appKey || ""), String(group.appName || ""))
      onActionTriggered: function(actionId) { root.actionTriggered(String(root.topItem.key || ""), actionId) }
      onReplySubmitted: function(text) { root.replySubmitted(String(root.topItem.key || ""), text) }
    }
  }

  // ------------------------------------------- Single card
  NotificationCard {
    id: singleCard
    anchors.left: parent.left
    anchors.right: parent.right
    visible: !root.isStack
    entry: root.topItem
    service: root.service
    strings: root.strings
    now: root.now
    showBody: root.showBody
    unread: !root.topItem.quiet && Number(root.topItem.ts || 0) > root.readMark

    onCardClicked: root.openItemRequested(root.topItem)
    onClearRequested: root.clearItemRequested(String(root.topItem.key || ""))
    onSnoozeRequested: function(minutes) { root.snoozeRequested([String(root.topItem.key || "")], minutes) }
    onMuteAppRequested: root.muteAppRequested(String(group.appKey || ""), String(group.appName || ""))
    onActionTriggered: function(actionId) { root.actionTriggered(String(root.topItem.key || ""), actionId) }
    onReplySubmitted: function(text) { root.replySubmitted(String(root.topItem.key || ""), text) }
  }
}
