import QtQuick 6.11
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "lib/Policy.js" as Policy
import "lib/Store.js" as Store
import "lib/Brand.js" as Brand
import "components"

// WatchOut bar icon + notification center drawer.
Panel {
  id: root
  readonly property color themeInk: svc ? svc.ink : Commons.Color.popups.text
  readonly property color themeInk2: svc ? svc.ink2 : Util.alpha(themeInk, 0.72)
  readonly property color themeMutedInk: svc ? svc.ink3 : Util.alpha(themeInk, 0.58)
  readonly property color themeOnAccent: svc ? svc.onAccent : Commons.Color.background
  readonly property color themeOnDanger: svc ? svc.onDanger : themeOnAccent
  readonly property color themeDangerInk: svc ? svc.dangerInk : Commons.Color.urgent
  readonly property color themeAccentInk: svc ? svc.accentInk : Commons.Color.accent
  readonly property color themeAccentSoft: svc ? svc.accentSoft : Util.alpha(themeAccentInk, 0.14)
  readonly property color themeCard: svc ? svc.cardSurface : Commons.Color.popups.background
  readonly property color themeHover: svc ? svc.hoverSurface : Qt.tint(themeCard, Util.alpha(themeInk, 0.05))
  readonly property color themeSelected: svc ? svc.selectedSurface : Qt.tint(themeCard, Util.alpha(themeInk, 0.08))
  readonly property color themeWell: svc ? svc.wellSurface : Qt.darker(themeCard, 1.15)
  readonly property color themeHairline: svc ? svc.hairline : Util.alpha(themeInk, 0.06)
  readonly property color themeBorder: svc ? svc.borderLine : Util.alpha(themeInk, 0.10)
  readonly property string uiFont: svc ? svc.uiFont : "Adwaita Sans"
  readonly property string monoFont: svc ? svc.monoFont : Style.font.family
  readonly property string iconFont: svc ? svc.iconFont : Style.font.family
  // Floating mode: no drawer box; header becomes a pill bar and cards sit on the wallpaper.
  readonly property bool floatingMode: !!svc && svc.showDrawerBackground === false
  readonly property string openAnim: svc ? svc.openAnimation : "Fan"
  // Drawer layout (Settings › Appearance › Drawer layout): Right, Left or Full screen.
  // Every layout opens on the monitor whose bar icon was clicked.
  readonly property string drawerLayout: svc ? svc.drawerLayout : "Right"
  readonly property bool leftDrawer: drawerLayout === "Left"
  readonly property bool fullScreen: drawerLayout === "Full screen"
  // Slide comes in from the drawer's own edge; Scale grows from its outer corner,
  // or from the middle when the drawer fills the screen.
  readonly property real slideDir: leftDrawer ? -1 : 1
  function scaleOriginX(w) { return leftDrawer ? 0 : fullScreen ? w / 2 : w }

  moduleName: "kudos.notifications"
  ipcTarget: "kudos.notifications"

  readonly property int panelWidth: setting("panelWidth", 420)
  readonly property int listHeight: setting("listHeight", 0)
  readonly property string badge: svc && svc.policy.general.badge !== undefined ? svc.policy.general.badge : setting("badge", "Count")
  readonly property int keepDays: svc && svc.policy.general.keepDays !== undefined ? svc.policy.general.keepDays : setting("keepDays", 14)
  readonly property int maxItems: svc && svc.policy.general.maxItems !== undefined ? svc.policy.general.maxItems : setting("maxItems", 400)
  readonly property bool popupsEnabled: svc && svc.policy.general.popupsEnabled !== undefined ? svc.policy.general.popupsEnabled : setting("popupsEnabled", true)
  readonly property bool soundEnabled: svc && svc.policy.general.soundEnabled !== undefined ? svc.policy.general.soundEnabled : setting("soundEnabled", true)
  readonly property int bannerDurationMs: svc && svc.policy.general.bannerDurationMs !== undefined ? svc.policy.general.bannerDurationMs : setting("bannerDurationMs", 7000)
  readonly property bool keepBannersUntilActed: svc && svc.policy.general.keepBannersUntilActed !== undefined ? svc.policy.general.keepBannersUntilActed : setting("keepBannersUntilActed", false)
  readonly property bool showBody: svc && svc.policy.general.showBody !== undefined ? svc.policy.general.showBody : setting("showBody", true)
  readonly property bool clickToCopy: svc && svc.policy.general.clickToCopy !== undefined ? svc.policy.general.clickToCopy : setting("clickToCopy", false)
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
    svc.clickToCopy = clickToCopy
    svc.showMediaThumbnails = showMediaThumbnails
  }

  onBarChanged: bindService()
  onKeepDaysChanged: pushSettings()
  onMaxItemsChanged: pushSettings()
  onSoundEnabledChanged: pushSettings()
  onBannerDurationMsChanged: pushSettings()
  onKeepBannersUntilActedChanged: pushSettings()
  onShowBodyChanged: pushSettings()
  onClickToCopyChanged: pushSettings()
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

  // Drives the drawer's group drill-in from scripts and tests: focusGroup takes a
  // group key or an app name ("ghostty"), back returns to the overview.
  ShellIpc {
    target: "kudos.notifications.drawer"
    function focusGroup(key: string): string {
      var want = String(key || "").toLowerCase()
      for (var i = 0; i < root.groups.length; i++) {
        var g = root.groups[i]
        if (String(g.groupKey || "").toLowerCase() === want || String(g.appKey || "").toLowerCase() === want
            || String(g.appName || "").toLowerCase() === want) {
          if (!root.opened) root.open()
          root.focusGroup(String(g.groupKey || ""))
          return "ok"
        }
      }
      return "not found"
    }
    function back(): string { root.unfocusGroup(); return "ok" }
  }
  property bool searching: false
  property string searchQuery: ""
  property bool focusDrawerOpen: false
  property string muteTargetAppKey: ""
  property string muteTargetAppName: ""
  property bool confirmClearPending: false
  readonly property bool summaryShown: summaryCard.visible
  // Drill-in: when set, the drawer shows only this group, cascading its cards in.
  property string focusedGroupKey: ""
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
  readonly property var newGroups: {
    var out = []
    for (var i = 0; i < groups.length; i++) {
      if (groups[i].unreadCount > 0 || groups[i].hasPendingAsk) out.push(groups[i])
    }
    return out
  }
  readonly property var earlierGroups: {
    var out = []
    for (var i = 0; i < groups.length; i++) {
      if (!(groups[i].unreadCount > 0 || groups[i].hasPendingAsk)) out.push(groups[i])
    }
    return out
  }
  // Arrived since the drawer was last opened (unreadCount resets on open).
  readonly property int newCount: {
    var n = 0
    for (var i = 0; i < filteredEntries.length; i++) {
      var e = filteredEntries[i]
      if (!e.quiet && Number(e.ts || 0) > readMark) n++
    }
    return n
  }

  readonly property var focusedGroup: {
    if (!focusedGroupKey) return null
    for (var i = 0; i < groups.length; i++) {
      if (String(groups[i].groupKey || "") === focusedGroupKey) return groups[i]
    }
    return null
  }
  // Clearing (or filtering away) every item in the focused group returns to the overview.
  onFocusedGroupChanged: if (focusedGroupKey && !focusedGroup) unfocusGroup()

  // ---- open / drill-in motion. Durations follow the Open animation setting
  // (root.motion: "None" = instant), not Style.duration, so the fan still runs
  // on desktops that keep Hyprland animations off.
  property double cascadeAt: 0
  property int cascadeStep: 40
  property real contentReveal: 1
  NumberAnimation {
    id: contentAnim
    target: root
    property: "contentReveal"
    from: 0
    to: 1
    duration: root.motion(root.openAnim === "Scale" ? 260 : 260)
    easing.type: root.openAnim === "Scale" ? Easing.OutBack : Easing.OutQuart
    easing.overshoot: root.openAnim === "Scale" ? 0.8 : 0
  }

  function motion(ms) { return root.openAnim === "None" ? 0 : ms }

  function animStep() {
    if (root.openAnim === "Fan") return 50
    if (root.openAnim === "Slide") return 25
    if (root.openAnim === "Scale") return 20
    return 0
  }

  function cascade(rep, step) {
    if (!rep) return
    var animate = root.openAnim !== "None"
    root.cascadeAt = animate ? Date.now() : 0
    root.cascadeStep = step
    for (var i = 0; i < rep.count; i++) {
      var it = rep.itemAt(i)
      if (!it) continue
      if (animate) it.play(i, step)
      else it.settle()
    }
  }

  function focusGroup(gk) {
    if (!gk) return
    var step = animStep()
    root.cascadeAt = root.openAnim !== "None" ? Date.now() : 0
    root.cascadeStep = step
    focusedGroupKey = gk
    focusFlick.contentY = 0
    if (root.openAnim !== "None") { focusBar.reveal = 0; focusBarAnim.restart() } else focusBar.reveal = 1
    Qt.callLater(function() { cascade(focusRepeater, step) })
  }

  function unfocusGroup() {
    if (!focusedGroupKey) return
    var step = animStep()
    focusedGroupKey = ""
    Qt.callLater(function() { cascade(groupRepeater, step) })
  }

  Timer {
    id: openAnimTimer
    interval: 32
    repeat: false
    onTriggered: {
      if (!root.opened || root.openAnim === "None") return
      if (root.openAnim === "Slide" || root.openAnim === "Scale") {
        contentAnim.restart()
      }
      var rep = root.focusedGroupKey ? focusRepeater : groupRepeater
      root.cascade(rep, root.animStep())
    }
  }

  function playOpen() {
    openAnimTimer.stop()
    contentAnim.stop()
    if (root.openAnim === "None") {
      contentReveal = 1
      cascade(focusedGroupKey ? focusRepeater : groupRepeater, 0)
      return
    }
    if (root.openAnim === "Slide" || root.openAnim === "Scale") {
      contentReveal = 0
    } else {
      contentReveal = 1
    }
    var rep = focusedGroupKey ? focusRepeater : groupRepeater
    for (var i = 0; i < rep.count; i++) {
      var it = rep.itemAt(i)
      if (it) it.reveal = 0
    }
    openAnimTimer.restart()
  }

  function toggleSearch() {
    root.searching = !root.searching
    if (root.searching) Qt.callLater(function() { searchInput.forceActiveFocus() })
    else root.searchQuery = ""
  }

  function requestClearAll() {
    if (root.pendingAsks > 0 && !root.confirmClearPending) {
      root.confirmClearPending = true
    } else {
      root.confirmClearPending = false
      if (root.svc) root.svc.clearAll()
    }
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
      if (svc) svc.maybeAutoSummarize()
      playOpen()
    } else {
      openAnimTimer.stop()
      contentAnim.stop()
      focusedGroupKey = ""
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
  // The WatchOut mark (lib/Brand.js: bell, eye or radar) drawn as an SVG in the bar's own colours:
  // neutral ink at rest, theme accent + dot when unread, accent + ring while a
  // prompt waits, dimmed with a slash when muted. Never the urgent red.
  readonly property string barIconState: Brand.iconState({
    muted: root.muted,
    pendingAsks: root.pendingAsks,
    unread: root.badge === "None" ? 0 : root.unread
  })
  readonly property var barIconColors: Brand.barIconColors({
    ink: String(bellBtn.foreground),
    background: root.bar && root.bar.background && root.bar.background.a >= 0.5 ? String(root.bar.background) : "",
    accent: String(root.svc ? root.svc.accentInk : Commons.Color.accent)
  })
  readonly property bool showCount: root.badge === "Count" && root.unread > 0 && !root.muted
  readonly property int barIconPx: Math.max(16, Style.bar.iconCanvas + 4)

  WidgetButton {
    id: bellBtn
    anchors.fill: parent
    bar: root.bar
    text: " "
    labelVisible: false
    hasVisualContent: true
    useActiveColor: false
    fixedWidth: vertical ? -1 : barMark.implicitWidth + Style.spaceReal(horizontalMargin) * (root.showCount ? 2 : 1.4)
    fixedHeight: vertical ? barMark.implicitHeight + Style.spaceReal(verticalPadding) * 2 : -1
    tooltipText: {
      if (root.muted) return strings.t("bar.tooltip.muted")
      if (root.pendingAsks > 0) return strings.tn("bar.tooltip.asks", root.pendingAsks).arg(Commons.I18n.formatNumber(root.pendingAsks))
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

    Row {
      id: barMark
      anchors.centerIn: parent
      spacing: Style.space(3)
      scale: bellBtn.pressScale
      Image {
        id: barIcon
        anchors.verticalCenter: parent.verticalCenter
        width: root.barIconPx
        height: width
        sourceSize.width: width
        sourceSize.height: height
        smooth: true
        opacity: root.barIconState === "muted" ? 0.62 : 1
        // The uploaded icon when "Custom" is picked, else the chosen family.
        source: Brand.barIconSource(root.barIconState, root.barIconColors, root.svc ? root.svc.design : null)
        Accessible.role: Accessible.Graphic
        Accessible.name: bellBtn.tooltipText
        // An uploaded icon can't show unread or a waiting prompt itself, so
        // it gets the accent dot the drawn icons carry.
        Rectangle {
          readonly property bool custom: !!(root.svc && root.svc.design && root.svc.design.barIcon === "custom")
          visible: custom && (root.barIconState === "unread" || root.barIconState === "ask")
          width: Math.max(5, Math.round(barIcon.width * 0.32))
          height: width
          radius: width / 2
          anchors.right: parent.right
          anchors.top: parent.top
          color: root.barIconColors.accent
        }
      }
      Text {
        visible: root.showCount
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Commons.I18n.formatNumber(root.unread)
        color: root.barIconColors.accent
        font.family: bellBtn.fontFamily
        font.pixelSize: bellBtn.fontSize
        font.weight: Font.DemiBold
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
  // ...or to the left edge. The panel clamps the card inside the screen margin,
  // so an anchor far past either edge lands the drawer flush against it.
  Item {
    id: leftAnchor
    anchors.top: bellBtn.top
    anchors.bottom: bellBtn.bottom
    x: -1000000
    width: 1
    visible: false
  }

  // ------------------------------------------------------------- header building blocks (V3: borderless ghost icons, neutral S3 scope)
  readonly property bool canClearAll: !settingsOpen && groups.length > 0 && !focusedGroup && entries.length > 0

  component ClearAllBtn: RoundBtn {
    objectName: "watchoutClearAll"
    visible: root.canClearAll
    glyph: "\u{f01b4}"
    label: strings.t("action.clearAll")
    ToolTip.visible: clearHover.hovered
    ToolTip.text: label
    HoverHandler { id: clearHover }
    onHit: root.requestClearAll()
  }

  // Summarize with AI: asks Omarchy's default agent for a few short lines about
  // the drawer. A second click hides a summary that is still current.
  component SummaryBtn: RoundBtn {
    objectName: "watchoutSummarize"
    readonly property bool shown: root.summaryShown && !!root.svc && root.svc.aiSummaryText.length > 0 && !root.svc.aiSummaryStale
    visible: !!root.svc && root.svc.aiSummaryMode !== "Off" && root.svc.aiSummaryCount > 0
    glyph: "\u{f0674}"
    label: root.svc && root.svc.aiSummaryBusy ? strings.t("summary.busyShort") : strings.t("action.summarize")
    on: root.summaryShown
    onHit: {
      if (!root.svc || root.svc.aiSummaryBusy) return
      if (shown) root.svc.dismissAiSummary()
      else root.svc.summarizeAll()
    }
  }

  component RoundBtn: Rectangle {
    id: rb
    property string glyph: ""
    property string label: ""
    property bool on: false
    signal hit()
    activeFocusOnTab: true
    width: Style.space(28)
    height: width
    radius: Style.space(7)
    color: on ? root.themeAccentSoft
      : rbHover.hovered ? root.themeHover : "transparent"
    border.width: rb.activeFocus ? 2 : 0
    border.color: Util.alpha(root.themeAccentInk, 0.65)
    Behavior on color { ColorAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }
    Accessible.role: Accessible.Button
    Accessible.name: label
    Keys.onReturnPressed: function(e) { e.accepted = true; rb.hit() }
    Keys.onSpacePressed: function(e) { e.accepted = true; rb.hit() }
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: rb.glyph
      color: rb.on ? root.themeAccentInk : rbHover.hovered ? root.themeInk : root.themeMutedInk
      font.family: root.iconFont
      font.pixelSize: Style.font.subtitle
    }
    HoverHandler { id: rbHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: rb.hit() }
  }

  component GhostPill: Rectangle {
    id: gp
    property string glyph: ""
    property string label: ""
    property string accessibleLabel: ""
    property bool danger: false
    property bool on: false
    property real pad: Style.space(18)
    signal hit()
    activeFocusOnTab: true
    readonly property color tone: danger ? root.themeDangerInk : root.themeAccentInk
    readonly property bool lit: on || (danger && gpHover.hovered)
    height: Style.space(28)
    width: gpRow.implicitWidth + pad
    radius: Style.space(7)
    color: on ? root.themeAccentSoft
      : gpHover.hovered ? (danger ? (root.svc ? root.svc.dangerSoft : Util.alpha(tone, 0.14)) : root.themeHover)
      : "transparent"
    border.width: gp.activeFocus ? 2 : 0
    border.color: Util.alpha(root.themeAccentInk, 0.65)
    Behavior on color { ColorAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }
    Accessible.role: Accessible.Button
    Accessible.name: accessibleLabel.length > 0 ? accessibleLabel : label
    Keys.onReturnPressed: function(e) { e.accepted = true; gp.hit() }
    Keys.onSpacePressed: function(e) { e.accepted = true; gp.hit() }
    Row {
      id: gpRow
      anchors.centerIn: parent
      spacing: Style.space(5)
      Text {
        visible: gp.glyph.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: gp.glyph
        color: gp.lit ? gp.tone : root.themeInk2
        font.family: root.iconFont
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        visible: gp.label.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: gp.label
        color: gp.lit ? gp.tone : gpHover.hovered ? root.themeInk : root.themeInk2
        font.family: root.uiFont
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
      }
    }
    HoverHandler { id: gpHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: gp.hit() }
  }

  component SegItem: Rectangle {
    id: si
    property string label: ""
    property bool on: false
    signal hit()
    activeFocusOnTab: true
    height: parent ? parent.height : Style.space(22)
    width: Math.max(Style.space(38), siLbl.implicitWidth + Style.space(18))
    radius: Style.space(5)
    color: on ? root.themeSelected : (siHover.hovered ? Util.alpha(root.themeInk, 0.05) : "transparent")
    border.width: si.activeFocus ? 2 : 0
    border.color: Util.alpha(root.themeAccentInk, 0.65)
    Behavior on color { ColorAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }
    Accessible.role: Accessible.RadioButton
    Accessible.checked: on
    Accessible.name: label
    Keys.onReturnPressed: function(e) { e.accepted = true; si.hit() }
    Keys.onSpacePressed: function(e) { e.accepted = true; si.hit() }
    Text {
      id: siLbl
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: si.label
      color: si.on ? root.themeInk : root.themeMutedInk
      font.family: root.uiFont
      font.pixelSize: Style.font.caption
      font.weight: si.on ? Font.Medium : Font.Normal
    }
    HoverHandler { id: siHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: si.hit() }
  }

  // All | P# workspace scope only (Focus moon is now a separate ghost button outside this radio group).
  component ScopeSeg: Rectangle {
    id: ss
    height: Style.space(28)
    width: ssRow.implicitWidth + Style.space(6)
    radius: Style.space(7)
    color: root.themeWell
    Row {
      id: ssRow
      x: Style.space(3)
      y: Style.space(3)
      height: parent.height - Style.space(6)
      spacing: Style.space(2)
      SegItem {
        label: "All"
        on: !root.currentPageOnly
        onHit: if (root.svc) root.svc.setCurrentPageOnly(false)
      }
      SegItem {
        visible: root.currentPage > 0
        label: "P" + root.currentPage
        on: root.currentPageOnly
        onHit: if (root.svc) root.svc.setCurrentPageOnly(true)
      }
    }
  }

  // ------------------------------------------------------------- Notification Center Panel
  KeyboardPanel {
    id: panel
    // Full screen hangs from the icon itself so the card grows out of it; its
    // width already spans the screen, so it sits flush at the margin either way.
    anchorItem: root.fullScreen ? bellBtn : root.leftDrawer ? leftAnchor : rightAnchor
    bar: root.bar
    owner: root
    open: root.opened
    yielding: root.settingsOpen && root.picking
    padding: root.svc && root.svc.densityMetrics ? Style.space(root.svc.densityMetrics.panelPadding) : Style.spacing.popupPadding
    focusTarget: panelCol
    contentWidth: root.fullScreen && panel.availableCardWidth > 0
      ? Math.floor(panel.availableCardWidth)
      : panel.fittedContentWidth(Style.space(root.panelWidth))
    // Floating mode drops the drawer's outer border with its box.
    // Settings always keep the solid box and border; background options are drawer-only.
    borderSpec: root.floatingMode && !root.settingsOpen
      ? Border.none()
      : Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

    readonly property bool verticalBar: barPos === "left" || barPos === "right"
    readonly property bool oppositeEdge: verticalBar && !root.fullScreen
      && root.leftDrawer !== (barPos === "left")
    readonly property real drawerX: oppositeEdge
      ? (root.leftDrawer ? margin : screenW - contentWidth - margin)
      : cardOrigin.x

    // The bar uses this position when another popup takes over the drawer.
    function publishCard() {
      if (!open || !bar || !screen || typeof bar.notePopoutCard !== "function") return
      bar.notePopoutCard({screen: screen.name, x: drawerX, y: cardTarget.y,
                         width: cardTarget.width, height: cardTarget.height})
    }
    onDrawerXChanged: publishCard()
    readonly property real usableCardHeight: {
      if (!verticalBar && barH >= screenH && root.bar && Number(root.bar.barSize) > 0)
        return Math.max(120, screenH - (Number(root.bar.barSize) + gap + margin))
      return availableCardHeight
    }

    // Full screen always takes the whole usable height; Panel max height only
    // caps the edge drawers.
    readonly property real maxCardHeight: root.listHeight > 0 && !root.fullScreen
      ? Math.min(Style.space(root.listHeight), panel.usableCardHeight)
      : panel.usableCardHeight

    contentHeight: root.fullScreen
      ? Math.floor(panel.maxCardHeight)
      : Math.round(Math.min(
          Math.max(panel.verticalContentInset, panelCol.implicitHeight + panel.verticalContentInset),
          panel.maxCardHeight
        ))

    // Card columns: one at the edge drawers; full screen fits as many equal
    // columns as the screen allows, each at least as wide as a card in the edge
    // drawer (panel width less its padding), filled left to right, row by row.
    readonly property real cardGap: Style.space(root.svc && root.svc.densityMetrics ? Math.max(10, root.svc.densityMetrics.groupGap) : 12)
    readonly property real minColumnWidth: Style.space(Math.max(340, root.panelWidth)) - panel.padding * 2
    readonly property var columns: root.fullScreen
      ? Policy.drawerColumns(panelCol.width, panel.minColumnWidth, panel.cardGap)
      : ({ count: 1, width: panelCol.width })

    // Drawer background: theme surface or custom color at the chosen opacity,
    // transparent in floating mode. Settings always draw the opaque theme surface. The shell's own card fill is cleared so the
    // opacity really reaches the wallpaper.
    Rectangle {
      id: panelBg
      anchors.fill: parent
      anchors.margins: -panel.padding
      color: !root.svc ? Commons.Color.popups.background
        : root.settingsOpen ? root.svc.surface : root.svc.drawerFill
      radius: Style.cornerRadius
      readonly property var shellCard: parent && parent.parent && parent.parent.borderSpec !== undefined ? parent.parent : null
      Binding {
        target: panelBg.shellCard
        when: !!panelBg.shellCard
        property: "color"
        value: "transparent"
      }
      // KeyboardPanel ignores anchor X beside a vertical bar. Move the
      // card itself to the chosen edge so its hit area moves with it.
      Binding {
        target: panelBg.shellCard
        when: !!panelBg.shellCard && panel.oppositeEdge
        property: "x"
        value: panel.morphed(panel.morphFrom.x, panel.drawerX)
      }
    }

    Column {
      id: panelCol
      width: parent.width
      spacing: Style.space(10)
      focus: true

      // Slide (from the drawer's edge) / Scale (spring pop from its top corner) open motion
      opacity: root.contentReveal
      transform: [
        Scale {
          origin.x: root.scaleOriginX(panelCol.width)
          origin.y: 0
          xScale: root.openAnim === "Scale" ? 0.84 + 0.16 * root.contentReveal : 1
          yScale: root.openAnim === "Scale" ? 0.84 + 0.16 * root.contentReveal : 1
        },
        Translate { x: root.openAnim === "Slide" ? root.slideDir * Style.space(110) * (1 - root.contentReveal) : 0 }
      ]

      Keys.onPressed: function(event) {
        // Return / Enter belong to whichever field has focus (reply, agent
        // instruction, snooze minutes); the drawer never handles them.
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) return
        if (event.key === Qt.Key_Escape) {
          if (root.focusDrawerOpen) { root.focusDrawerOpen = false; event.accepted = true; return }
          if (root.searching) { root.searching = false; root.searchQuery = ""; event.accepted = true; return }
          if (root.confirmClearPending) { root.confirmClearPending = false; event.accepted = true; return }
          if (root.focusedGroupKey) { root.unfocusGroup(); event.accepted = true; return }
          root.close()
          event.accepted = true
        } else if (event.text === "/" && !root.searching) {
          root.searching = true
          Qt.callLater(function() { searchInput.forceActiveFocus() })
          event.accepted = true
        }
      }

      // --------------------------------------------------- Header (docked V3: plain row on surface, no borders)
      Item {
        id: defaultHeader
        visible: !root.settingsOpen && !root.floatingMode
        width: parent.width
        height: Style.space(34)

        Row {
          anchors.left: parent.left
          anchors.right: dockedTools.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            width: Math.max(0, Math.min(implicitWidth, parent.width - (dockedCount.visible ? dockedCount.implicitWidth + parent.spacing : 0)))
            elide: Text.ElideRight
            text: "Notifications"
            color: root.themeInk
            font.family: root.uiFont
            font.pixelSize: Style.font.subtitle
            font.weight: Font.DemiBold
          }
          Text {
            id: dockedCount
            visible: root.newCount > 0
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Commons.I18n.formatNumber(root.newCount)
            color: root.themeMutedInk
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.Medium
            font.features: ({ "tnum": 1 })
          }
        }

        Row {
          id: dockedTools
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)
          ScopeSeg {}
          ClearAllBtn {}
          SummaryBtn {}
          RoundBtn {
            glyph: root.muted ? "\u{f009b}" : "\u{f0594}"
            label: root.muted ? String(root.statusSummary.label || "Focus active") : "Focus"
            on: root.muted || root.focusDrawerOpen
            onHit: root.openGlobalFocus()
          }
          RoundBtn { glyph: "\u{f0349}"; label: "Search"; on: root.searching; onHit: root.toggleSearch() }
          RoundBtn { glyph: "\u{f08bb}"; label: "Settings"; onHit: { root.close(); if (root.svc) root.svc.openSettings("general") } }
        }
      }

      // --------------------------------------------------- Header (floating pill bar: 44px r22, ONLY outer pill bordered)
      Item {
        visible: !root.settingsOpen && root.floatingMode
        width: parent.width
        height: Style.space(44)

        Rectangle {
          anchors.fill: floatBar
          anchors.topMargin: Style.space(3)
          anchors.bottomMargin: -Style.space(6)
          radius: floatBar.radius
          color: Qt.rgba(0, 0, 0, 0.28)
        }
        Rectangle {
          id: floatBar
          anchors.fill: parent
          radius: height / 2
          color: root.themeCard
          border.width: 1
          border.color: root.themeBorder

          Row {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(16)
            anchors.right: floatTools.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              width: Math.max(0, Math.min(implicitWidth, parent.width - (floatCount.visible ? floatCount.implicitWidth + parent.spacing : 0)))
              elide: Text.ElideRight
              text: "Notifications"
              color: root.themeInk
              font.family: root.uiFont
              font.pixelSize: Style.font.body
              font.weight: Font.DemiBold
            }
            Text {
              id: floatCount
              visible: root.newCount > 0
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Commons.I18n.formatNumber(root.newCount)
              color: root.themeMutedInk
              font.family: root.uiFont
              font.pixelSize: Style.font.caption
              font.weight: Font.Medium
              font.features: ({ "tnum": 1 })
            }
          }
          Row {
            id: floatTools
            anchors.right: parent.right
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)
            ScopeSeg {}
            ClearAllBtn {}
            SummaryBtn {}
            RoundBtn {
              glyph: root.muted ? "\u{f009b}" : "\u{f0594}"
              label: root.muted ? String(root.statusSummary.label || "Focus active") : "Focus"
              on: root.muted || root.focusDrawerOpen
              onHit: root.openGlobalFocus()
            }
            RoundBtn { glyph: "\u{f0349}"; label: "Search"; on: root.searching; onHit: root.toggleSearch() }
            RoundBtn { glyph: "\u{f08bb}"; label: "Settings"; onHit: { root.close(); if (root.svc) root.svc.openSettings("general") } }
          }
        }
      }

      // --------------------------------------------------- Pending Ask Confirm Strip
      Rectangle {
        visible: !root.settingsOpen && root.confirmClearPending
        width: parent.width
        height: Style.space(38)
        radius: Style.space(8)
        color: root.svc ? root.svc.dangerSoft : Util.alpha(root.themeDangerInk, 0.14)
        border.width: 1
        border.color: root.svc ? root.svc.dangerLine : Util.alpha(root.themeDangerInk, 0.30)

        Row {
          anchors.fill: parent
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(8)
          spacing: Style.space(8)

          Text {
            width: parent.width - confirmBtns.width - Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.tn("action.confirmClearPending", root.pendingAsks).arg(Commons.I18n.formatNumber(root.pendingAsks))
            color: root.themeInk
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          Row {
            id: confirmBtns
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Rectangle {
              activeFocusOnTab: true
              height: Style.space(26)
              width: cancelLbl.implicitWidth + Style.space(16)
              radius: Style.space(6)
              color: cancelHover.hovered ? root.themeSelected : "transparent"
              border.width: activeFocus ? 2 : 0
              border.color: Util.alpha(root.themeAccentInk, 0.65)
              Accessible.role: Accessible.Button
              Accessible.name: strings.t("action.cancel")
              HoverHandler { id: cancelHover; cursorShape: Qt.PointingHandCursor }
              Keys.onReturnPressed: function(e) { e.accepted = true; root.confirmClearPending = false }
              Keys.onSpacePressed: function(e) { e.accepted = true; root.confirmClearPending = false }
              Text {
                id: cancelLbl
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("action.cancel")
                color: root.themeInk2
                font.family: root.uiFont
                font.pixelSize: Style.font.bodySmall
              }
              MouseArea { anchors.fill: parent; onClicked: root.confirmClearPending = false }
            }

            Rectangle {
              activeFocusOnTab: true
              height: Style.space(26)
              width: dismissLbl.implicitWidth + Style.space(16)
              radius: Style.space(6)
              color: root.themeDangerInk
              border.width: activeFocus ? 2 : 0
              border.color: Util.alpha(root.themeAccentInk, 0.65)
              Accessible.role: Accessible.Button
              Accessible.name: strings.t("action.confirm")
              HoverHandler { cursorShape: Qt.PointingHandCursor }
              Keys.onReturnPressed: function(e) { e.accepted = true; root.confirmClearPending = false; if (root.svc) root.svc.clearAll() }
              Keys.onSpacePressed: function(e) { e.accepted = true; root.confirmClearPending = false; if (root.svc) root.svc.clearAll() }
              Text {
                id: dismissLbl
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("action.confirm")
                color: root.themeOnDanger
                font.family: root.uiFont
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.DemiBold
              }
              MouseArea {
                anchors.fill: parent
                onClicked: {
                  root.confirmClearPending = false
                  if (root.svc) root.svc.clearAll()
                }
              }
            }
          }
        }
      }

      // --------------------------------------------------- Search Field (well fill — fixes white-on-white bug!)
      Rectangle {
        visible: !root.settingsOpen && root.searching
        width: parent.width
        height: Style.space(32)
        radius: Style.space(7)
        color: root.themeWell
        border.width: searchInput.activeFocus ? 2 : 1
        border.color: searchInput.activeFocus ? root.themeAccentInk : root.themeBorder

        TextInput {
          id: searchInput
          anchors.left: parent.left
          anchors.right: searchClearBtn.visible ? searchClearBtn.left : parent.right
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(8)
          verticalAlignment: TextInput.AlignVCenter
          color: root.themeInk
          font.family: root.uiFont
          font.pixelSize: Style.font.bodySmall
          text: root.searchQuery
          Accessible.role: Accessible.EditableText
          Accessible.name: "Search notifications"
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
            color: root.themeMutedInk
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
          }
        }

        Rectangle {
          id: searchClearBtn
          visible: searchInput.text.length > 0
          activeFocusOnTab: true
          anchors.right: parent.right
          anchors.rightMargin: Style.space(4)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(22); height: width; radius: Style.space(5)
          color: scHover.hovered ? root.themeSelected : "transparent"
          Accessible.role: Accessible.Button
          Accessible.name: "Clear search"
          HoverHandler { id: scHover; cursorShape: Qt.PointingHandCursor }
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{f0156}"; color: root.themeMutedInk; font.family: root.iconFont; font.pixelSize: Style.font.caption }
          MouseArea { anchors.fill: parent; onClicked: { root.searchQuery = ""; searchInput.text = "" } }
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
      Rectangle {
        visible: !root.settingsOpen && root.groups.length === 0
        width: parent.width
        height: emptyCol.implicitHeight
        radius: Style.space(root.svc ? root.svc.design.radius : 10)
        color: root.floatingMode ? root.themeCard : "transparent"
        border.width: root.floatingMode ? 1 : 0
        border.color: Util.alpha(root.themeInk, 0.14)

        Column {
          id: emptyCol
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(0, parent.width - 2 * Style.space(20))
          topPadding: Style.space(28)
          bottomPadding: Style.space(28)
          spacing: Style.space(4)

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: root.searching ? strings.t("empty.filtered") : strings.t("empty.title")
            color: root.themeInk
            font.family: root.uiFont
            font.pixelSize: Style.font.body
            font.weight: Font.DemiBold
          }

          Text {
            visible: !root.searching
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: strings.t("empty.subtitle")
            color: root.themeMutedInk
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
          }
        }
      }

      // --------------------------------------------------- Focused group (drill-in)
      Column {
        id: focusView
        visible: !root.settingsOpen && !!root.focusedGroup
        width: parent.width
        spacing: Style.space(10)

        Rectangle {
          id: focusBar
          width: parent.width
          height: Style.space(40)
          radius: Style.space(10)
          color: root.themeCard
          border.width: 1
          border.color: root.floatingMode ? root.themeBorder : root.themeHairline
          property real reveal: 1
          opacity: reveal
          transform: Translate { x: Style.space(16) * (1 - focusBar.reveal) }
          NumberAnimation {
            id: focusBarAnim
            target: focusBar
            property: "reveal"
            from: 0
            to: 1
            duration: root.motion(180)
            easing.type: Easing.OutCubic
          }
          readonly property var g: root.focusedGroup || ({})

          Row {
            id: focusLead
            anchors.left: parent.left
            anchors.leftMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)
            GhostPill {
              anchors.verticalCenter: parent.verticalCenter
              glyph: "\u{f0141}"
              label: ""
              accessibleLabel: "Back to all notifications"
              pad: Style.space(14)
              onHit: root.unfocusGroup()
            }
          }
          Text {
            id: focusName
            anchors.left: focusLead.right
            anchors.leftMargin: Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, focusTools.x - focusCount.implicitWidth - Style.space(14) - x)
            textFormat: Text.PlainText
            text: String(focusBar.g.appName || "App")
            color: root.themeInk
            font.family: root.uiFont
            font.pixelSize: Style.font.body
            font.weight: Font.DemiBold
            elide: Text.ElideRight
          }
          Text {
            id: focusCount
            anchors.left: focusName.right
            anchors.leftMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u00b7 " + Commons.I18n.formatNumber(focusBar.g.items ? focusBar.g.items.length : 0)
            color: root.themeMutedInk
            font.family: root.uiFont
            font.pixelSize: Style.font.caption
            font.features: ({ "tnum": 1 })
          }
          Row {
            id: focusTools
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)
            GhostPill {
              glyph: "\u{f009b}"
              label: focusBar.width >= Style.space(460) ? "Mute" : ""
              accessibleLabel: "Mute " + String(focusBar.g.appName || "app")
              pad: label.length > 0 ? Style.space(16) : Style.space(14)
              onHit: root.openAppMute(String(focusBar.g.appKey || ""), String(focusBar.g.appName || ""))
            }
            GhostPill {
              danger: true
              label: strings.t("action.clear")
              accessibleLabel: strings.t("action.clearGroup")
              pad: Style.space(16)
              onHit: if (root.svc) root.svc.clearGroup(String(focusBar.g.groupKey || ""))
            }
          }
        }

        Flickable {
          id: focusFlick
          width: parent.width
          readonly property real maxH: Math.max(
            Style.space(120),
            panel.maxCardHeight - panel.verticalContentInset - focusView.y - focusFlick.y - Style.space(8)
          )
          readonly property real contentH: Math.max(focusCol.implicitHeight, focusCol.childrenRect.height)
          height: root.fullScreen ? maxH : Math.min(contentH, maxH)
          implicitHeight: height
          contentWidth: width
          contentHeight: contentH
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          Flow {
            id: focusCol
            width: focusFlick.width
            spacing: Style.space(6)
            readonly property var columns: root.fullScreen
              ? Policy.drawerColumns(width, panel.minColumnWidth, spacing)
              : ({ count: 1, width: width })

            Repeater {
              id: focusRepeater
              model: root.focusedGroup ? root.focusedGroup.items : []
              delegate: NotificationCard {
                id: focusCard
                required property var modelData
                required property int index
                width: focusCol.columns.width
                entry: modelData
                service: root.svc
                strings: strings
                now: root.now
                compactChild: true
                showBody: root.showBody
                unread: !modelData.quiet && Number(modelData.ts || 0) > root.readMark

                // Distinct motion per Open animation setting:
                // Fan = dock-folder drop + tilt, Slide = right-edge glide, Scale = spring pop, None = instant.
                property real reveal: root.openAnim !== "None" ? 0 : 1
                opacity: Math.min(1, reveal * 1.35)
                transform: [
                  Scale {
                    origin.x: root.openAnim === "Scale" ? root.scaleOriginX(focusCard.width) : focusCard.width / 2
                    origin.y: 0
                    xScale: root.openAnim === "Scale" ? (0.82 + 0.18 * focusCard.reveal)
                          : (root.openAnim === "Fan" ? (0.90 + 0.10 * focusCard.reveal) : 1)
                    yScale: root.openAnim === "Scale" ? (0.82 + 0.18 * focusCard.reveal)
                          : (root.openAnim === "Fan" ? (0.90 + 0.10 * focusCard.reveal) : 1)
                  },
                  Rotation {
                    origin.x: focusCard.width / 2
                    origin.y: 0
                    angle: root.openAnim === "Fan"
                      ? ((focusCard.index === 0 ? 0 : (focusCard.index % 2 === 1 ? -1.8 : 1.8)) * (1 - focusCard.reveal))
                      : 0
                  },
                  Translate {
                    x: root.openAnim === "Slide" ? root.slideDir * Style.space(110) * (1 - focusCard.reveal) : 0
                    y: root.openAnim === "Fan"
                      ? -(Style.space(26) + Math.min(focusCard.index, 5) * Style.space(54)) * (1 - focusCard.reveal)
                      : 0
                  }
                ]
                function play(i, step) {
                  cardAnim.stop()
                  cardPause.duration = root.motion(Policy.fanDelay(i, step))
                  cardRevealAnim.duration = root.motion(root.openAnim === "Fan" ? 340 : 250)
                  cardRevealAnim.easing.type = root.openAnim === "Slide" ? Easing.OutQuart : Easing.OutBack
                  cardRevealAnim.easing.overshoot = root.openAnim === "Scale" ? 0.8 : (root.openAnim === "Fan" ? 0.55 : 0)
                  reveal = 0
                  cardAnim.start()
                }
                function settle() { cardAnim.stop(); reveal = 1 }
                SequentialAnimation {
                  id: cardAnim
                  PauseAnimation { id: cardPause; duration: 0 }
                  NumberAnimation {
                    id: cardRevealAnim
                    target: focusCard
                    property: "reveal"
                    from: 0
                    to: 1
                    duration: 340
                    easing.type: Easing.OutBack
                    easing.overshoot: 0.55
                  }
                }

                onCardClicked: if (root.svc) root.svc.focusEntryApp(modelData)
                onClearRequested: if (root.svc) root.svc.clearOne(String(modelData.key || ""))
                onSnoozeRequested: function(minutes) { if (root.svc) root.svc.snoozeEntries([String(modelData.key || "")], minutes) }
                onMuteAppRequested: root.openAppMute(String(focusBar.g.appKey || ""), String(focusBar.g.appName || ""))
                onActionTriggered: function(actionId) { if (root.svc) root.svc.invokeAction(String(modelData.key || ""), actionId) }
                onReplySubmitted: function(text) { if (root.svc) root.svc.sendReply(String(modelData.key || ""), text) }
              }
            }
          }
        }
      }

      PluginViews {
        width: parent.width
        visible: !root.settingsOpen && !root.focusedGroup
        bridge: root.svc ? root.svc.plugins : null
        service: root.svc
        ink: root.themeInk
      }

      // --------------------------------------------------- AI summary (Omarchy's default agent, a few short lines)
      Rectangle {
        id: summaryCard
        objectName: "watchoutAiSummary"
        readonly property bool hasContent: !!root.svc && (root.svc.aiSummaryBusy || root.svc.aiSummaryText.length > 0 || root.svc.aiSummaryError.length > 0)
        visible: root.canClearAll && !!root.svc && root.svc.aiSummaryMode !== "Off" && hasContent
        width: parent.width
        height: summaryCol.implicitHeight + Style.space(24)
        radius: Style.space(12)
        color: root.themeCard
        border.width: 1
        border.color: root.themeBorder

        Column {
          id: summaryCol
          x: Style.space(14)
          y: Style.space(12)
          width: parent.width - Style.space(28)
          spacing: Style.space(6)

          Item {
            width: parent.width
            height: Style.space(22)
            Row {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "\u{f0674}"
                color: root.themeAccentInk
                font.family: root.iconFont
                font.pixelSize: Style.font.bodySmall
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: strings.t("summary.title")
                color: root.themeInk
                font.family: root.uiFont
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.DemiBold
              }
              Text {
                visible: !!root.svc && root.svc.aiSummaryAgent.length > 0 && !root.svc.aiSummaryBusy
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "· " + (root.svc ? root.svc.aiSummaryAgent : "")
                color: root.themeMutedInk
                font.family: root.uiFont
                font.pixelSize: Style.font.caption
              }
              Text {
                visible: !!root.svc && root.svc.aiSummaryStale && !root.svc.aiSummaryBusy
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "· " + strings.t("summary.stale")
                color: root.themeAccentInk
                font.family: root.uiFont
                font.pixelSize: Style.font.caption
              }
            }
            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)
              RoundBtn {
                objectName: "watchoutSummaryRefresh"
                visible: !!root.svc && !root.svc.aiSummaryBusy
                width: Style.space(24)
                glyph: "\u{f0450}"
                label: strings.t("summary.refresh")
                onHit: if (root.svc) root.svc.summarizeAll()
              }
              RoundBtn {
                width: Style.space(24)
                glyph: "\u{f0156}"
                label: strings.t("summary.dismiss")
                onHit: if (root.svc) root.svc.dismissAiSummary()
              }
            }
          }

          Text {
            width: parent.width
            visible: !!root.svc && root.svc.aiSummaryBusy
            textFormat: Text.PlainText
            text: strings.t("summary.busy")
            color: root.themeMutedInk
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            SequentialAnimation on opacity {
              running: summaryCard.visible && !!root.svc && root.svc.aiSummaryBusy
              loops: Animation.Infinite
              NumberAnimation { from: 1; to: 0.45; duration: 700; easing.type: Easing.InOutSine }
              NumberAnimation { from: 0.45; to: 1; duration: 700; easing.type: Easing.InOutSine }
            }
          }
          Text {
            width: parent.width
            visible: !!root.svc && !root.svc.aiSummaryBusy && root.svc.aiSummaryText.length > 0
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            lineHeight: 1.15
            text: root.svc ? root.svc.aiSummaryText : ""
            color: root.themeInk2
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
          }
          Text {
            width: parent.width
            visible: !!root.svc && !root.svc.aiSummaryBusy && root.svc.aiSummaryText.length === 0 && root.svc.aiSummaryError.length > 0
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.svc ? root.svc.aiSummaryError : ""
            color: root.themeDangerInk
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
          }
        }
      }

      // --------------------------------------------------- Grouped Notification List (NEW / EARLIER sections)
      Flickable {
        id: groupFlick
        objectName: "watchoutCardGrid"
        visible: !root.settingsOpen && root.groups.length > 0 && !root.focusedGroup
        width: parent.width
        readonly property real maxH: Math.max(
          Style.space(120),
          panel.maxCardHeight - panel.verticalContentInset - groupFlick.y - Style.space(8)
        )
        readonly property real contentH: Math.max(groupListCol.implicitHeight, groupListCol.height, groupListCol.childrenRect.height)
        height: root.fullScreen ? maxH : Math.min(contentH, maxH)
        implicitHeight: height
        contentWidth: width
        contentHeight: contentH
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: groupListCol
          width: groupFlick.width
          spacing: Style.space(10)

          Text {
            visible: root.newGroups.length > 0 && root.earlierGroups.length > 0
            textFormat: Text.PlainText
            text: strings.t("section.new").toUpperCase()
            color: root.themeMutedInk
            font.family: root.uiFont
            font.pixelSize: Style.font.caption - 1
            font.weight: Font.DemiBold
            font.letterSpacing: 0.7
          }

          Flow {
            id: groupCol
            width: parent.width
            spacing: panel.cardGap

            Repeater {
              id: groupRepeater
              model: root.newGroups.length > 0 && root.earlierGroups.length > 0 ? root.newGroups : root.groups
              delegate: StackedGroup {
                required property var modelData
                required property int index
                width: panel.columns.width
                group: modelData
                service: root.svc
                strings: strings
                now: root.now
                readMark: root.readMark
                showBody: root.showBody
                Component.onCompleted: if (root.cascadeAt > 0 && Date.now() - root.cascadeAt < 300) play(index, root.cascadeStep)

                onFocusRequested: root.focusGroup(String(modelData.groupKey || ""))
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

          Text {
            visible: root.newGroups.length > 0 && root.earlierGroups.length > 0
            topPadding: Style.space(6)
            textFormat: Text.PlainText
            text: strings.t("section.earlier").toUpperCase()
            color: root.themeMutedInk
            font.family: root.uiFont
            font.pixelSize: Style.font.caption - 1
            font.weight: Font.DemiBold
            font.letterSpacing: 0.7
          }

          Flow {
            visible: root.newGroups.length > 0 && root.earlierGroups.length > 0
            width: parent.width
            spacing: panel.cardGap

            Repeater {
              model: root.newGroups.length > 0 && root.earlierGroups.length > 0 ? root.earlierGroups : []
              delegate: StackedGroup {
                required property var modelData
                required property int index
                width: panel.columns.width
                group: modelData
                service: root.svc
                strings: strings
                now: root.now
                readMark: root.readMark
                showBody: root.showBody

                onFocusRequested: root.focusGroup(String(modelData.groupKey || ""))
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
}
