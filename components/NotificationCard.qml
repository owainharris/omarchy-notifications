import QtQuick 6.11
import "../lib/Policy.js" as Policy
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

FocusScope {
  id: root
  activeFocusOnTab: true

  // V3 centralized tokens from Service.qml
  readonly property color themeSurface: service ? service.surface : Commons.Color.popups.background
  readonly property color surfaceBg: service ? service.cardSurface : themeSurface
  readonly property color surfaceHoverBg: service ? service.hoverSurface : Qt.tint(surfaceBg, Util.alpha(textPrimary, 0.05))
  readonly property color surfaceSelectedBg: service ? service.selectedSurface : Qt.tint(surfaceBg, Util.alpha(textPrimary, 0.08))
  readonly property color wellBg: service ? service.wellSurface : Qt.darker(surfaceBg, 1.15)
  readonly property color textPrimary: service ? service.ink : Commons.Color.popups.text
  readonly property color textSecondary: service ? service.ink2 : Util.alpha(textPrimary, 0.72)
  readonly property color textMuted: service ? service.ink3 : Util.alpha(textPrimary, 0.58)
  readonly property color textDim: service ? service.ink4 : Util.alpha(textPrimary, 0.40)
  readonly property color themeOnAccent: service ? service.onAccent : Commons.Color.background
  readonly property color themeOnDanger: service ? service.onDanger : themeOnAccent
  readonly property color themeDangerInk: service ? service.dangerInk : Commons.Color.urgent
  readonly property color themeAccentInk: service ? service.accentInk : Commons.Color.accent
  readonly property color themeAccentHover: service ? service.accentHover : Qt.lighter(themeAccentInk, 1.08)
  readonly property color accentSoft: service ? service.accentSoft : Util.alpha(themeAccentInk, 0.14)
  readonly property color accentWash: service ? service.accentWash : Qt.tint(surfaceBg, Util.alpha(themeAccentInk, 0.06))
  readonly property color accentLine: service ? service.accentLine : Util.alpha(themeAccentInk, 0.30)
  readonly property color dangerSoft: service ? service.dangerSoft : Util.alpha(themeDangerInk, 0.14)
  readonly property color dangerWash: service ? service.dangerWash : Qt.tint(surfaceBg, Util.alpha(themeDangerInk, 0.06))
  readonly property color dangerLine: service ? service.dangerLine : Util.alpha(themeDangerInk, 0.30)
  readonly property color hairline: service ? service.hairline : Util.alpha(textPrimary, 0.06)
  readonly property color borderLine: service ? service.borderLine : Util.alpha(textPrimary, 0.10)
  readonly property bool lightSurface: service ? service.lightSurface : false
  readonly property string uiFont: service ? service.uiFont : "Adwaita Sans"
  readonly property string monoFont: service ? service.monoFont : Style.font.family
  readonly property string iconFont: service ? service.iconFont : Style.font.family

  property var entry: ({})
  property var service: null
  property var strings: null
  property double now: Date.now()
  property bool compact: false         // true in collapsed stack front or live toast
  property bool compactChild: false    // true inside expanded stack drill-in (drops repeated app row)
  property bool showBody: true
  property bool showStackHint: false
  property int stackExtraCount: 0
  property bool stackHasPendingAsk: false
  property bool isBanner: false
  property bool unread: false
  property bool snoozing: false
  readonly property bool allowSnooze: !!(entry && entry.key) && !!service && typeof service.snoozeEntries === "function"
  readonly property int defaultSnoozeMin: service && service.policy ? Policy.clampSnoozeMinutes((service.policy.general || {}).defaultSnoozeMin) : 15
  onSnoozingChanged: if (snoozing && isBanner && service && entry.key) service.holdBanner(entry.key)
  function requestSnooze(minutes) {
    snoozing = false
    snoozeRequested(Policy.clampSnoozeMinutes(minutes))
  }

  property bool composing: false
  readonly property string entryIdentity: String(entry.key || "") + "/" + String(entry.revision || 0)
  onEntryIdentityChanged: {
    composing = false
    snoozing = false
    overflowOpen = false
    replyOpen = false
    if (replyInput) replyInput.clear()
  }
  readonly property string agentHelper: decodeURIComponent(Qt.resolvedUrl("../bin/send-to-agent").toString().replace(/^file:\/\//, ""))
  property var skills: []
  Process {
    id: discover
    command: [root.agentHelper, "--skills"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.skills = ["None"].concat(JSON.parse(text))
        picker.currentIndex = Math.max(0, root.skills.indexOf(Policy.diagnosisSkill(root.entry)))
      }
    }
  }
  onComposingChanged: {
    if (isBanner) replyFocusChanged(composing)
    if (composing) {
      instruction.clear()
      discover.running = true
      Qt.callLater(function() { if (root.composing) instruction.forceActiveFocus() })
    }
  }
  Component.onDestruction: if (isBanner && composing) replyFocusChanged(false)
  property bool previewOpen: false
  onEntryChanged: previewOpen = false
  signal cardClicked()
  signal clearRequested()
  signal hidePopupRequested()
  signal snoozeRequested(int minutes)
  signal muteAppRequested()
  signal actionTriggered(string actionId)
  signal replySubmitted(string text)
  signal replyFocusChanged(bool focused)

  readonly property bool isLive: !!entry.live
  readonly property bool isCursorApproval: Policy.isCursorApproval(entry)
  readonly property bool isCritical: Policy.isCriticalAlert(entry)
  readonly property bool hasActions: !!(entry && entry.actions && entry.actions.length > 0)
  readonly property bool hasInlineReply: !!entry.hasInlineReply
  readonly property var codes: (entry && entry.codes && entry.codes.length !== undefined) ? entry.codes : []
  readonly property bool isInteractive: !entry.isMedia && isLive && (hasActions || hasInlineReply)
  readonly property bool isApprovalCard: isCursorApproval || (isInteractive && !isCritical)
  readonly property bool replyOnly: hasInlineReply && !hasActions
  property bool replyOpen: false
  property string copiedCode: ""
  property bool copiedAll: false
  property string pressedEntryIdentity: ""

  // Card style effects (Settings › Appearance › Card style).
  readonly property bool retroStyle: !!(service && service.retroStyle)
  readonly property bool synthwaveStyle: !!(service && service.synthwaveStyle)
  readonly property bool glowing: !!(service && service.glow)
  readonly property color glowColor: service && service.glow ? service.glowColor : "transparent"
  readonly property real glowSpread: service && service.glowSpread !== undefined ? service.glowSpread : 0.4
  readonly property real cardRadius: Style.space(service && service.cardRadiusPt !== undefined ? service.cardRadiusPt : 12)
  readonly property real inset: Style.space(service && service.densityMetrics ? service.densityMetrics.cardPadding : 14)
  readonly property bool floating: !isBanner && !!service && service.showDrawerBackground === false
  readonly property bool elevated: floating || isBanner
  readonly property bool hot: cardHover.hovered || root.activeFocus || snoozing || overflowOpen || composing
  readonly property bool awaitingDecision: isLive && (hasInlineReply || (entry.actions && entry.actions.length > 1))
  readonly property string sourceKind: Policy.entrySource(entry)
  property bool overflowOpen: false

  readonly property var actionRuns: service && service.actionRunsByKey && entry.key ? (service.actionRunsByKey[entry.key] || []) : []
  readonly property var latestRun: {
    var runs = actionRuns
    for (var i = runs.length - 1; i >= 0; i--) if (runs[i].status === "running") return runs[i]
    return runs.length ? runs[runs.length - 1] : null
  }
  readonly property var approvals: {
    var list = service && service.actionApprovals ? service.actionApprovals : []
    return list.filter(function(a) { return a.key === entry.key })
  }
  readonly property var matchingRules: overflowOpen && service && typeof service.matchingActionsFor === "function" && entry.key
    ? service.matchingActionsFor(entry.key) : []
  property string actionNotice: ""
  function runRule(rule) {
    if (!service || !entry.key) return
    var err = service.runAction(entry.key, rule.id)
    var ai = rule.action && rule.action.type === "default-ai"
    actionNotice = err ? err : (ai ? t("action.awaitingApproval", "%1 is waiting for your approval") : t("action.runStarted", "%1 started")).arg(String(rule.name))
    actionNoticeTimer.restart()
    if (!err) overflowOpen = false
  }
  Timer {
    id: actionNoticeTimer
    interval: 2600
    onTriggered: root.actionNotice = ""
  }

  function motion(ms) { return service && typeof service.motion === "function" ? service.motion(ms) : Style.duration(ms) }

  function sendToAgent() {
    if (discover.running || picker.currentIndex < 0) return
    Quickshell.execDetached([root.agentHelper, "--send", Policy.agentPrompt(entry,
      picker.currentIndex > 0 ? picker.currentText : "", instruction.text)])
    root.composing = false
  }

  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_Delete && !root.isInteractive) {
      root.clearRequested()
      event.accepted = true
    } else if (event.key === Qt.Key_Escape && (root.overflowOpen || root.snoozing || root.composing || root.previewOpen)) {
      root.overflowOpen = false
      root.snoozing = false
      root.composing = false
      root.previewOpen = false
      event.accepted = true
    } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && root.activeFocus && !replyInput.activeFocus && !instruction.activeFocus && !snoozeMinutes.activeFocus) {
      if (root.isCursorApproval && root.isLive) {
        root.actionTriggered("approve")
      } else {
        root.cardClicked()
      }
      event.accepted = true
    }
  }

  // V3 Action button: primary (accent fill + dark surface ink), neutral (S3 fill + ink1),
  // textOnly (quiet text button), accentSoft (soft accent wash + accent ink),
  // dangerSoft (soft danger wash + danger ink), or ghost icon.
  component V3Btn: Rectangle {
    id: btn
    property string glyph: ""
    property string label: ""
    property string variant: "neutral" // primary | neutral | text | accentSoft | dangerSoft | icon
    property bool active: false
    // Horizontal padding, and a square glyph-only form for tight rows.
    property real hpad: variant === "text" ? Style.space(10) : Style.space(22)
    property bool iconOnly: false
    // Width with the label shown, whatever iconOnly is.
    readonly property real labeledWidth: btnGlyph.implicitWidth + (label.length > 0 ? btnRow.spacing + btnLabel.implicitWidth : 0) + hpad
    signal hit()
    activeFocusOnTab: true
    readonly property bool isIcon: variant === "icon"
    height: isIcon ? Style.space(24) : Style.space(28)
    width: isIcon || iconOnly ? height : btnRow.implicitWidth + hpad
    radius: isIcon ? Style.space(6) : Style.space(7)
    color: {
      if (variant === "primary") return btnHover.hovered ? root.themeAccentHover : root.themeAccentInk
      if (variant === "accentSoft") return btnHover.hovered
        ? Qt.tint(root.accentSoft, Util.alpha(root.themeAccentInk, 0.14))
        : Qt.tint(root.accentSoft, Util.alpha(root.themeAccentInk, 0.05))
      if (variant === "dangerSoft") return btnHover.hovered ? Qt.tint(root.dangerSoft, Util.alpha(root.themeDangerInk, 0.08)) : root.dangerSoft
      if (variant === "text") return btnHover.hovered ? Util.alpha(root.textPrimary, 0.06) : "transparent"
      if (isIcon) return (active || btnHover.hovered) ? root.surfaceSelectedBg : "transparent"
      return (active || btnHover.hovered) ? Qt.tint(root.surfaceSelectedBg, Util.alpha(root.textPrimary, 0.06)) : root.surfaceSelectedBg
    }
    border.width: btn.activeFocus ? 2 : (variant === "accentSoft" ? 1 : 0)
    border.color: btn.activeFocus ? Util.alpha(root.themeAccentInk, 0.65)
      : Util.alpha(root.themeAccentInk, root.lightSurface ? 0.36 : 0.42)
    Accessible.role: Accessible.Button
    Accessible.name: label
    Behavior on color { ColorAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }
    Keys.onReturnPressed: function(e) { e.accepted = true; btn.hit() }
    Keys.onEnterPressed: function(e) { e.accepted = true; btn.hit() }
    Keys.onSpacePressed: function(e) { e.accepted = true; btn.hit() }
    Row {
      id: btnRow
      anchors.centerIn: parent
      spacing: Style.space(6)
      Text {
        id: btnGlyph
        visible: btn.glyph.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: btn.glyph
        color: btn.variant === "primary" ? root.themeOnAccent
          : btn.variant === "accentSoft" ? root.themeAccentInk
          : btn.variant === "dangerSoft" ? root.themeDangerInk
          : btn.isIcon ? (btn.active ? root.themeAccentInk : btnHover.hovered ? root.textPrimary : root.textMuted)
          : root.textPrimary
        font.family: root.iconFont
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        id: btnLabel
        visible: !btn.isIcon && !btn.iconOnly && btn.label.length > 0
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, Style.space(200))
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: btn.label
        color: btn.variant === "primary" ? root.themeOnAccent
          : btn.variant === "accentSoft" ? root.themeAccentInk
          : btn.variant === "dangerSoft" ? root.themeDangerInk
          : btn.variant === "text" ? (btnHover.hovered ? root.textPrimary : root.textSecondary)
          : root.textPrimary
        font.family: root.uiFont
        font.pixelSize: Style.font.bodySmall
        font.weight: (btn.variant === "primary" || btn.variant === "accentSoft") ? Font.DemiBold : Font.Medium
      }
    }
    HoverHandler { id: btnHover; cursorShape: Qt.PointingHandCursor }
    MouseArea {
      anchors.fill: parent
      onClicked: function(mouse) { mouse.accepted = true; btn.hit() }
    }
  }

  implicitHeight: cardRect.implicitHeight
  height: implicitHeight

  Accessible.role: Accessible.ListItem
  Accessible.name: (entry.app ? String(entry.app) + ": " : "") + String(entry.summary || "")

  function t(key, fallback) {
    if (!strings) return fallback || key
    var val = strings.t(key)
    return (val && val !== key) ? val : (fallback || key)
  }

  function formatAgo() {
    var ts = Number(entry.ts || 0)
    if (!ts) return ""
    var sec = Math.max(0, Math.floor((now - ts) / 1000))
    if (sec < 60) return t("time.now", "now")
    var min = Math.floor(sec / 60)
    if (min < 60) return t("time.min", "%1m ago").arg(Commons.I18n.formatNumber(min))
    var hrs = Math.floor(min / 60)
    if (hrs < 24) return t("time.hour", "%1h ago").arg(Commons.I18n.formatNumber(hrs))
    var then = new Date(ts)
    var yest = new Date(now - 86400000)
    if (then.toDateString() === yest.toDateString()) return t("time.yesterday", "Yesterday")
    var locale = Qt.locale(Commons.I18n.formatLocale)
    return locale.toString(then, "ddd HH:mm")
  }

  function iconSource() {
    var raw = String(entry.icon || "")
    if (Policy.localImagePath(raw)) return Policy.localImageUrl(raw)
    if (/^[\w.-]+$/.test(raw)) {
      var direct = Quickshell.iconPath(raw, true)
      if (direct) return direct
    }
    var deKey = String(entry.desktopEntry || "").replace(/\.desktop$/, "").trim()
    if (deKey) {
      var de = DesktopEntries.byId(deKey)
      if (de && de.icon) {
        if (Policy.localImagePath(de.icon)) return Policy.localImageUrl(de.icon)
        var fromDe = Quickshell.iconPath(de.icon, true)
        if (fromDe) return fromDe
      }
      var byDe = Quickshell.iconPath(deKey, true)
      if (byDe) return byDe
    }
    var appSlug = Policy.normalizeAppKey("", entry.app)
    if (appSlug && appSlug !== "system") {
      var byApp = Quickshell.iconPath(appSlug, true)
      if (byApp) return byApp
    }
    return ""
  }

  function copyNotificationText() {
    var parts = []
    if (entry.summary) parts.push(String(entry.summary))
    if (entry.body) parts.push(String(entry.body))
    var text = parts.join("\n").trim()
    if (!text) return
    if (root.service && typeof root.service.copyText === "function") {
      root.service.copyText(text)
    }
    root.copiedAll = true
    copyAllTimer.restart()
  }

  Timer {
    id: copyAllTimer
    interval: 1400
    onTriggered: root.copiedAll = false
  }

  function appInitial() {
    var name = String(entry.app || "S").trim()
    return name ? name.charAt(0).toUpperCase() : "S"
  }

  Timer {
    id: copyFeedbackTimer
    interval: 1400
    onTriggered: root.copiedCode = ""
  }

  // Soft elevation shadow for floating mode and live banners.
  Rectangle {
    visible: root.elevated
    anchors.fill: cardRect
    anchors.topMargin: Style.space(3)
    anchors.bottomMargin: -Style.space(7)
    anchors.leftMargin: Style.space(3)
    anchors.rightMargin: Style.space(3)
    radius: root.cardRadius + Style.space(2)
    color: root.lightSurface ? Qt.rgba(0.08, 0.10, 0.20, 0.08) : Qt.rgba(0, 0, 0, 0.24)
  }
  Rectangle {
    visible: root.elevated
    anchors.fill: cardRect
    anchors.topMargin: Style.space(1)
    anchors.bottomMargin: -Style.space(2)
    radius: root.cardRadius
    color: root.lightSurface ? Qt.rgba(0.08, 0.10, 0.20, 0.05) : Qt.rgba(0, 0, 0, 0.18)
  }

  // Neon halo around the card in Retro and Synthwave.
  Rectangle {
    visible: root.glowing && root.glowSpread > 0
    anchors.fill: cardRect
    radius: root.cardRadius
    color: "transparent"
    border.width: Style.space(root.synthwaveStyle ? 1 + 5 * root.glowSpread : 2)
    border.color: root.isCritical ? root.themeDangerInk : root.glowColor
    opacity: root.synthwaveStyle ? Math.min(1, 0.25 + root.glowSpread) : (cardHover.hovered || root.activeFocus ? 0.8 : 0.55)
    layer.enabled: visible && root.glowSpread > 0
    layer.effect: MultiEffect {
      blurEnabled: true
      blur: 1.0
      blurMax: Math.round(4 + 52 * root.glowSpread)
      autoPaddingEnabled: true
    }
  }

  Rectangle {
    id: cardRect
    anchors.left: parent.left
    anchors.right: parent.right
    implicitHeight: contentCol.implicitHeight + 2 * root.inset + (toastProgressBar.visible ? Style.space(3) : 0)
    radius: root.cardRadius
    clip: true
    color: {
      if (root.isCritical) return cardHover.hovered ? Qt.tint(root.dangerWash, Util.alpha(root.textPrimary, 0.03)) : root.dangerWash
      if (root.isApprovalCard) return cardHover.hovered ? Qt.tint(root.accentWash, Util.alpha(root.textPrimary, 0.03)) : root.accentWash
      return cardHover.hovered ? root.surfaceHoverBg : root.surfaceBg
    }
    border.width: {
      if (root.activeFocus) return 2
      if (root.isCritical || root.isApprovalCard || root.elevated || root.lightSurface) return 1
      return (root.service && root.service.design && root.service.design.border === "None" && root.service.cardStyle === "modern") ? 0 : 1
    }
    border.color: {
      if (root.activeFocus) return Util.alpha(root.themeAccentInk, 0.65)
      if (root.isCritical) return root.dangerLine
      if (root.isApprovalCard) return root.accentLine
      if (root.elevated) return root.borderLine
      return root.service ? root.service.outline : root.hairline
    }

    Behavior on color {
      ColorAnimation { duration: root.motion(110); easing.type: Easing.OutCubic }
    }

    HoverHandler {
      id: cardHover
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onPressed: function(mouse) {
        root.pressedEntryIdentity = root.entryIdentity
        if (mouse.button === Qt.RightButton) {
          if (root.isBanner) root.hidePopupRequested()
          else if (!root.isInteractive) root.clearRequested()
        }
      }
      onClicked: function(mouse) {
        if (mouse.button !== Qt.LeftButton) return
        if (root.pressedEntryIdentity !== root.entryIdentity) return
        if (!root.showStackHint && root.service && root.service.clickToCopy) {
          root.copyNotificationText()
          return
        }
        root.cardClicked()
      }
    }

    Column {
      id: contentCol
      x: root.inset
      y: root.inset
      width: parent.width - 2 * root.inset
      spacing: Style.space(6)
      // Phosphor or neon bloom on text and controls.
      layer.enabled: root.glowing && root.glowSpread > 0
      layer.effect: MultiEffect {
        shadowEnabled: root.glowSpread > 0
        shadowColor: root.glowColor
        shadowBlur: root.synthwaveStyle ? Math.min(1, 0.25 + root.glowSpread) : 0.45
        shadowOpacity: root.synthwaveStyle ? Math.min(1, 0.2 + root.glowSpread) : 0.8
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 0
        blurMax: root.synthwaveStyle ? Math.round(4 + 28 * root.glowSpread) : 10
        autoPaddingEnabled: true
      }

      // Row 1: 22px app tile + app name + tag/stack count + fixed top-right timestamp
      // with hover/focus-within action cluster (✦ ··· ×) appearing just left of the timestamp.
      Item {
        id: headerRow
        visible: !root.compactChild
        width: parent.width
        height: Style.space(22)

        Row {
          id: leftMeta
          anchors.left: parent.left
          anchors.right: rightMetaCluster.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(7)

          // Fixed S3 icon plate so dark logos (e.g. Linear) remain legible.
          Rectangle {
            id: iconBox
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(22)
            height: width
            radius: Style.space(6)
            color: root.isCritical ? root.dangerSoft : root.isApprovalCard ? root.accentSoft : root.surfaceSelectedBg
            clip: true

            Image {
              id: appImg
              anchors.fill: parent
              anchors.margins: Style.space(3)
              source: root.iconSource()
              fillMode: Image.PreserveAspectFit
              asynchronous: true
              cache: false
              sourceSize.width: Style.space(32)
              sourceSize.height: Style.space(32)
              visible: status === Image.Ready
            }

            Text {
              anchors.centerIn: parent
              visible: appImg.status !== Image.Ready
              textFormat: Text.PlainText
              text: root.isCritical ? "!" : root.appInitial()
              color: root.isCritical ? root.themeDangerInk : root.isApprovalCard ? root.themeAccentInk : root.textPrimary
              font.family: root.uiFont
              font.pixelSize: Style.font.caption
              font.weight: Font.Bold
            }
          }

          Text {
            id: appLabel
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(Style.space(40), leftMeta.width - iconBox.width - metaTag.width - Style.space(18)))
            textFormat: Text.PlainText
            text: String(entry.app || "System")
            color: root.textSecondary
            font.family: root.uiFont
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
            elide: Text.ElideRight
          }

          Row {
            id: metaTag
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(5)
            visible: root.isApprovalCard || root.isCritical || root.sourceKind === "webhook" || (root.showStackHint && root.stackExtraCount > 0)

            Rectangle {
              visible: root.isApprovalCard
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(6)
              height: width
              radius: width / 2
              color: root.themeAccentInk
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: {
                if (root.isApprovalCard) return root.t("status.needsApproval", "Needs approval")
                if (root.isCritical) return "\u00b7 " + root.t("status.critical", "Critical")
                if (root.showStackHint && root.stackExtraCount > 0) return "\u00b7 " + Commons.I18n.formatNumber(root.stackExtraCount + 1)
                if (root.sourceKind === "webhook") return "\u00b7 " + root.t("source.webhook", "Webhook")
                return ""
              }
              color: root.isApprovalCard || root.stackHasPendingAsk ? root.themeAccentInk
                : root.isCritical ? root.themeDangerInk : root.textMuted
              font.family: root.uiFont
              font.pixelSize: Style.font.caption
              font.weight: (root.isApprovalCard || root.isCritical || root.stackHasPendingAsk) ? Font.DemiBold : Font.Medium
              font.features: ({ "tnum": 1 })
            }
          }
        }

        // Right cluster: hover/focus-within icons (✦ ··· ×) sit LEFT of the fixed timestamp.
        Row {
          id: rightMetaCluster
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)

          Row {
            id: hoverCluster
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)
            opacity: root.hot ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }

            // Send to AI, Copy, Snooze, Mute and Close sit in the action row
            // below; ··· opens the Actions rules that match this card.
            V3Btn {
              variant: "icon"
              glyph: "\u{f01d8}"
              label: root.t("action.more", "More actions")
              active: root.overflowOpen
              onHit: root.overflowOpen = !root.overflowOpen
            }
          }

          Text {
            id: timeLabel
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: Style.space(4)
            textFormat: Text.PlainText
            text: root.formatAgo()
            color: root.textMuted
            font.family: root.uiFont
            font.pixelSize: Style.font.caption
            font.features: ({ "tnum": 1 })
          }
        }
      }

      // Main title + body + optional media thumbnail
      Row {
        width: parent.width
        layoutDirection: entry.isMedia ? Qt.LeftToRight : Qt.RightToLeft
        spacing: thumb.visible ? Style.space(10) : 0

        Loader {
          id: thumb
          active: !!(root.service && root.service.showMediaThumbnails && root.showBody && !root.codes.length && entry.mediaKind)
          visible: active && !!item && item.hasSource
          width: Style.space(entry.isMedia ? 48 : root.compact ? 56 : 64)
          height: width
          sourceComponent: MediaThumb {
            entry: root.entry
            service: root.service
            onActivated: {
              root.previewOpen = !root.previewOpen
              if (root.previewOpen) root.service.holdBanner(entry.key)
            }
          }
        }

        Column {
          width: parent.width - (thumb.visible ? thumb.width + parent.spacing : 0)
          spacing: Style.space(4)

          // Title row (read/unread dimming: unread = ink1 DemiBold, read = ink2 Medium — no blue dots!)
          Item {
            width: parent.width
            height: titleText.implicitHeight
            // Stacked cards keep it for their ··· and time even with no summary.
            visible: titleText.text.length > 0 || root.compactChild

            Text {
              id: titleText
              width: parent.width - (compactChildMeta.visible ? compactChildMeta.implicitWidth + Style.space(8) : 0)
              textFormat: Text.PlainText
              text: (root.retroStyle && entry.summary ? "> " : "") + String(entry.summary || "")
              color: (root.unread || root.isInteractive || root.isCritical || root.isBanner) ? root.textPrimary : root.textSecondary
              font.family: root.uiFont
              font.pixelSize: Style.font.body
              font.weight: (root.unread || root.isInteractive || root.isCritical || root.isBanner) ? Font.DemiBold : Font.Medium
              wrapMode: Text.Wrap
              maximumLineCount: entry.isMedia ? 1 : 2
              elide: Text.ElideRight
            }

            // Cards inside an expanded stack drop the header, so its ··· sits
            // beside the timestamp here.
            Row {
              id: compactChildMeta
              visible: root.compactChild
              anchors.right: parent.right
              anchors.top: parent.top
              spacing: Style.space(4)
              V3Btn {
                anchors.verticalCenter: compactChildTime.verticalCenter
                opacity: root.hot ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }
                variant: "icon"
                glyph: "\u{f01d8}"
                label: root.t("action.more", "More actions")
                active: root.overflowOpen
                onHit: root.overflowOpen = !root.overflowOpen
              }
              Text {
                id: compactChildTime
                textFormat: Text.PlainText
                text: root.formatAgo()
                color: root.textMuted
                font.family: root.uiFont
                font.pixelSize: Style.font.caption
                font.features: ({ "tnum": 1 })
              }
            }
          }

          // Cursor approval command block renders in a mono well for clear separation from prose.
          Rectangle {
            visible: root.showBody && root.isCursorApproval && String(entry.body || "").length > 0
            width: parent.width
            height: cmdText.implicitHeight + Style.space(14)
            radius: Style.space(7)
            color: root.wellBg
            border.width: 1
            border.color: root.hairline
            Text {
              id: cmdText
              x: Style.space(10)
              y: Style.space(7)
              width: parent.width - Style.space(20)
              textFormat: Text.PlainText
              text: String(entry.body || "")
              color: root.textPrimary
              font.family: root.monoFont
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WrapAnywhere
              maximumLineCount: 4
              elide: Text.ElideRight
            }
          }

          // Standard notification body prose in Adwaita Sans ink2.
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: String(entry.body || "")
            visible: root.showBody && !root.isCursorApproval && text.length > 0
            color: root.textSecondary
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            lineHeight: 1.25
            wrapMode: Text.Wrap
            maximumLineCount: entry.isMedia ? 1 : root.compact ? 2 : 4
            elide: Text.ElideRight
          }

          Text {
            visible: !entry.isMedia && Number(entry.updateCount || 0) > 1
            textFormat: Text.PlainText
            text: root.strings
              ? root.strings.tn("updatedCount", Number(entry.updateCount)).arg(Commons.I18n.formatNumber(Number(entry.updateCount)))
              : ("Updated " + Number(entry.updateCount) + " times")
            color: root.textMuted
            font.family: root.uiFont
            font.pixelSize: Style.font.caption
            font.features: ({ "tnum": 1 })
          }
        }
      }

      // Expandable image preview
      Loader {
        width: parent.width
        active: root.previewOpen && thumb.visible
        visible: active
        sourceComponent: Column {
          spacing: Style.space(6)
          SizedImage {
            width: parent.width
            height: Math.min(width * 0.62, Style.space(240))
            url: thumb.item.sources[thumb.item.failed] || ""
            crop: false
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              Accessible.role: Accessible.Button
              Accessible.name: "Close image preview"
              onClicked: root.previewOpen = false
            }
          }
          V3Btn {
            visible: Policy.isOpenableImage(entry.mediaFile)
            label: root.strings ? root.strings.t("action.openImage") : "Open"
            onHit: Quickshell.execDetached(["xdg-open", entry.mediaFile])
          }
        }
      }

      // 2FA verification code quick-copy chip (mono + tabular figures in well)
      Flow {
        width: parent.width
        spacing: Style.space(6)
        visible: root.codes.length > 0

        Repeater {
          model: root.codes
          delegate: Rectangle {
            id: otpChip
            required property string modelData
            activeFocusOnTab: true
            height: Style.space(28)
            width: codeRow.implicitWidth + Style.space(18)
            radius: Style.space(7)
            color: root.copiedCode === modelData ? root.accentSoft : otpHover.hovered ? root.surfaceSelectedBg : root.wellBg
            border.width: otpChip.activeFocus ? 2 : 1
            border.color: otpChip.activeFocus ? Util.alpha(root.themeAccentInk, 0.65) : root.copiedCode === modelData ? root.accentLine : root.borderLine
            Accessible.role: Accessible.Button
            Accessible.name: root.t("action.copyCode", "Copy %1").arg(modelData)
            function copyNow() {
              if (root.service && typeof root.service.copyText === "function") root.service.copyText(modelData)
              root.copiedCode = modelData
              copyFeedbackTimer.restart()
            }
            Keys.onReturnPressed: function(e) { e.accepted = true; copyNow() }
            Keys.onSpacePressed: function(e) { e.accepted = true; copyNow() }
            Row {
              id: codeRow
              anchors.centerIn: parent
              spacing: Style.space(6)
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.copiedCode === modelData ? "\u{f012c}" : "\u{f018f}"
                color: root.themeAccentInk
                font.family: root.iconFont
                font.pixelSize: Style.font.caption
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.copiedCode === modelData
                  ? root.t("action.copied", "Copied")
                  : root.t("action.copyCode", "Copy %1").arg(modelData)
                color: root.textPrimary
                font.family: root.monoFont
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
              }
            }
            HoverHandler { id: otpHover; cursorShape: Qt.PointingHandCursor }
            MouseArea {
              anchors.fill: parent
              onClicked: function(mouse) { mouse.accepted = true; otpChip.copyNow() }
            }
          }
        }
      }

      // Quiet borderless status footnote for the latest rule run (replaces bordered runPill).
      Row {
        id: runFootnote
        readonly property var run: root.latestRun
        readonly property string status: run ? String(run.status) : ""
        readonly property color tone: status === "failed" ? root.themeDangerInk : status === "running" ? root.themeAccentInk : root.textMuted
        visible: !!run || root.actionNotice.length > 0
        width: parent.width
        spacing: Style.space(6)
        Accessible.role: Accessible.StaticText
        Accessible.name: runFootnoteTxt.text
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: !runFootnote.run ? "\u{f140c}"
            : runFootnote.status === "running" ? "\u{f0996}"
            : runFootnote.status === "failed" ? "\u{f05d6}"
            : "\u{f0674}"
          color: runFootnote.tone
          font.family: root.iconFont
          font.pixelSize: Style.font.caption
        }
        Text {
          id: runFootnoteTxt
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - Style.space(20)
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: root.actionNotice.length > 0 ? root.actionNotice
            : !runFootnote.run ? ""
            : String(runFootnote.run.ruleName || "") + " · " + (runFootnote.status === "running" ? root.t("actionRun.running", "Running")
              : String(runFootnote.run.message || "") || (runFootnote.status === "failed" ? root.t("actionRun.failed", "Failed") : root.t("actionRun.completed", "Done")))
          color: runFootnote.status === "failed" && !root.actionNotice ? root.themeDangerInk : root.textMuted
          font.family: root.uiFont
          font.pixelSize: Style.font.caption
        }
      }

      // Pending AI rule approvals for this card
      Repeater {
        model: root.approvals
        delegate: Rectangle {
          id: approvalBox
          required property var modelData
          width: parent.width
          height: approvalCol.implicitHeight + Style.space(16)
          radius: Style.space(8)
          color: root.accentSoft
          border.width: 1
          border.color: root.accentLine
          readonly property string instruction: {
            var lines = String(modelData.prompt || "").split("\n")
            for (var i = 0; i < lines.length; i++) if (lines[i].indexOf("User instruction: ") === 0) return lines[i].slice(18)
            return ""
          }
          Column {
            id: approvalCol
            x: Style.space(10)
            y: Style.space(8)
            width: parent.width - Style.space(20)
            spacing: Style.space(6)
            Text {
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: root.t("approval.title", "Send to AI · %1").arg(String(approvalBox.modelData.rule ? approvalBox.modelData.rule.name : ""))
              color: root.themeAccentInk
              font.family: root.uiFont
              font.pixelSize: Style.font.bodySmall
              font.weight: Font.DemiBold
            }
            Text {
              visible: text.length > 0
              width: parent.width
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              maximumLineCount: 3
              elide: Text.ElideRight
              text: approvalBox.instruction
              color: root.textSecondary
              font.family: root.uiFont
              font.pixelSize: Style.font.caption
            }
            Row {
              spacing: Style.space(6)
              V3Btn {
                variant: "primary"
                label: root.t("approval.approve", "Approve")
                onHit: {
                  var err = root.service ? root.service.approveAction(approvalBox.modelData.approvalId) : ""
                  if (err) { root.actionNotice = err; actionNoticeTimer.restart() }
                }
              }
              V3Btn {
                variant: "neutral"
                label: root.t("approval.deny", "Deny")
                onHit: if (root.service) root.service.denyAction(approvalBox.modelData.approvalId)
              }
            }
          }
        }
      }

      // Send-to-AI inline composer (opened via hover ✦ or ··· menu). Sits flush on the
      // card between quiet hairline rules so fields don't stack inside a dark well.
      // Every color comes from the active card style's palette.
      Rectangle {
        id: composer
        objectName: "sendToAiComposer"
        visible: root.composing
        width: parent.width
        height: composerCol.implicitHeight + Style.space(22)
        radius: 0
        color: "transparent"
        border.width: 0
        readonly property real fieldH: Style.space(34)
        readonly property real pickerH: Style.space(26)
        readonly property real fieldRadius: root.cardRadius > 0 ? Math.min(root.cardRadius - Style.space(4), Style.space(7)) : 0
        readonly property color ruleColor: root.retroStyle
          ? Util.alpha(root.textPrimary, 0.28)
          : Util.alpha(root.textPrimary, 0.09)
        readonly property color fieldFill: Qt.tint(root.surfaceBg, Util.alpha(root.textPrimary, root.lightSurface ? 0.035 : 0.05))
        readonly property color fieldHoverFill: Qt.tint(root.surfaceBg, Util.alpha(root.textPrimary, root.lightSurface ? 0.06 : 0.08))
        readonly property color fieldFocusFill: root.lightSurface ? root.surfaceBg : Qt.tint(fieldFill, Util.alpha(root.themeAccentInk, 0.05))
        readonly property color restBorder: root.retroStyle ? Util.alpha(root.textPrimary, 0.28) : root.borderLine
        readonly property color focusBorder: root.retroStyle
          ? Util.alpha(root.themeAccentInk, 0.72)
          : Util.alpha(root.themeAccentInk, root.lightSurface ? 0.60 : 0.55)

        // Quiet hairlines bracketing the inline compose zone on the card.
        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.topMargin: Style.space(2)
          height: 1
          color: composer.ruleColor
        }
        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(2)
          height: 1
          color: composer.ruleColor
        }

        Column {
          id: composerCol
          x: 0
          y: Style.space(11)
          width: parent.width
          spacing: Style.space(8)

          Item {
            id: composerHeader
            width: parent.width
            height: Math.max(composer.pickerH, composerTitleRow.implicitHeight)

            Row {
              id: composerTitleRow
              anchors.left: parent.left
              anchors.right: picker.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)
              clip: true

              Text {
                id: composerGlyph
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "\u{f0674}"
                color: root.themeAccentInk
                font.family: root.iconFont
                font.pixelSize: Style.font.bodySmall
              }
              Text {
                id: composerTitle
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.t("action.sendToAi", "Send to AI")
                color: root.textPrimary
                font.family: root.uiFont
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.DemiBold
              }
              Text {
                visible: !!entry.sourcePage && entry.sourcePage !== "unknown"
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, composerTitleRow.width - composerGlyph.implicitWidth - composerTitle.implicitWidth - Style.space(12))
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: "· " + (entry.sourcePage || "")
                color: root.textMuted
                font.family: root.uiFont
                font.pixelSize: Style.font.caption
              }
            }

            ComboBox {
              id: picker
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(Math.max(Style.space(76), Math.ceil(pickerMetrics.advanceWidth) + leftPadding + rightPadding + Style.space(4)), Math.round(composerHeader.width * 0.54))
              height: composer.pickerH
              model: root.skills
              font.family: root.uiFont
              font.pixelSize: Style.font.caption
              Accessible.name: "Skill"
              leftPadding: Style.space(9)
              rightPadding: Style.space(24)
              readonly property string displayLabel: picker.displayText === "None" || picker.currentIndex < 0
                ? root.t("composer.noSkill", "No skill") : root.t("composer.skill", "Skill") + ": " + picker.displayText
              TextMetrics {
                id: pickerMetrics
                font: picker.font
                text: picker.displayLabel
              }
              contentItem: Text {
                textFormat: Text.PlainText
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: picker.displayLabel
                color: picker.currentIndex > 0 ? root.themeAccentInk : root.textMuted
                font: picker.font
              }
              indicator: Text {
                x: picker.width - width - Style.space(7)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: picker.popup.visible ? "\u{f0143}" : "\u{f0140}"
                color: picker.currentIndex > 0 ? root.themeAccentInk : root.textMuted
                font.family: root.iconFont
                font.pixelSize: Style.font.bodySmall
              }
              background: Rectangle {
                radius: composer.fieldRadius
                color: picker.currentIndex > 0
                  ? (pickerHover.hovered ? Qt.tint(root.accentSoft, Util.alpha(root.themeAccentInk, 0.08)) : root.accentSoft)
                  : (pickerHover.hovered || picker.popup.visible ? composer.fieldHoverFill : composer.fieldFill)
                border.width: 1
                border.color: (picker.visualFocus || picker.popup.visible)
                  ? composer.focusBorder
                  : (picker.currentIndex > 0 ? root.accentLine : composer.restBorder)
                Behavior on color { ColorAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }
                HoverHandler { id: pickerHover; cursorShape: Qt.PointingHandCursor }
              }
              delegate: ItemDelegate {
                required property var modelData
                required property int index
                width: ListView.view ? ListView.view.width : picker.popup.availableWidth
                height: Style.space(28)
                highlighted: picker.highlightedIndex === index
                contentItem: Text {
                  leftPadding: Style.space(6)
                  textFormat: Text.PlainText
                  verticalAlignment: Text.AlignVCenter
                  elide: Text.ElideRight
                  text: modelData === "None" ? root.t("composer.noSkill", "No skill") : modelData
                  color: picker.currentIndex === index ? root.themeAccentInk : root.textPrimary
                  font.family: root.uiFont
                  font.pixelSize: Style.font.bodySmall
                  font.weight: picker.currentIndex === index ? Font.Medium : Font.Normal
                }
                background: Rectangle {
                  radius: Math.max(0, composer.fieldRadius - Style.space(2))
                  color: parent.highlighted
                    ? Qt.tint(root.surfaceBg, Util.alpha(root.textPrimary, root.lightSurface ? 0.06 : 0.11))
                    : "transparent"
                }
              }
              popup: Popup {
                x: picker.width - width
                y: picker.height + Style.space(4)
                width: Math.max(picker.width, Math.min(composer.width, Style.space(220)))
                height: Math.min(contentItem.implicitHeight + topPadding + bottomPadding, Style.space(176))
                padding: Style.space(4)
                popupType: Popup.Item
                contentItem: ListView {
                  clip: true
                  implicitHeight: contentHeight
                  model: picker.popup.visible ? picker.delegateModel : null
                  currentIndex: picker.highlightedIndex
                  boundsBehavior: Flickable.StopAtBounds
                }
                background: Rectangle {
                  radius: composer.fieldRadius
                  color: root.lightSurface ? root.surfaceBg : Qt.tint(root.surfaceBg, Util.alpha(root.textPrimary, 0.04))
                  border.width: 1
                  border.color: root.retroStyle ? Util.alpha(root.textPrimary, 0.35) : Util.alpha(root.textPrimary, 0.14)
                }
              }
            }
          }

          TextField {
            id: instruction
            width: parent.width
            height: composer.fieldH
            maximumLength: 4000
            leftPadding: Style.space(10)
            rightPadding: Style.space(10)
            verticalAlignment: TextInput.AlignVCenter
            color: root.textPrimary
            placeholderTextColor: root.textMuted
            selectionColor: root.accentSoft
            selectedTextColor: root.textPrimary
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            placeholderText: root.t("composer.placeholder", "What should the AI do?")
            Accessible.name: "Instruction for AI"
            background: Rectangle {
              radius: composer.fieldRadius
              color: instruction.activeFocus ? composer.fieldFocusFill : composer.fieldFill
              border.width: 1
              border.color: instruction.activeFocus ? composer.focusBorder : composer.restBorder
              Behavior on color { ColorAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }
              Behavior on border.color { ColorAnimation { duration: root.motion(110); easing.type: Easing.OutCubic } }
            }
            Keys.onReturnPressed: function(event) { event.accepted = true; root.sendToAgent() }
            Keys.onEnterPressed: function(event) { event.accepted = true; root.sendToAgent() }
            Keys.onEscapePressed: root.composing = false
          }

          Item {
            width: parent.width
            height: composerSend.height
            Text {
              anchors.left: parent.left
              anchors.right: composerSend.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.t("composer.hint", "Enter to send · Esc to cancel")
              color: Util.alpha(root.textMuted, 0.85)
              font.family: root.uiFont
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
            V3Btn {
              id: composerSend
              anchors.right: parent.right
              variant: "accentSoft"
              radius: composer.fieldRadius
              glyph: "\u{f0674}"
              label: root.t("composer.send", "Send")
              opacity: !discover.running && picker.currentIndex >= 0 ? 1 : 0.5
              onHit: root.sendToAgent()
            }
          }
        }
      }

      // Action row: ONLY rendered when this card genuinely has actions (live actions,
      // Cursor Open fallback, or critical Diagnose). Passive cards have zero buttons at rest!
      Flow {
        id: actionsFlow
        readonly property bool hasLiveActions: root.isLive && (root.hasActions || (root.hasInlineReply && !root.replyOnly && !root.replyOpen))
        readonly property bool showOpenCursor: root.isCursorApproval && !root.isLive && !!root.service
        readonly property bool showDiagnose: root.isCritical && !entry.isMedia && !root.awaitingDecision
        visible: hasLiveActions || showOpenCursor || showDiagnose
        width: parent.width
        spacing: Style.space(8)
        topPadding: Style.space(2)

        Repeater {
          model: (root.isLive && entry && entry.actions && entry.actions.length > 0) ? entry.actions : []
          delegate: V3Btn {
            id: actBtn
            required property var modelData
            required property int index
            readonly property string actId: String(modelData.id || "")
            readonly property string actLabel: {
              if (root.isCursorApproval && actId === "approve") return root.t("action.allow", "Allow")
              if (root.isCursorApproval && actId === "decline") return root.t("action.reject", "Reject")
              return String(modelData.label || actId)
            }
            readonly property bool isDecline: /^(decline|deny|reject|cancel|no)$/i.test(actId) || /^(decline|deny|reject)$/i.test(actLabel)
            readonly property bool isPrimary: !isDecline && (index === 0 || /^(approve|accept|allow|yes|ok|confirm)$/i.test(actId))
            label: actLabel
            // V3 rule: Reject/Decline is ALWAYS neutral, NEVER error red!
            variant: isPrimary ? "primary" : "neutral"
            onHit: root.actionTriggered(actId)
          }
        }

        V3Btn {
          visible: root.isLive && root.hasInlineReply && !root.replyOnly && !root.replyOpen
          variant: "text"
          label: root.isCursorApproval ? root.t("action.rejectWithFeedback", "Feedback…")
            : root.t("action.reply", "Reply")
          onHit: {
            root.replyOpen = true
            Qt.callLater(function() { replyInput.forceActiveFocus() })
          }
        }

        V3Btn {
          visible: actionsFlow.showOpenCursor
          variant: "neutral"
          label: root.t("action.openCursor", "Open Cursor")
          onHit: root.service.focusEntryApp(root.entry)
        }

        // Single neutral Diagnose action on critical alerts (no loud red/blue fill).
        V3Btn {
          visible: actionsFlow.showDiagnose
          variant: "neutral"
          glyph: root.composing ? "\u{f0156}" : "\u{f0674}"
          label: root.composing ? root.t("action.cancel", "Cancel") : root.t("action.diagnose", "Diagnose")
          onHit: root.composing = !root.composing
        }
      }

      // Inline Reply / Reject-with-feedback input using wellSurface (fixes white-on-white bug!)
      Row {
        id: replyRow
        width: parent.width
        spacing: Style.space(6)
        visible: root.isLive && root.hasInlineReply && (root.replyOnly || root.replyOpen)

        Rectangle {
          width: parent.width - sendBtn.width - Style.space(6)
          height: Style.space(30)
          radius: Style.space(7)
          color: root.wellBg
          border.width: replyInput.activeFocus ? 2 : 1
          border.color: replyInput.activeFocus ? root.themeAccentInk : root.borderLine

          TextInput {
            id: replyInput
            anchors.fill: parent
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            verticalAlignment: TextInput.AlignVCenter
            color: root.textPrimary
            selectionColor: Util.alpha(root.themeAccentInk, 0.35)
            selectedTextColor: root.textPrimary
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            clip: true
            maximumLength: 500
            Accessible.role: Accessible.EditableText
            Accessible.name: root.isCursorApproval ? "Feedback for rejection" : "Reply"
            onActiveFocusChanged: root.replyFocusChanged(activeFocus)

            Keys.onReturnPressed: {
              var payload = text.trim()
              if (payload.length > 0) {
                root.replySubmitted(payload)
                text = ""
                root.replyOpen = false
              }
            }
            Keys.onEnterPressed: {
              var payload = text.trim()
              if (payload.length > 0) {
                root.replySubmitted(payload)
                text = ""
                root.replyOpen = false
              }
            }
            Keys.onEscapePressed: {
              focus = false
              if (!root.replyOnly) root.replyOpen = false
            }

            Text {
              anchors.fill: parent
              verticalAlignment: Text.AlignVCenter
              visible: replyInput.text.length === 0
              textFormat: Text.PlainText
              text: String(entry.inlineReplyPlaceholder || root.t("reply.placeholder", "Write a reply…"))
              color: root.textMuted
              font.family: root.uiFont
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
          }
        }

        V3Btn {
          id: sendBtn
          readonly property bool canSend: replyInput.text.trim().length > 0
          height: Style.space(30)
          variant: canSend ? "primary" : "neutral"
          opacity: canSend ? 1 : 0.55
          label: root.isCursorApproval ? root.t("action.rejectAndSend", "Reject and send") : root.t("action.send", "Send")
          onHit: {
            var payload = replyInput.text.trim()
            if (payload.length > 0) {
              root.replySubmitted(payload)
              replyInput.text = ""
              root.replyOpen = false
            }
          }
        }
      }

      // Inline snooze row (opened from ··· overflow)
      Row {
        id: snoozeRow
        visible: root.snoozing
        width: parent.width
        spacing: Style.space(6)
        readonly property var presets: {
          var out = [root.defaultSnoozeMin]
          if (out.indexOf(30) < 0) out.push(30)
          if (out.indexOf(60) < 0) out.push(60)
          return out
        }
        Repeater {
          model: snoozeRow.presets
          delegate: V3Btn {
            required property int modelData
            required property int index
            height: Style.space(26)
            variant: "neutral"
            label: Policy.formatSnoozeLabel(modelData, true)
            onHit: root.requestSnooze(modelData)
          }
        }
        TextField {
          id: snoozeMinutes
          width: Style.space(52)
          height: Style.space(26)
          padding: 0
          leftPadding: Style.space(7)
          rightPadding: Style.space(7)
          placeholderText: "min"
          placeholderTextColor: root.textMuted
          color: root.textPrimary
          font.family: root.monoFont
          font.pixelSize: Style.font.bodySmall
          verticalAlignment: TextInput.AlignVCenter
          inputMethodHints: Qt.ImhDigitsOnly
          validator: IntValidator { bottom: 1; top: 1440 }
          Accessible.name: "Custom snooze minutes"
          background: Rectangle {
            radius: Style.space(6)
            color: root.wellBg
            border.width: snoozeMinutes.activeFocus ? 2 : 1
            border.color: snoozeMinutes.activeFocus ? root.themeAccentInk : root.borderLine
          }
          onActiveFocusChanged: if (root.isBanner) root.replyFocusChanged(activeFocus)
          Keys.onReturnPressed: function(event) { event.accepted = true; if (acceptableInput) root.requestSnooze(Number(text)) }
          Keys.onEnterPressed: function(event) { event.accepted = true; if (acceptableInput) root.requestSnooze(Number(text)) }
        }
        V3Btn {
          height: Style.space(26)
          readonly property bool ready: snoozeMinutes.acceptableInput && snoozeMinutes.text.length > 0
          variant: ready ? "primary" : "neutral"
          opacity: ready ? 1 : 0.45
          label: "Snooze"
          onHit: if (ready) root.requestSnooze(Number(snoozeMinutes.text))
        }
      }

      // Quick actions: on hover or keyboard focus, on one row. When labels would
      // not fit, buttons drop to their glyph one at a time: Close first, Send to
      // AI last. The row folds away at rest.
      Item {
        id: quickRow
        width: parent.width
        height: root.hot ? Style.space(28) : 0
        opacity: root.hot ? 1 : 0
        visible: height > 0
        clip: true
        Behavior on height { NumberAnimation { duration: root.motion(150); easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: root.motion(150); easing.type: Easing.OutCubic } }
        readonly property real gap: Style.space(4)
        readonly property real pad: Style.space(14)
        readonly property var collapseOrder: [qClose, qHide, qMute, qSnooze, qCopy, qAi].filter(function(b) { return b.wanted })
        // Width of the row with the first `n` buttons of collapseOrder as glyphs.
        function rowWidth(n) {
          var w = 0
          for (var i = 0; i < collapseOrder.length; i++)
            w += (i < n ? collapseOrder[i].height : collapseOrder[i].labeledWidth) + gap
          return w - gap
        }
        readonly property int level: {
          for (var n = 0; n < collapseOrder.length; n++) if (rowWidth(n) <= width) return n
          return collapseOrder.length
        }
        function glyphOnly(b) { return collapseOrder.indexOf(b) < level }

        Row {
          anchors.left: parent.left
          anchors.top: parent.top
          spacing: quickRow.gap
          V3Btn {
            id: qAi
            readonly property bool wanted: true
            hpad: quickRow.pad
            iconOnly: quickRow.glyphOnly(qAi)
            glyph: root.composing ? "\u{f0156}" : "\u{f0674}"
            label: root.composing ? root.t("action.cancel", "Cancel") : root.t("action.sendToAi", "Send to AI")
            active: root.composing
            onHit: root.composing = !root.composing
          }
          V3Btn {
            id: qCopy
            readonly property bool wanted: true
            hpad: quickRow.pad
            iconOnly: quickRow.glyphOnly(qCopy)
            glyph: root.copiedAll ? "\u{f012c}" : "\u{f018f}"
            label: root.copiedAll ? root.t("action.copied", "Copied") : root.t("action.copy", "Copy")
            active: root.copiedAll
            onHit: root.copyNotificationText()
          }
          V3Btn {
            id: qSnooze
            readonly property bool wanted: root.allowSnooze
            visible: wanted
            hpad: quickRow.pad
            iconOnly: quickRow.glyphOnly(qSnooze)
            glyph: "\u{f068e}"
            label: root.t("action.snooze", "Snooze")
            active: root.snoozing
            onHit: root.snoozing = !root.snoozing
          }
          V3Btn {
            id: qMute
            readonly property bool wanted: true
            hpad: quickRow.pad
            iconOnly: quickRow.glyphOnly(qMute)
            glyph: "\u{f009b}"
            label: root.t("action.mute", "Mute")
            onHit: root.muteAppRequested()
          }
          V3Btn {
            id: qHide
            readonly property bool wanted: root.isBanner
            visible: wanted
            hpad: quickRow.pad
            iconOnly: quickRow.glyphOnly(qHide)
            glyph: "\u{f06d1}"
            label: root.t("action.hide", "Hide")
            onHit: root.hidePopupRequested()
          }
        }
        V3Btn {
          id: qClose
          readonly property bool wanted: true
          anchors.right: parent.right
          anchors.top: parent.top
          hpad: quickRow.pad
          iconOnly: quickRow.glyphOnly(qClose)
          glyph: "\u{f0156}"
          label: root.t("action.close", "Close")
          variant: "dangerSoft"
          onHit: root.clearRequested()
        }
      }

      // Actions rules that match this card (opened from ···).
      Flow {
        id: overflowRow
        visible: root.overflowOpen
        width: parent.width
        spacing: Style.space(6)
        Text {
          visible: root.matchingRules.length === 0
          textFormat: Text.PlainText
          text: root.t("action.noRules", "No Actions rules match this notification")
          color: root.textMuted
          font.family: root.uiFont
          font.pixelSize: Style.font.caption
        }
        Repeater {
          model: root.matchingRules
          delegate: V3Btn {
            required property var modelData
            height: Style.space(26)
            glyph: "\u{f140c}"
            label: String(modelData.name || "")
            variant: "neutral"
            onHit: root.runRule(modelData)
          }
        }
      }
    }

    // Retro: CRT scanlines over the whole card.
    Canvas {
      visible: root.retroStyle
      anchors.fill: parent
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onVisibleChanged: if (visible) requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        if (!visible) return
        ctx.fillStyle = "rgba(0, 0, 0, 0.32)"
        for (var y = 1; y < height; y += 3) ctx.fillRect(0, y, width, 1)
      }
    }

    // Synthwave: a sunset line along the bottom edge.
    Rectangle {
      visible: root.synthwaveStyle && !toastProgressBar.visible
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: root.cardRadius
      anchors.rightMargin: root.cardRadius
      anchors.bottom: parent.bottom
      height: Style.space(2)
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "#36f9f6" }
        GradientStop { position: 0.45; color: "#ff7edb" }
        GradientStop { position: 0.8; color: "#f97e72" }
        GradientStop { position: 1.0; color: "#fede5d" }
      }
    }

    // Subtle 2px bottom progress hairline for auto-dismissing live toast banners.
    Rectangle {
      id: toastProgressBar
      visible: root.isBanner && !root.isInteractive && !(root.service && root.service.keepBannersUntilActed)
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 2
      color: root.hairline
      Rectangle {
        id: toastFill
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width
        color: root.themeAccentInk
        NumberAnimation on width {
          running: toastProgressBar.visible && !root.hot
          from: toastProgressBar.width
          to: 0
          duration: root.service ? Math.max(2000, root.service.bannerDurationMs) : 7000
        }
      }
    }
  }
}
