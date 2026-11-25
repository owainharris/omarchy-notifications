import QtQuick 6.11
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// macOS-style collapsible notification group.
// - 1 item: renders directly as a single NotificationCard.
// - 2+ items collapsed: front card + 2 peeking depth layers behind it + "+N" pill.
// - 2+ items expanded: group header (App, Mute, Show less, Clear group) + individual cards.
Item {
  id: root
  readonly property color themeSurface: service ? service.surface : Commons.Color.popups.background
  readonly property color themeInk: service ? service.ink : Commons.Color.popups.text
  readonly property color themeOnAccent: service ? service.onAccent : Commons.Color.background
  readonly property color themeDangerInk: service ? service.dangerInk : Commons.Color.urgent
  readonly property color themeAccentInk: service ? service.accentInk : Commons.Color.accent

  property var group: ({ items: [] })
  property var service: null
  property var strings: null
  property double now: Date.now()
  property double readMark: 0
  property bool showBody: true
  property bool expanded: false

  signal toggleExpanded()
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
  readonly property real cardRadius: Style.space(service ? service.design.radius : 10)
  readonly property int peekDepth: count >= 3 ? Style.space(12) : (count === 2 ? Style.space(6) : 0)

  implicitHeight: root.isStack && !root.expanded
    ? collapsedWrap.implicitHeight
    : expandedCol.implicitHeight
  height: implicitHeight

  // --------------------------------------------------- Collapsed stack view
  Item {
    id: collapsedWrap
    anchors.left: parent.left
    anchors.right: parent.right
    visible: root.isStack && !root.expanded
    implicitHeight: frontCard.implicitHeight + root.peekDepth

    // Second peeking card (backmost)
    Rectangle {
      visible: root.count >= 3
      anchors.horizontalCenter: parent.horizontalCenter
      y: Style.space(12)
      width: Math.max(Style.space(60), parent.width * 0.92)
      height: frontCard.implicitHeight
      radius: root.cardRadius
      color: Qt.tint(root.themeSurface, Util.alpha(root.themeInk, 0.035))
      border.width: root.service ? root.service.design.thickness : 1
      border.color: root.service ? root.service.outline : root.themeInk
      opacity: 0.72
      z: 1
    }

    // First peeking card (middle)
    Rectangle {
      visible: root.count >= 2
      anchors.horizontalCenter: parent.horizontalCenter
      y: Style.space(6)
      width: Math.max(Style.space(60), parent.width * 0.96)
      height: frontCard.implicitHeight
      radius: root.cardRadius
      color: Qt.tint(root.themeSurface, Util.alpha(root.themeInk, 0.048))
      border.width: root.service ? root.service.design.thickness : 1
      border.color: root.service ? root.service.outline : root.themeInk
      opacity: 0.90
      z: 2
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

      onCardClicked: root.count === 1 && root.topItem.execArgv ? root.openItemRequested(root.topItem) : root.toggleExpanded()
      onClearRequested: root.clearGroupRequested(String(group.groupKey || ""))
      onSnoozeRequested: function(minutes) { root.snoozeRequested(root.items.map(function(e) { return String(e.key || "") }), minutes) }
      onMuteAppRequested: root.muteAppRequested(String(group.appKey || ""), String(group.appName || ""))
      onActionTriggered: function(actionId) { root.actionTriggered(String(root.topItem.key || ""), actionId) }
      onReplySubmitted: function(text) { root.replySubmitted(String(root.topItem.key || ""), text) }
    }

    // Bottom-right stack count badge pill (never collides with timestamp or hover buttons)
    Rectangle {
      visible: root.isStack
      anchors.bottom: frontCard.bottom
      anchors.right: frontCard.right
      anchors.bottomMargin: Style.space(9)
      anchors.rightMargin: Style.space(10)
      height: Style.space(18)
      width: countPillTxt.implicitWidth + Style.space(10)
      radius: height / 2
      z: 5
      color: group.hasPendingAsk ? root.themeAccentInk : Util.alpha(root.themeInk, 0.14)

      Text {
        id: countPillTxt
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "+" + Commons.I18n.formatNumber(root.count - 1)
        color: group.hasPendingAsk ? root.themeOnAccent : root.themeInk
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
          mouse.accepted = true
          root.toggleExpanded()
        }
      }
    }
  }

  // ------------------------------------------- Expanded stack or single card
  Column {
    id: expandedCol
    anchors.left: parent.left
    anchors.right: parent.right
    visible: !root.isStack || root.expanded
    spacing: Style.space(root.service ? root.service.design.gap : 6)

    // Group header bar (only when expanded stack with 2+ items)
    Row {
      visible: root.isStack && root.expanded
      width: parent.width
      spacing: Style.space(6)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Style.space(60), parent.width - groupTools.width - Style.space(8))
        textFormat: Text.PlainText
        text: String(group.appName || "App") + " · " + Commons.I18n.formatNumber(root.count)
        color: root.themeInk
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.DemiBold
        elide: Text.ElideRight
      }

      Row {
        id: groupTools
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(4)

        // Mute app chip
        Rectangle {
          height: Style.space(22)
          width: muteChipTxt.implicitWidth + Style.space(12)
          radius: Style.space(6)
          color: muteChipHover.hovered ? Util.alpha(root.themeInk, 0.14) : Util.alpha(root.themeInk, 0.06)
          HoverHandler { id: muteChipHover }
          Text {
            id: muteChipTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.strings ? root.strings.t("action.muteApp") : "Mute app"
            color: Util.alpha(root.themeInk, 0.8)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.muteAppRequested(String(group.appKey || ""), String(group.appName || ""))
          }
        }

        // Show less (collapse)
        Rectangle {
          height: Style.space(22)
          width: lessTxt.implicitWidth + Style.space(12)
          radius: Style.space(6)
          color: lessHover.hovered ? Util.alpha(root.themeInk, 0.14) : Util.alpha(root.themeInk, 0.06)
          HoverHandler { id: lessHover }
          Text {
            id: lessTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.strings ? root.strings.t("action.collapse") : "Show less"
            color: Util.alpha(root.themeInk, 0.8)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleExpanded()
          }
        }

        // Clear group
        Rectangle {
          height: Style.space(22)
          width: clearGrpTxt.implicitWidth + Style.space(12)
          radius: Style.space(6)
          color: clearGrpHover.hovered ? Util.alpha(root.themeDangerInk, 0.22) : Util.alpha(root.themeInk, 0.06)
          HoverHandler { id: clearGrpHover }
          Text {
            id: clearGrpTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.strings ? root.strings.t("action.clearGroup") : "Clear group"
            color: clearGrpHover.hovered ? root.themeDangerInk : Util.alpha(root.themeInk, 0.8)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.clearGroupRequested(String(group.groupKey || ""))
          }
        }
      }
    }

    Repeater {
      model: (!root.isStack || root.expanded) ? root.items : []
      delegate: NotificationCard {
        required property var modelData
        width: expandedCol.width
        entry: modelData
        service: root.service
        strings: root.strings
        now: root.now
        compact: false
        showBody: root.showBody
        unread: !modelData.quiet && Number(modelData.ts || 0) > root.readMark

        onCardClicked: root.openItemRequested(modelData)
        onClearRequested: root.clearItemRequested(String(modelData.key || ""))
        onSnoozeRequested: function(minutes) { root.snoozeRequested([String(modelData.key || "")], minutes) }
        onMuteAppRequested: root.muteAppRequested(String(group.appKey || ""), String(group.appName || ""))
        onActionTriggered: function(actionId) { root.actionTriggered(String(modelData.key || ""), actionId) }
        onReplySubmitted: function(text) { root.replySubmitted(String(modelData.key || ""), text) }
      }
    }
  }
}
