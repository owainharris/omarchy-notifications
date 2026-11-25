import QtQuick 6.11
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "lib/Policy.js" as Policy
import "lib/Store.js" as Store
import "components"

// Bar Bell Widget + macOS-style Notification Center Panel.
Panel {
  id: root
  readonly property color themeInk: svc ? svc.ink : Commons.Color.popups.text
  readonly property color themeOnAccent: svc ? svc.onAccent : Commons.Color.background
  readonly property color themeDangerInk: svc ? svc.dangerInk : Commons.Color.urgent
  readonly property color themeAccentInk: svc ? svc.accentInk : Commons.Color.accent

  moduleName: "kudos.notifications"
  ipcTarget: "kudos.notifications"

  readonly property int panelWidth: setting("panelWidth", 420)
  readonly property int listHeight: setting("listHeight", 0)
  readonly property string badge: svc && svc.policy.general.badge !== undefined ? svc.policy.general.badge : setting("badge", "Count")
  readonly property int keepDays: svc && svc.policy.general.keepDays !== undefined ? svc.policy.general.keepDays : setting("keepDays", 14)
  readonly property int maxItems: svc && svc.policy.general.maxItems !== undefined ? svc.policy.general.maxItems : setting("maxItems", 400)
  readonly property bool soundEnabled: svc && svc.policy.general.soundEnabled !== undefined ? svc.policy.general.soundEnabled : setting("soundEnabled", true)
  readonly property int bannerDurationMs: svc && svc.policy.general.bannerDurationMs !== undefined ? svc.policy.general.bannerDurationMs : setting("bannerDurationMs", 7000)
  readonly property bool keepBannersUntilActed: svc && svc.policy.general.keepBannersUntilActed !== undefined ? svc.policy.general.keepBannersUntilActed : setting("keepBannersUntilActed", false)
  readonly property bool showBody: svc && svc.policy.general.showBody !== undefined ? svc.policy.general.showBody : setting("showBody", true)
  readonly property bool showMediaThumbnails: svc && svc.policy.general.showMediaThumbnails !== undefined ? svc.policy.general.showMediaThumbnails : setting("showMediaThumbnails", true)

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // Bind to singleton Service.qml
  property var svc: null
  function bindService() {
    if (svc) { pushSettings(); return }
    var host = bar && bar.shell ? bar.shell : null
    var s = (host && typeof host.serviceFor === "function")
      ? host.serviceFor("kudos.notifications") : null
    if (!s) s = Store.get()
    if (!s) return
    svc = s
    pushSettings()
  }

  function pushSettings() {
    if (!svc) return
    svc.keepDays = keepDays
    svc.maxItems = maxItems
    svc.soundEnabled = soundEnabled
    svc.bannerDurationMs = Policy.clampBannerDuration(bannerDurationMs)
    svc.keepBannersUntilActed = keepBannersUntilActed
    svc.showBody = showBody
    svc.showMediaThumbnails = showMediaThumbnails
  }

  onBarChanged: bindService()
  onKeepDaysChanged: pushSettings()
  onMaxItemsChanged: pushSettings()
  onSoundEnabledChanged: pushSettings()
  onBannerDurationMsChanged: pushSettings()
  onKeepBannersUntilActedChanged: pushSettings()
  onShowBodyChanged: pushSettings()
  onShowMediaThumbnailsChanged: pushSettings()

  Timer {
    interval: 250
    running: root.svc === null
    repeat: true
    onTriggered: root.bindService()
  }

  // UI state
  property double readMark: 0
  property bool picking: false
  property bool settingsOpen: false
  property int settingsTab: 0

  // Opens the center straight on a settings tab: general, profiles or design.
  ShellIpc {
    target: "kudos.notifications.settings"
    function open(tab: string): string {
      var i = ["general", "profiles", "design"].indexOf(String(tab || "").toLowerCase())
      root.settingsTab = Math.max(0, i)
      root.open()
      root.settingsOpen = true
      return "ok"
    }
    function close(): string { root.close(); return "ok" }
  }
  property bool searching: false
  property string searchQuery: ""
  property bool focusDrawerOpen: false
  property string muteTargetAppKey: ""
  property string muteTargetAppName: ""
  property bool confirmClearPending: false
  property var expandedGroups: ({})
  property double now: Date.now()

  readonly property var entries: svc ? svc.activeEntries : []
  readonly property int currentPage: svc ? svc.currentPage : 0
  readonly property bool currentPageOnly: !!(svc && svc.policy && svc.policy.workspace && svc.policy.workspace.currentPageOnly)
  readonly property int unread: svc ? svc.unreadCount : 0
  readonly property int pendingAsks: svc ? svc.pendingAskCount : 0
  readonly property bool muted: svc ? svc.doNotDisturb : false
  readonly property var statusSummary: svc ? svc.statusSummary : ({ muted: false, label: "" })

  readonly property var filteredEntries: {
    var scoped = svc ? Policy.filterEntriesForWorkspace(entries, svc.policy, currentPage) : entries
    var q = String(searchQuery || "").trim().toLowerCase()
    if (!q) return scoped
    var out = []
    for (var i = 0; i < scoped.length; i++) {
      var e = scoped[i]
      if (String(e.app || "").toLowerCase().indexOf(q) >= 0
          || String(e.summary || "").toLowerCase().indexOf(q) >= 0
          || String(e.body || "").toLowerCase().indexOf(q) >= 0) {
        out.push(e)
      }
    }
    return out
  }

  readonly property var groups: Policy.buildGroups(filteredEntries, readMark)

  function isGroupExpanded(gk) {
    return !!expandedGroups[gk]
  }

  function toggleGroupExpanded(gk) {
    var next = Object.assign({}, expandedGroups)
    next[gk] = !next[gk]
    expandedGroups = next
  }

  function openAppMute(appKey, appName) {
    muteTargetAppKey = appKey
    muteTargetAppName = appName
    focusDrawerOpen = true
  }

  function openGlobalFocus() {
    muteTargetAppKey = ""
    muteTargetAppName = ""
    focusDrawerOpen = !focusDrawerOpen
  }

  onOpenedChanged: {
    if (svc) svc.centerOpen = opened
    if (opened) {
      now = Date.now()
      readMark = svc ? svc.lastSeen : 0
      confirmClearPending = false
      if (svc) svc.markSeen()
    } else {
      settingsOpen = false
      searching = false
      searchQuery = ""
      focusDrawerOpen = false
      confirmClearPending = false
    }
  }

  Timer {
    interval: 30000
    running: root.opened
    repeat: true
    onTriggered: root.now = Date.now()
  }

  implicitWidth: bellBtn.implicitWidth
  implicitHeight: bellBtn.implicitHeight

  // ------------------------------------------------------------- Bar Widget Button
  WidgetButton {
    id: bellBtn
    anchors.fill: parent
    bar: root.bar
    active: (root.badge === "Highlight" && root.unread > 0) || root.pendingAsks > 0
    text: {
      var glyph = root.muted ? "\u{f009b}" : "\u{f009a}" // md-bell-off-outline / md-bell-outline
      if (root.badge === "Count" && root.unread > 0) {
        return glyph + " " + Commons.I18n.formatNumber(root.unread)
      }
      if (root.badge === "Dot" && root.unread > 0) {
        return glyph + " ·"
      }
      return glyph
    }
    tooltipText: {
      if (root.muted) return strings.t("bar.tooltip.muted")
      if (root.unread > 0) return strings.tn("bar.tooltip.unread", root.unread).arg(Commons.I18n.formatNumber(root.unread))
      return strings.t("bar.tooltip.idle")
    }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        if (root.svc) root.svc.setDoNotDisturb(!root.muted)
      } else {
        root.toggle()
      }
    }
  }

  // Pin Notification Center cleanly to the right edge of the screen regardless of bar widget order
  Item {
    id: rightAnchor
    anchors.top: bellBtn.top
    anchors.bottom: bellBtn.bottom
    x: 1000000
    width: 1
    visible: false
  }

  // ------------------------------------------------------------- Notification Center Panel
  KeyboardPanel {
    id: panel
    anchorItem: rightAnchor
    bar: root.bar
    owner: root
    open: root.opened
    yielding: root.settingsOpen && root.picking
    padding: root.svc ? Style.space(root.svc.design.panelPadding) : Style.spacing.popupPadding
    focusTarget: panelCol
    contentWidth: panel.fittedContentWidth(Style.space(root.panelWidth))

    readonly property real usableCardHeight: {
      if (barH >= screenH && root.bar && Number(root.bar.barSize) > 0)
        return Math.max(120, screenH - (Number(root.bar.barSize) + gap + margin))
      return availableCardHeight
    }

    contentHeight: Math.round(Math.min(
      Math.max(panel.verticalContentInset, panelCol.implicitHeight + panel.verticalContentInset),
      root.listHeight > 0 ? Math.min(Style.space(root.listHeight), panel.usableCardHeight) : panel.usableCardHeight
    ))

    Rectangle {
      anchors.fill: parent
      anchors.margins: -panel.padding
      color: root.svc ? root.svc.surface : Commons.Color.popups.background
      radius: Style.cornerRadius
    }
    Column {
      id: panelCol
      width: parent.width
      spacing: Style.space(10)
      focus: true

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          if (root.settingsOpen) { root.settingsOpen = false; event.accepted = true; return }
          if (root.focusDrawerOpen) { root.focusDrawerOpen = false; event.accepted = true; return }
          if (root.searching) { root.searching = false; root.searchQuery = ""; event.accepted = true; return }
          if (root.confirmClearPending) { root.confirmClearPending = false; event.accepted = true; return }
          root.close()
          event.accepted = true
        } else if (event.text === "/" && !root.searching && !root.settingsOpen) {
          root.searching = true
          Qt.callLater(function() { searchInput.forceActiveFocus() })
          event.accepted = true
        }
      }

      Loader {
        width: parent.width
        active: root.settingsOpen && !!root.svc
        visible: active
        sourceComponent: SettingsView {
          service: root.svc
          panelRoot: root
          mediaLabel: strings.t("settings.mediaThumbnails")
          height: Math.min(Style.space(780), panel.usableCardHeight - panel.verticalContentInset)
          onBack: { root.settingsOpen = false; panelCol.forceActiveFocus() }
        }
      }
      // --------------------------------------------------- Top Header Bar
      Row {
        id: topHeader
        visible: !root.settingsOpen
        width: parent.width
        spacing: Style.space(6)

        Text {
          width: Math.max(Style.space(80), topHeader.width - headerControls.width - Style.space(8))
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("title")
          color: root.themeInk
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.weight: Font.DemiBold
          elide: Text.ElideRight
        }

        Row {
          id: headerControls
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(5)

          // Workspace scope toggle pill (All pages vs Current Page N)
          Rectangle {
            visible: root.currentPage > 0
            height: Style.space(24)
            width: wsPillTxt.implicitWidth + Style.space(12)
            radius: height / 2
            color: root.currentPageOnly
              ? Util.alpha(root.themeAccentInk, 0.22)
              : (wsPillHover.hovered ? Util.alpha(root.themeInk, 0.14) : Util.alpha(root.themeInk, 0.06))
            border.width: 1
            border.color: root.currentPageOnly ? root.themeAccentInk : Util.alpha(root.themeInk, 0.14)
            HoverHandler { id: wsPillHover }

            Text {
              id: wsPillTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.currentPageOnly ? ("P" + root.currentPage) : "All"
              color: root.currentPageOnly ? root.themeAccentInk : Util.alpha(root.themeInk, 0.8)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.weight: root.currentPageOnly ? Font.DemiBold : Font.Normal
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: if (root.svc) root.svc.setCurrentPageOnly(!root.currentPageOnly)
            }
          }

          // Focus / Mute status chip
          Rectangle {
            height: Style.space(24)
            width: focusChipRow.implicitWidth + Style.space(14)
            radius: height / 2
            color: root.muted
              ? Util.alpha(root.themeAccentInk, 0.22)
              : (focusChipHover.hovered ? Util.alpha(root.themeInk, 0.14) : Util.alpha(root.themeInk, 0.07))
            border.width: 1
            border.color: root.muted ? root.themeAccentInk : Util.alpha(root.themeInk, 0.15)
            HoverHandler { id: focusChipHover }

            Row {
              id: focusChipRow
              anchors.centerIn: parent
              spacing: Style.space(4)
              Text {
                textFormat: Text.PlainText
                text: root.muted ? "\u{f009b}" : "\u{f0594}" // bell-off / moon
                color: root.muted ? root.themeAccentInk : Util.alpha(root.themeInk, 0.78)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
              Text {
                textFormat: Text.PlainText
                text: root.muted ? String(root.statusSummary.label || "Muted") : "Focus"
                color: root.muted ? root.themeAccentInk : root.themeInk
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.weight: root.muted ? Font.DemiBold : Font.Normal
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.openGlobalFocus()
            }
          }

          ToolButton {
            text: "⚙"
            Accessible.name: "Settings"
            width: Style.space(26)
            height: Style.space(26)
            onClicked: root.settingsOpen = true
          }
          // Search toggle
          Rectangle {
            width: Style.space(24)
            height: Style.space(24)
            radius: Style.space(6)
            color: root.searching
              ? Util.alpha(root.themeAccentInk, 0.22)
              : (searchBtnHover.hovered ? Util.alpha(root.themeInk, 0.12) : "transparent")
            HoverHandler { id: searchBtnHover }
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{f0349}" // md-magnify
              color: root.searching ? root.themeAccentInk : Util.alpha(root.themeInk, 0.78)
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.searching = !root.searching
                if (root.searching) Qt.callLater(function() { searchInput.forceActiveFocus() })
                else root.searchQuery = ""
              }
            }
          }

          // Clear all button
          Rectangle {
            visible: root.entries.length > 0
            height: Style.space(24)
            width: clearAllTxt.implicitWidth + Style.space(12)
            radius: Style.space(6)
            color: clearAllHover.hovered ? Util.alpha(root.themeDangerInk, 0.20) : Util.alpha(root.themeInk, 0.06)
            HoverHandler { id: clearAllHover }
            Text {
              id: clearAllTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("action.clearAll")
              color: clearAllHover.hovered ? root.themeDangerInk : Util.alpha(root.themeInk, 0.8)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (root.pendingAsks > 0 && !root.confirmClearPending) {
                  root.confirmClearPending = true
                } else {
                  root.confirmClearPending = false
                  if (root.svc) root.svc.clearAll()
                }
              }
            }
          }
        }
      }

      // --------------------------------------------------- Pending Ask Confirm Strip
      Rectangle {
        visible: !root.settingsOpen && root.confirmClearPending
        width: parent.width
        height: Style.space(34)
        radius: Style.space(7)
        color: Util.alpha(root.themeDangerInk, 0.14)
        border.width: 1
        border.color: Util.alpha(root.themeDangerInk, 0.45)

        Row {
          anchors.fill: parent
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(8)
          spacing: Style.space(8)

          Text {
            width: parent.width - confirmBtns.width - Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.tn("action.confirmClearPending", root.pendingAsks).arg(Commons.I18n.formatNumber(root.pendingAsks))
            color: root.themeInk
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          Row {
            id: confirmBtns
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Rectangle {
              height: Style.space(22)
              width: cancelLbl.implicitWidth + Style.space(12)
              radius: Style.space(5)
              color: Util.alpha(root.themeInk, 0.08)
              Text {
                id: cancelLbl
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("action.cancel")
                color: root.themeInk
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.confirmClearPending = false
              }
            }

            Rectangle {
              height: Style.space(22)
              width: dismissLbl.implicitWidth + Style.space(12)
              radius: Style.space(5)
              color: root.themeDangerInk
              Text {
                id: dismissLbl
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("action.confirm")
                color: root.themeOnAccent
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.DemiBold
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.confirmClearPending = false
                  if (root.svc) root.svc.clearAll()
                }
              }
            }
          }
        }
      }

      // --------------------------------------------------- Search Field
      Rectangle {
        visible: !root.settingsOpen && root.searching
        width: parent.width
        height: Style.space(30)
        radius: Style.space(7)
        color: Util.alpha(root.themeOnAccent, 0.65)
        border.width: 1
        border.color: searchInput.activeFocus ? root.themeAccentInk : Util.alpha(root.themeInk, 0.2)

        TextInput {
          id: searchInput
          anchors.fill: parent
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          verticalAlignment: TextInput.AlignVCenter
          color: root.themeInk
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          text: root.searchQuery
          onTextChanged: root.searchQuery = text
          Keys.onEscapePressed: {
            root.searching = false
            root.searchQuery = ""
          }

          Text {
            anchors.fill: parent
            verticalAlignment: TextInput.AlignVCenter
            visible: searchInput.text.length === 0
            textFormat: Text.PlainText
            text: strings.t("search.placeholder")
            color: Util.alpha(root.themeInk, 0.45)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
      }

      // --------------------------------------------------- Focus / Mute Drawer
      FocusMenu {
        visible: !root.settingsOpen && root.focusDrawerOpen
        width: parent.width
        service: root.svc
        strings: strings
        targetAppKey: root.muteTargetAppKey
        targetAppName: root.muteTargetAppName
        onClosed: root.focusDrawerOpen = false
      }

      // --------------------------------------------------- Empty State
      Column {
        visible: !root.settingsOpen && root.groups.length === 0
        width: parent.width
        topPadding: Style.space(28)
        bottomPadding: Style.space(28)
        spacing: Style.space(4)

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.searching ? strings.t("empty.filtered") : strings.t("empty.title")
          color: root.themeInk
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
        }

        Text {
          visible: !root.searching
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: strings.t("empty.subtitle")
          color: Util.alpha(root.themeInk, 0.55)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }

      // --------------------------------------------------- Grouped Notification List
      Flickable {
        id: groupFlick
        visible: !root.settingsOpen && root.groups.length > 0
        width: parent.width
        readonly property int maxH: Style.space(root.listHeight > 0 ? root.listHeight : 640)
        readonly property real contentH: Math.max(groupCol.implicitHeight, groupCol.height, groupCol.childrenRect.height)
        height: Math.min(contentH, maxH)
        implicitHeight: height
        contentWidth: width
        contentHeight: contentH
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: groupCol
          width: groupFlick.width
          spacing: Style.space(root.svc ? root.svc.design.groupGap : 10)

          Repeater {
            id: groupRepeater
            model: root.groups
            delegate: StackedGroup {
              required property var modelData
              width: groupCol.width
              group: modelData
              service: root.svc
              strings: strings
              now: root.now
              readMark: root.readMark
              showBody: root.showBody
              expanded: root.isGroupExpanded(String(modelData.groupKey || ""))

              onToggleExpanded: root.toggleGroupExpanded(String(modelData.groupKey || ""))
              onClearGroupRequested: function(gk) { if (root.svc) root.svc.clearGroup(gk) }
              onClearItemRequested: function(key) { if (root.svc) root.svc.clearOne(key) }
              onSnoozeRequested: function(keys, minutes) { if (root.svc) root.svc.snoozeEntries(keys, minutes) }
              onMuteAppRequested: function(ak, name) { root.openAppMute(ak, name) }
              onActionTriggered: function(key, actionId) { if (root.svc) root.svc.invokeAction(key, actionId) }
              onReplySubmitted: function(key, text) { if (root.svc) root.svc.sendReply(key, text) }
              onOpenItemRequested: function(entry) { if (root.svc) root.svc.focusEntryApp(entry) }
            }
          }
        }
      }
    }
  }
}
