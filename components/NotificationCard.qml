import QtQuick 6.11
import "../lib/Policy.js" as Policy
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root
  readonly property color themeSurface: service ? service.surface : Commons.Color.popups.background
  readonly property color themeInk: service ? service.ink : Commons.Color.popups.text
  readonly property color themeOnAccent: service ? service.onAccent : Commons.Color.background
  readonly property color themeDangerInk: service ? service.dangerInk : Commons.Color.urgent
  readonly property color themeAccentInk: service ? service.accentInk : Commons.Color.accent

  property var entry: ({})
  property var service: null
  property var strings: null
  property double now: Date.now()
  property bool compact: false         // true in collapsed stack front or live toast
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
  signal clearRequested()          // remove completely (banner and center)
  signal hidePopupRequested()       // banner only: hide from screen, keep in center
  signal snoozeRequested(int minutes)
  signal muteAppRequested()
  signal actionTriggered(string actionId)
  signal replySubmitted(string text)
  signal replyFocusChanged(bool focused)

  readonly property bool isLive: !!entry.live
  readonly property bool isCursorApproval: Policy.isCursorApproval(entry)
  readonly property bool isCritical: !isCursorApproval && Number(entry.urgency || 1) === 2
  readonly property bool hasActions: !!(entry && entry.actions && entry.actions.length > 0)
  readonly property bool hasInlineReply: !!entry.hasInlineReply
  readonly property var codes: (entry && entry.codes && entry.codes.length !== undefined) ? entry.codes : []
  readonly property bool isInteractive: !entry.isMedia && isLive && (hasActions || hasInlineReply)
  readonly property bool replyOnly: hasInlineReply && !hasActions
  property bool replyOpen: false
  property string copiedCode: ""
  property bool copiedAll: false
  property string pressedEntryIdentity: ""

  readonly property color surfaceBg: service ? service.cardSurface : root.themeSurface
  readonly property color textPrimary: service ? service.ink : root.themeInk
  readonly property color surfaceHoverBg: Qt.tint(surfaceBg, Util.alpha(textPrimary, 0.06))
  readonly property color textSecondary: textMuted
  readonly property color textMuted: service ? service.mutedInk : textPrimary
  readonly property color borderNormal: isCritical && service ? service.dangerInk : service ? service.outline : textMuted
  readonly property real cardRadius: Style.space(service ? service.design.radius : 10)
  readonly property real inset: Style.space(service ? service.design.cardPadding : 11)
  // Floating mode: no drawer box behind the card, so it carries its own elevation.
  readonly property bool floating: !isBanner && !!service && service.showDrawerBackground === false
  readonly property color tileInk: isCritical ? themeDangerInk : themeAccentInk
  readonly property bool hot: cardHover.hovered || snoozing || overflowOpen
  // An approval or reply is waiting: keep those buttons alone on the row.
  readonly property bool awaitingDecision: isLive && (hasInlineReply || (entry.actions && entry.actions.length > 1))
  readonly property string sourceKind: Policy.entrySource(entry)
  // Copy, Snooze, Mute, Hide and Close live behind "…".
  property bool overflowOpen: false

  // Actions: the latest run of a rule on this card (running first), pending
  // AI approvals for it, and the rules that match it, which the "…" menu offers.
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
  // Evaluated only while the menu is open, so closed cards never start regex checks.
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

  // Card motion (hover fades) follows the drawer's Open animation setting.
  function motion(ms) { return service && typeof service.motion === "function" ? service.motion(ms) : Style.duration(ms) }

  function sendToAgent() {
    if (discover.running || picker.currentIndex < 0) return
    Quickshell.execDetached([root.agentHelper, "--send", Policy.agentPrompt(entry,
      picker.currentIndex > 0 ? picker.currentText : "", instruction.text)])
    root.composing = false
  }

  // Rounded pill used for every card action: ghost by default, tinted or filled accent.
  component Pill: Rectangle {
    id: pill
    property string glyph: ""
    property string label: ""
    property bool filled: false
    property bool tinted: false
    property bool danger: false
    property bool active: false
    property bool iconOnly: false
    signal hit()
    readonly property color tone: danger ? root.themeDangerInk : root.themeAccentInk
    height: Style.space(24)
    width: iconOnly ? height : pillRow.implicitWidth + Style.space(18)
    radius: height / 2
    color: filled ? (pillHover.hovered ? Qt.lighter(tone, 1.08) : tone)
      : (tinted || active) ? Util.alpha(tone, pillHover.hovered ? 0.24 : 0.14)
      : pillHover.hovered ? (danger ? Util.alpha(tone, 0.18) : Util.alpha(root.textPrimary, 0.12))
      : Util.alpha(root.textPrimary, 0.05)
    border.width: filled ? 0 : 1
    border.color: (tinted || active) ? Util.alpha(tone, 0.45) : Util.alpha(root.textPrimary, pillHover.hovered ? 0.22 : 0.13)
    Accessible.role: Accessible.Button
    Accessible.name: label
    Behavior on color { ColorAnimation { duration: root.motion(120); easing.type: Easing.OutCubic } }
    Row {
      id: pillRow
      anchors.centerIn: parent
      spacing: Style.space(5)
      Text {
        visible: pill.glyph.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: pill.glyph
        color: pill.filled ? root.themeOnAccent : (pill.tinted || pill.active || (pill.danger && pillHover.hovered)) ? pill.tone : root.textPrimary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        visible: !pill.iconOnly && pill.label.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: pill.label
        color: pill.filled ? root.themeOnAccent : (pill.tinted || pill.active || (pill.danger && pillHover.hovered)) ? pill.tone : root.textPrimary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.weight: pill.filled || pill.tinted ? Font.DemiBold : Font.Medium
      }
    }
    HoverHandler { id: pillHover; cursorShape: Qt.PointingHandCursor }
    MouseArea {
      anchors.fill: parent
      onClicked: function(mouse) { mouse.accepted = true; pill.hit() }
    }
  }

  implicitHeight: cardRect.implicitHeight
  height: implicitHeight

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

  // Elevation for floating mode: two soft offset layers under the card.
  Rectangle {
    visible: root.floating
    anchors.fill: cardRect
    anchors.topMargin: Style.space(2)
    anchors.bottomMargin: -Style.space(6)
    anchors.leftMargin: Style.space(2)
    anchors.rightMargin: Style.space(2)
    radius: root.cardRadius + Style.space(2)
    color: Qt.rgba(0, 0, 0, 0.14)
  }
  Rectangle {
    visible: root.floating
    anchors.fill: cardRect
    anchors.topMargin: Style.space(1)
    anchors.bottomMargin: -Style.space(2)
    radius: root.cardRadius
    color: Qt.rgba(0, 0, 0, 0.22)
  }

  Rectangle {
    id: cardRect
    anchors.left: parent.left
    anchors.right: parent.right
    implicitHeight: bodyRow.implicitHeight + 2 * root.inset
    radius: root.cardRadius
    color: root.isCritical
      ? Qt.tint(root.surfaceBg, Util.alpha(root.themeDangerInk, cardHover.hovered ? 0.15 : 0.10))
      : cardHover.hovered ? root.surfaceHoverBg : root.surfaceBg
    border.width: root.service ? root.service.design.thickness : 1
    border.color: root.isCritical
      ? Util.alpha(root.themeDangerInk, cardHover.hovered ? 0.55 : 0.38)
      : cardHover.hovered ? Qt.tint(root.borderNormal, Util.alpha(root.textPrimary, 0.22)) : root.borderNormal

    Behavior on color {
      ColorAnimation { duration: root.motion(120); easing.type: Easing.OutCubic }
    }
    Behavior on border.color {
      ColorAnimation { duration: root.motion(120); easing.type: Easing.OutCubic }
    }

    HoverHandler {
      id: cardHover
    }

    // Urgent rail
    Rectangle {
      visible: root.isCritical
      x: Math.max(1, cardRect.border.width)
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.topMargin: Math.round(root.cardRadius * 0.7)
      anchors.bottomMargin: Math.round(root.cardRadius * 0.7)
      width: Style.space(3)
      radius: width / 2
      color: root.themeDangerInk
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onPressed: function(mouse) {
        root.pressedEntryIdentity = root.entryIdentity
        if (mouse.button === Qt.RightButton) {
          if (root.isBanner) root.hidePopupRequested()
          else root.clearRequested()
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

    Row {
      id: bodyRow
      x: root.inset
      y: root.inset
      width: parent.width - 2 * root.inset
      spacing: Style.space(10)

    // App icon tile
    Rectangle {
      id: iconBox
      width: Style.space(32)
      height: width
      radius: Style.space(9)
      // Neutral tile; only critical notifications tint it.
      color: root.isCritical ? Util.alpha(root.themeDangerInk, 0.15) : Util.alpha(root.textPrimary, 0.06)
      border.width: 1
      border.color: root.isCritical ? Util.alpha(root.themeDangerInk, 0.3) : Util.alpha(root.textPrimary, 0.10)
      clip: true

      Image {
        id: appImg
        anchors.fill: parent
        anchors.margins: Style.space(5)
        source: root.iconSource()
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        cache: false
        sourceSize.width: Style.space(44)
        sourceSize.height: Style.space(44)
        visible: status === Image.Ready
      }

      Text {
        anchors.centerIn: parent
        visible: appImg.status !== Image.Ready
        textFormat: Text.PlainText
        text: root.isCritical ? "!" : root.appInitial()
        color: root.isCritical ? root.themeDangerInk : root.textMuted
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }
    }

    Column {
      id: contentCol
      width: bodyRow.width - iconBox.width - bodyRow.spacing
      spacing: Style.space(4)

      // Meta row: unread dot + APP NAME + stack count, trailing time / close
      Item {
        id: headerRow
        width: parent.width
        height: Style.space(18)

        Row {
          anchors.left: parent.left
          anchors.right: trailingMeta.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          // App name, then its source when useful ("GitHub · Webhook").
          Text {
            id: appLabel
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - (sourceLabel.visible ? sourceLabel.implicitWidth + parent.spacing : 0)
              - (stackChip.visible ? stackChip.width + parent.spacing : 0))
            textFormat: Text.PlainText
            text: String(entry.app || "System")
            color: root.textMuted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.weight: Font.DemiBold
            elide: Text.ElideRight
          }
          Text {
            id: sourceLabel
            visible: root.sourceKind === "webhook"
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u00b7 " + root.t("source.webhook", "Webhook")
            color: root.textMuted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          // Stack indicator: layers glyph + total count + chevron (click card to drill in)
          Rectangle {
            id: stackChip
            visible: root.showStackHint && root.stackExtraCount > 0
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(18)
            width: stackChipRow.implicitWidth + Style.space(12)
            radius: height / 2
            color: root.stackHasPendingAsk ? root.themeAccentInk : Util.alpha(root.themeAccentInk, 0.14)
            border.width: root.stackHasPendingAsk ? 0 : 1
            border.color: Util.alpha(root.themeAccentInk, 0.40)
            Accessible.role: Accessible.StaticText
            Accessible.name: (root.stackExtraCount + 1) + " notifications in this stack"
            Row {
              id: stackChipRow
              anchors.centerIn: parent
              spacing: Style.space(3)
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "\u{f09fe}" // md-layers-outline
                color: root.stackHasPendingAsk ? root.themeOnAccent : root.themeAccentInk
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(root.stackExtraCount + 1)
                color: root.stackHasPendingAsk ? root.themeOnAccent : root.themeAccentInk
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.weight: Font.Bold
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "\u{f0142}" // md-chevron-right
                color: root.stackHasPendingAsk ? root.themeOnAccent : root.themeAccentInk
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }
        }

        Item {
          id: trailingMeta
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(timeLabel.implicitWidth, closeDot.width)
          height: parent.height

          Text {
            id: timeLabel
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            opacity: cardHover.hovered ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: root.motion(120); easing.type: Easing.OutCubic } }
            textFormat: Text.PlainText
            text: root.formatAgo()
            color: root.textMuted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          // Round close, fades in over the timestamp on hover
          Rectangle {
            id: closeDot
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(20)
            height: width
            radius: width / 2
            opacity: cardHover.hovered ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: root.motion(120); easing.type: Easing.OutCubic } }
            color: closeDotHover.hovered ? Util.alpha(root.themeDangerInk, 0.22) : Util.alpha(root.textPrimary, 0.10)
            border.width: 1
            border.color: Util.alpha(root.textPrimary, 0.14)
            Accessible.role: Accessible.Button
            Accessible.name: "Close notification"
            HoverHandler { id: closeDotHover; cursorShape: Qt.PointingHandCursor }
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{f0156}" // md-close
              color: closeDotHover.hovered ? root.themeDangerInk : root.textPrimary
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            MouseArea {
              anchors.fill: parent
              onClicked: function(mouse) {
                mouse.accepted = true
                root.clearRequested()
              }
            }
          }
        }
      }
      Row {
        width: parent.width
        layoutDirection: entry.isMedia ? Qt.LeftToRight : Qt.RightToLeft
        spacing: thumb.visible ? Style.space(8) : 0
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
        spacing: Style.space(3)

        // Small unread dot beside the title; the card itself stays neutral.
        Item {
          width: parent.width
          height: titleText.implicitHeight
          visible: titleText.text.length > 0
          Rectangle {
            id: unreadDot
            visible: root.unread || root.isInteractive
            y: Math.max(0, (titleMetrics.height - height) / 2)
            width: Style.space(7)
            height: width
            radius: width / 2
            color: root.tileInk
            Accessible.role: Accessible.StaticText
            Accessible.name: root.isInteractive ? "Needs a response" : "Unread"
          }
          FontMetrics { id: titleMetrics; font: titleText.font }
          Text {
            id: titleText
            x: unreadDot.visible ? unreadDot.width + Style.space(7) : 0
            width: parent.width - x
            textFormat: Text.PlainText
            text: String(entry.summary || "")
            color: root.textPrimary
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          wrapMode: Text.Wrap
          maximumLineCount: entry.isMedia ? 1 : 2
          elide: Text.ElideRight
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: String(entry.body || "")
          visible: root.showBody && text.length > 0
          color: root.textSecondary
          opacity: 0.92
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
          maximumLineCount: entry.isMedia ? 1 : root.compact ? 2 : 5
          elide: Text.ElideRight
        }

        // Coalesced counter pill (e.g. "Updated 8 times"). A single update is
        // just the latest version of the card, so the pill starts at two.
        Text {
          visible: !entry.isMedia && Number(entry.updateCount || 0) > 1
          textFormat: Text.PlainText
          text: root.strings
            ? root.strings.tn("updatedCount", Number(entry.updateCount)).arg(Commons.I18n.formatNumber(Number(entry.updateCount)))
            : ("Updated " + Number(entry.updateCount) + " times")
          color: root.themeAccentInk
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }

      }
      Loader {
        width: parent.width
        active: root.previewOpen && thumb.visible
        visible: active
        sourceComponent: Column {
          SizedImage {
            width: parent.width
            height: Math.min(width * 0.62, Style.space(240))
            url: thumb.item.sources[thumb.item.failed] || ""
            crop: false
            MouseArea { anchors.fill: parent; onClicked: root.previewOpen = false }
          }
          Button {
            visible: Policy.isOpenableImage(entry.mediaFile)
            text: root.strings ? root.strings.t("action.openImage") : "Open"
            onClicked: Quickshell.execDetached(["xdg-open", entry.mediaFile])
          }
        }
      }
      // 2FA verification code quick-copy chip
      Flow {
        width: parent.width
        spacing: Style.space(6)
        visible: root.codes.length > 0

        Repeater {
          model: root.codes
          delegate: Rectangle {
            required property string modelData
            height: Style.space(24)
            width: codeRow.implicitWidth + Style.space(14)
            radius: Style.space(6)
            color: root.copiedCode === modelData
              ? Util.alpha(root.themeAccentInk, 0.28)
              : Util.alpha(root.textPrimary, 0.09)
            border.width: 1
            border.color: Util.alpha(root.themeAccentInk, 0.4)

            Row {
              id: codeRow
              anchors.centerIn: parent
              spacing: Style.space(4)
              Text {
                textFormat: Text.PlainText
                text: root.copiedCode === modelData
                  ? root.t("action.copied", "Copied")
                  : root.t("action.copyCode", "Copy %1").arg(modelData)
                color: root.textPrimary
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.Medium
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: function(mouse) {
                mouse.accepted = true
                if (root.service && typeof root.service.copyText === "function") {
                  root.service.copyText(modelData)
                }
                root.copiedCode = modelData
                copyFeedbackTimer.restart()
              }
            }
          }
        }
      }

      // One quiet status line for this card's latest action run.
      Rectangle {
        id: runPill
        readonly property var run: root.latestRun
        readonly property string status: run ? String(run.status) : ""
        readonly property color tone: status === "failed" ? root.themeDangerInk : status === "completed" ? root.textMuted : root.themeAccentInk
        visible: !!run || root.actionNotice.length > 0
        width: Math.min(parent.width, runPillRow.implicitWidth + Style.space(16))
        height: Style.space(22)
        radius: height / 2
        color: Util.alpha(runPill.tone, status === "completed" || !run ? 0.06 : 0.10)
        border.width: 1
        border.color: Util.alpha(runPill.tone, status === "completed" || !run ? 0.16 : 0.32)
        Accessible.role: Accessible.StaticText
        Accessible.name: runPillText.text
        Row {
          id: runPillRow
          x: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(5)
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: !runPill.run ? "\u{f140c}"
              : runPill.status === "running" ? "\u{f0996}" // md-progress-clock
              : runPill.status === "failed" ? "\u{f05d6}" // md-alert-circle-outline
              : "\u{f012c}" // md-check
            color: runPill.tone
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
          Text {
            id: runPillText
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, runPill.parent.width - Style.space(40))
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.actionNotice.length > 0 ? root.actionNotice
              : !runPill.run ? ""
              : String(runPill.run.ruleName || "") + " · " + (runPill.status === "running" ? root.t("actionRun.running", "Running")
                : String(runPill.run.message || "") || (runPill.status === "failed" ? root.t("actionRun.failed", "Failed") : root.t("actionRun.completed", "Done")))
            color: runPill.status === "failed" && !root.actionNotice ? root.themeDangerInk : root.textMuted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
          }
        }
      }

      // Pending AI approvals for this card: what will be sent, then Approve / Deny.
      Repeater {
        model: root.approvals
        delegate: Rectangle {
          id: approvalBox
          required property var modelData
          width: parent.width
          height: approvalCol.implicitHeight + Style.space(16)
          radius: Style.space(10)
          color: Util.alpha(root.themeAccentInk, 0.08)
          border.width: 1
          border.color: Util.alpha(root.themeAccentInk, 0.45)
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
              text: "\u{f0674}  " + root.t("approval.title", "Send to AI · %1").arg(String(approvalBox.modelData.rule ? approvalBox.modelData.rule.name : ""))
              color: root.themeAccentInk
              font.family: Style.font.family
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
              color: root.textMuted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Row {
              spacing: Style.space(6)
              Pill {
                filled: true
                glyph: "\u{f012c}"
                label: root.t("approval.approve", "Approve")
                onHit: {
                  var err = root.service ? root.service.approveAction(approvalBox.modelData.approvalId) : ""
                  if (err) { root.actionNotice = err; actionNoticeTimer.restart() }
                }
              }
              Pill {
                label: root.t("approval.deny", "Deny")
                onHit: if (root.service) root.service.denyAction(approvalBox.modelData.approvalId)
              }
            }
          }
        }
      }

      // Send-to-agent composer
      Rectangle {
        visible: root.composing
        width: parent.width
        height: composerCol.implicitHeight + Style.space(16)
        radius: Style.space(10)
        color: Util.alpha(root.textPrimary, 0.05)
        border.width: 1
        border.color: Util.alpha(root.themeAccentInk, 0.35)
        Column {
          id: composerCol
          x: Style.space(8)
          y: Style.space(8)
          width: parent.width - Style.space(16)
          spacing: Style.space(6)
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "\u{f0674}  Send to Agent \u00b7 Page " + (entry.sourcePage || "unknown")
            color: root.themeAccentInk
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.DemiBold
            elide: Text.ElideRight
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 4
            elide: Text.ElideRight
            color: root.textMuted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            text: (entry.app || "") + " \u00b7 " + (entry.summary || "") + "\n" + (entry.body || "")
          }
          ComboBox { id: picker; width: parent.width; model: root.skills; popup.height: Style.space(168); popup.popupType: Popup.Item; Accessible.name: "Skill" }
          TextField {
            id: instruction
            width: parent.width
            maximumLength: 4000
            placeholderText: "What should the agent do? (Enter to send)"
            // Enter / Return sends straight away and closes the composer.
            Keys.onReturnPressed: function(event) { event.accepted = true; root.sendToAgent() }
            Keys.onEnterPressed: function(event) { event.accepted = true; root.sendToAgent() }
            Keys.onEscapePressed: root.composing = false
          }
          Row {
            spacing: Style.space(6)
            Pill {
              filled: true
              glyph: "\u{f0674}"
              label: "Send to default agent"
              opacity: !discover.running && picker.currentIndex >= 0 ? 1 : 0.5
              onHit: root.sendToAgent()
            }
            Pill {
              label: "Cancel"
              onHit: root.composing = false
            }
          }
        }
      }

      // Action row: live actions (Approve / Decline / Open / custom), the Reply
      // toggle, and Send to AI, with "…" on the right for everything else.
      Item {
        id: actionRow
        visible: !entry.isMedia || actionsFlow.hasLiveActions
        width: parent.width
        height: Math.max(actionsFlow.implicitHeight, moreBtn.height) + Style.space(4)

      Flow {
        id: actionsFlow
        readonly property bool hasLiveActions: root.isLive && (root.hasActions || (root.hasInlineReply && !root.replyOnly && !root.replyOpen))
        y: Style.space(4)
        width: parent.width - moreBtn.width - Style.space(8)
        spacing: Style.space(6)

        Repeater {
          model: (root.isLive && entry && entry.actions && entry.actions.length > 0) ? entry.actions : []
          delegate: Rectangle {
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

            height: Style.space(26)
            width: actText.implicitWidth + Style.space(20)
            radius: height / 2
            color: {
              if (isPrimary) return actHover.hovered ? Qt.lighter(root.themeAccentInk, 1.08) : root.themeAccentInk
              if (isDecline) return actHover.hovered ? Util.alpha(root.themeDangerInk, 0.22) : Util.alpha(root.themeDangerInk, 0.10)
              return actHover.hovered ? Util.alpha(root.textPrimary, 0.14) : Util.alpha(root.textPrimary, 0.08)
            }
            border.width: isPrimary ? 0 : 1
            border.color: isDecline ? Util.alpha(root.themeDangerInk, 0.4) : Util.alpha(root.textPrimary, 0.18)

            HoverHandler { id: actHover }

            Text {
              id: actText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: actBtn.actLabel
              color: actBtn.isPrimary
                ? root.themeOnAccent
                : (actBtn.isDecline ? root.themeDangerInk : root.textPrimary)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.weight: Font.DemiBold
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onPressed: { root.pressedEntryIdentity = root.entryIdentity }
              onClicked: function(mouse) {
                mouse.accepted = true
                if (root.pressedEntryIdentity !== root.entryIdentity) return
                root.actionTriggered(actBtn.actId)
              }
            }
          }
        }

        // Toggle inline reply box when paired with Approve/Decline buttons
        Rectangle {
          visible: root.isLive && root.hasInlineReply && !root.replyOnly && !root.replyOpen
          height: Style.space(26)
          width: replyToggleTxt.implicitWidth + Style.space(20)
          radius: height / 2
          color: replyToggleHover.hovered ? Util.alpha(root.textPrimary, 0.14) : Util.alpha(root.textPrimary, 0.07)
          border.width: 1
          border.color: Util.alpha(root.textPrimary, 0.18)

          HoverHandler { id: replyToggleHover }

          Text {
            id: replyToggleTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.isCursorApproval ? root.t("action.rejectWithFeedback", "Reject with feedback")
              : root.t("action.reply", "Reply")
            color: root.textPrimary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.Medium
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
              mouse.accepted = true
              root.replyOpen = true
              Qt.callLater(function() { replyInput.forceActiveFocus() })
            }
          }
        }
        Pill {
          visible: root.isCursorApproval && !root.isLive && !!root.service
          height: Style.space(26)
          label: root.t("action.openCursor", "Open Cursor")
          onHit: root.service.focusEntryApp(root.entry)
        }

        // Send to AI sits with the other primary actions unless an approval is waiting.
        Pill {
          visible: !entry.isMedia && !root.awaitingDecision && !root.isCursorApproval
          height: Style.space(26)
          glyph: root.composing ? "\u{f0156}" : "\u{f0674}"
          label: root.composing ? root.t("action.cancel", "Cancel")
            : root.isCritical ? root.t("action.diagnose", "Diagnose with AI") : root.t("action.sendToAi", "Send to AI")
          filled: root.isCritical && !root.composing
          tinted: !root.isCritical || root.composing
          onHit: root.composing = !root.composing
        }
      }

        Pill {
          id: moreBtn
          y: Style.space(5)
          anchors.right: parent.right
          height: Style.space(24)
          iconOnly: true
          active: root.overflowOpen
          glyph: "\u{f01d8}" // md-dots-horizontal
          label: root.t("action.more", "More actions")
          opacity: root.overflowOpen || cardHover.hovered ? 1 : 0.7
          onHit: root.overflowOpen = !root.overflowOpen
        }
      }


      // Inline Text Push / Reply input (shown automatically for reply-only, or when Reply is clicked)
      Row {
        id: replyRow
        width: parent.width
        spacing: Style.space(6)
        visible: root.isLive && root.hasInlineReply && (root.replyOnly || root.replyOpen)

        Rectangle {
          width: parent.width - sendBtn.width - Style.space(6)
          height: Style.space(28)
          radius: height / 2
          color: Util.alpha(root.themeOnAccent, 0.72)
          border.width: 1
          border.color: replyInput.activeFocus ? root.themeAccentInk : Util.alpha(root.textPrimary, 0.22)

          TextInput {
            id: replyInput
            anchors.fill: parent
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(12)
            verticalAlignment: TextInput.AlignVCenter
            color: root.textPrimary
            selectionColor: Util.alpha(root.themeAccentInk, 0.35)
            selectedTextColor: root.textPrimary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            clip: true
            maximumLength: 500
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
              text: String(entry.inlineReplyPlaceholder || root.t("reply.placeholder", "Write a reply..."))
              color: root.textMuted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
          }
        }

        Rectangle {
          id: sendBtn
          width: sendTxt.implicitWidth + Style.space(20)
          height: Style.space(28)
          radius: height / 2
          readonly property bool canSend: replyInput.text.trim().length > 0
          color: canSend
            ? (sendHover.hovered ? Qt.lighter(root.themeAccentInk, 1.08) : root.themeAccentInk)
            : Util.alpha(root.textPrimary, 0.08)

          HoverHandler { id: sendHover }

          Text {
            id: sendTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.isCursorApproval ? root.t("action.rejectAndSend", "Reject and send") : root.t("action.send", "Send")
            color: sendBtn.canSend ? root.themeOnAccent : root.textMuted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.DemiBold
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: sendBtn.canSend ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: function(mouse) {
              mouse.accepted = true
              var payload = replyInput.text.trim()
              if (payload.length > 0) {
                root.replySubmitted(payload)
                replyInput.text = ""
                root.replyOpen = false
              }
            }
          }
        }
      }

      // Inline snooze row: default, quick presets, or custom minutes
      Row {
        id: snoozeRow
        visible: root.snoozing
        width: parent.width
        spacing: Style.space(5)
        readonly property var presets: {
          var out = [root.defaultSnoozeMin]
          if (out.indexOf(30) < 0) out.push(30)
          if (out.indexOf(60) < 0) out.push(60)
          return out
        }
        Repeater {
          model: snoozeRow.presets
          Rectangle {
            id: presetChip
            required property int modelData
            required property int index
            width: presetText.implicitWidth + Style.space(16)
            height: Style.space(24)
            radius: height / 2
            color: presetHover.hovered ? Util.alpha(root.themeAccentInk, 0.22) : Util.alpha(root.themeAccentInk, index === 0 ? 0.16 : 0.08)
            border.width: 1
            border.color: Util.alpha(root.themeAccentInk, index === 0 ? 0.55 : 0.3)
            Accessible.role: Accessible.Button
            Accessible.name: "Snooze " + presetText.text
            Text {
              id: presetText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: Policy.formatSnoozeLabel(presetChip.modelData, true)
              color: root.themeAccentInk
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.weight: presetChip.index === 0 ? Font.DemiBold : Font.Normal
            }
            HoverHandler { id: presetHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: root.requestSnooze(presetChip.modelData) }
          }
        }
        TextField {
          id: snoozeMinutes
          width: Style.space(52)
          height: Style.space(24)
          padding: 0
          leftPadding: Style.space(6)
          rightPadding: Style.space(6)
          placeholderText: "min"
          placeholderTextColor: Util.alpha(root.textMuted, 0.7)
          color: root.textPrimary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          verticalAlignment: TextInput.AlignVCenter
          inputMethodHints: Qt.ImhDigitsOnly
          validator: IntValidator { bottom: 1; top: 1440 }
          Accessible.name: "Custom snooze minutes"
          background: Rectangle {
            radius: height / 2
            color: Util.alpha(root.textPrimary, 0.05)
            border.width: snoozeMinutes.activeFocus ? 2 : 1
            border.color: snoozeMinutes.activeFocus ? root.themeAccentInk : Util.alpha(root.textPrimary, 0.16)
          }
          onActiveFocusChanged: if (root.isBanner) root.replyFocusChanged(activeFocus)
          // Enter / Return snoozes for the typed minutes straight away.
          Keys.onReturnPressed: function(event) { event.accepted = true; if (acceptableInput) root.requestSnooze(Number(text)) }
          Keys.onEnterPressed: function(event) { event.accepted = true; if (acceptableInput) root.requestSnooze(Number(text)) }
        }
        Rectangle {
          id: snoozeConfirm
          readonly property bool ready: snoozeMinutes.acceptableInput && snoozeMinutes.text.length > 0
          width: snoozeConfirmText.implicitWidth + Style.space(16)
          height: Style.space(24)
          radius: height / 2
          opacity: ready ? 1 : 0.45
          color: root.themeAccentInk
          Accessible.role: Accessible.Button
          Accessible.name: "Snooze"
          Text {
            id: snoozeConfirmText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "Snooze"
            color: root.themeOnAccent
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.DemiBold
          }
          MouseArea {
            anchors.fill: parent
            enabled: snoozeConfirm.ready
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) { mouse.accepted = true; root.requestSnooze(Number(snoozeMinutes.text)) }
          }
        }
      }

      // Overflow, opened from "…": labelled so every action says what it does.
      Flow {
        id: overflowRow
        visible: root.overflowOpen
        width: parent.width
        spacing: Style.space(6)
        // Rules that match this card, run on demand (history cards included).
        Repeater {
          model: root.matchingRules
          delegate: Pill {
            required property var modelData
            glyph: "\u{f140c}" // md-lightning-bolt-outline
            label: String(modelData.name || "")
            tinted: true
            Accessible.name: root.t("action.runRule", "Run %1").arg(String(modelData.name || ""))
            onHit: root.runRule(modelData)
          }
        }
        Pill {
          visible: root.awaitingDecision
          glyph: root.composing ? "\u{f0156}" : "\u{f0674}"
          label: root.composing ? root.t("action.cancel", "Cancel") : root.t("action.sendToAi", "Send to AI")
          active: root.composing
          onHit: root.composing = !root.composing
        }
        Pill {
          glyph: root.copiedAll ? "\u{f012c}" : "\u{f018f}" // md-check / md-content-copy
          label: root.copiedAll ? root.t("action.copied", "Copied") : root.t("action.copy", "Copy")
          tinted: root.copiedAll
          onHit: root.copyNotificationText()
        }
        Pill {
          visible: root.allowSnooze
          glyph: "\u{f068e}" // md-alarm-snooze
          label: root.t("action.snooze", "Snooze")
          active: root.snoozing
          onHit: root.snoozing = !root.snoozing
        }
        Pill {
          glyph: "\u{f009b}" // md-bell-off-outline
          label: root.t("action.mute", "Mute")
          onHit: root.muteAppRequested()
        }
        Pill {
          visible: root.isBanner
          glyph: "\u{f06d1}" // md-eye-off-outline
          label: root.t("action.hide", "Hide")
          onHit: root.hidePopupRequested()
        }
        Pill {
          glyph: "\u{f0156}" // md-close
          label: root.t("action.close", "Close")
          danger: true
          onHit: root.clearRequested()
        }
      }
    }
    }
  }
}
