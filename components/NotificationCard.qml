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
  onEntryIdentityChanged: { composing = false; snoozing = false }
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
  readonly property bool isCritical: Number(entry.urgency || 1) === 2
  readonly property bool hasActions: !!(entry && entry.actions && entry.actions.length > 0)
  readonly property bool hasInlineReply: !!entry.hasInlineReply
  readonly property var codes: (entry && entry.codes && entry.codes.length !== undefined) ? entry.codes : []
  readonly property bool isInteractive: !entry.isMedia && isLive && (hasActions || hasInlineReply)
  readonly property bool replyOnly: hasInlineReply && !hasActions
  property bool replyOpen: false
  property string copiedCode: ""
  property int pressRevision: -1

  readonly property color surfaceBg: service ? service.cardSurface : root.themeSurface
  readonly property color textPrimary: service ? service.ink : root.themeInk
  readonly property color surfaceHoverBg: Qt.tint(surfaceBg, Util.alpha(textPrimary, 0.06))
  readonly property color textSecondary: textMuted
  readonly property color textMuted: service ? service.mutedInk : textPrimary
  readonly property color borderNormal: isCritical && service ? service.dangerInk : service ? service.outline : textMuted
  readonly property real cardRadius: Style.space(service ? service.design.radius : 10)
  readonly property real inset: Style.space(service ? service.design.cardPadding : 11)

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
    if (!/^[\w.-]+$/.test(raw)) return ""
    var resolved = Quickshell.iconPath(raw, true)
    return resolved ? resolved : ""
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

  Rectangle {
    id: cardRect
    anchors.left: parent.left
    anchors.right: parent.right
    implicitHeight: contentCol.implicitHeight + 2 * root.inset
    radius: root.cardRadius
    color: cardHover.hovered ? root.surfaceHoverBg : root.surfaceBg
    border.width: root.service ? root.service.design.thickness : 1
    border.color: root.borderNormal

    Behavior on color {
      ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }

    HoverHandler { id: cardHover }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onPressed: function(mouse) {
        root.pressRevision = Number(entry.revision || 0)
        if (mouse.button === Qt.RightButton) {
          if (root.isBanner) root.hidePopupRequested()
          else root.clearRequested()
        }
      }
      onClicked: function(mouse) {
        if (mouse.button !== Qt.LeftButton) return
        if (root.pressRevision !== Number(entry.revision || 0)) return
        root.cardClicked()
      }
    }

    Column {
      id: contentCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: root.inset
      spacing: Style.space(7)

      // Top metadata row: app icon + app name + time + hover actions (mute, close)
      Row {
        id: headerRow
        width: parent.width
        spacing: Style.space(8)

        // App icon / avatar
        Rectangle {
          id: iconBox
          width: Style.space(22)
          height: Style.space(22)
          radius: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          color: Util.alpha(root.isCritical ? root.themeDangerInk : root.themeAccentInk, 0.16)
          clip: true

          Image {
            id: appImg
            anchors.fill: parent
            anchors.margins: Style.space(2)
            source: root.iconSource()
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            sourceSize.width: Style.space(36)
            sourceSize.height: Style.space(36)
            visible: status === Image.Ready
          }

          Text {
            anchors.centerIn: parent
            visible: appImg.status !== Image.Ready
            textFormat: Text.PlainText
            text: root.appInitial()
            color: root.isCritical ? root.themeDangerInk : root.themeAccentInk
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }

        // App name + unread dot
        Row {
          width: Math.max(Style.space(40), headerRow.width - iconBox.width - trailingMeta.width - Style.space(16))
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(5)

          Rectangle {
            visible: root.unread || root.isInteractive
            width: Style.space(6)
            height: Style.space(6)
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: root.isCritical ? root.themeDangerInk : root.themeAccentInk
          }

          Text {
            width: parent.width - (root.unread || root.isInteractive ? Style.space(12) : 0)
            textFormat: Text.PlainText
            text: String(entry.app || "System")
            color: root.textMuted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.DemiBold
            elide: Text.ElideRight
          }
        }

        // Trailing: timestamp or hover quick buttons (mute app, dismiss)
        Row {
          id: trailingMeta
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)

          Text {
            visible: !cardHover.hovered
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.formatAgo()
            color: root.textMuted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }

          // Snooze (visible on hover): opens the inline snooze row
          Rectangle {
            visible: cardHover.hovered && root.allowSnooze
            width: Style.space(22)
            height: Style.space(20)
            radius: Style.space(5)
            color: root.snoozing ? Util.alpha(root.themeAccentInk, 0.2) : snoozeHover.hovered ? Util.alpha(root.textPrimary, 0.14) : "transparent"
            Accessible.role: Accessible.Button
            Accessible.name: "Snooze"

            HoverHandler { id: snoozeHover }
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{f068e}" // md-alarm-snooze
              color: root.snoozing ? root.themeAccentInk : snoozeHover.hovered ? root.textPrimary : root.textMuted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: function(mouse) {
                mouse.accepted = true
                root.snoozing = !root.snoozing
              }
            }
          }

          // Hide popup (banners only): leaves it in the center
          Rectangle {
            visible: cardHover.hovered && root.isBanner
            width: Style.space(22)
            height: Style.space(20)
            radius: Style.space(5)
            color: hideHover.hovered ? Util.alpha(root.textPrimary, 0.14) : "transparent"
            Accessible.role: Accessible.Button
            Accessible.name: "Hide popup"

            HoverHandler { id: hideHover }
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{f06d1}" // md-eye-off-outline
              color: hideHover.hovered ? root.textPrimary : root.textMuted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: function(mouse) {
                mouse.accepted = true
                root.hidePopupRequested()
              }
            }
          }

          // Quick Mute App button (visible on hover)
          Rectangle {
            visible: cardHover.hovered
            width: Style.space(22)
            height: Style.space(20)
            radius: Style.space(5)
            color: muteHover.hovered ? Util.alpha(root.textPrimary, 0.14) : "transparent"

            HoverHandler { id: muteHover }
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{f009b}" // md-bell-off-outline
              color: muteHover.hovered ? root.textPrimary : root.textMuted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: function(mouse) {
                mouse.accepted = true
                root.muteAppRequested()
              }
            }
          }

          // Quick Close / Clear button (visible on hover)
          Rectangle {
            visible: cardHover.hovered
            width: Style.space(22)
            height: Style.space(20)
            radius: Style.space(5)
            color: closeHover.hovered ? Util.alpha(root.themeDangerInk, 0.22) : "transparent"

            Accessible.role: Accessible.Button
            Accessible.name: "Close notification"
            HoverHandler { id: closeHover }
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{f0156}" // md-close
              color: closeHover.hovered ? root.themeDangerInk : root.textMuted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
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

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: String(entry.summary || "")
          visible: text.length > 0
          color: root.textPrimary
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          wrapMode: Text.Wrap
          maximumLineCount: entry.isMedia ? 1 : 2
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: String(entry.body || "")
          visible: root.showBody && text.length > 0
          color: root.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
          maximumLineCount: entry.isMedia ? 1 : root.compact ? 2 : 5
          elide: Text.ElideRight
        }

        // Coalesced counter pill (e.g. "Updated 8 times")
        Text {
          visible: !entry.isMedia && Number(entry.updateCount || 0) > 0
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

      Button {
        text: root.composing ? "Cancel" : "Agent"
        onClicked: root.composing = !root.composing
      }
      Column {
        visible: root.composing
        width: parent.width
        spacing: Style.space(4)
        Label {
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.WrapAnywhere
          maximumLineCount: 5
          elide: Text.ElideRight
          color: root.textPrimary
          text: "Send to Agent · Page " + (entry.sourcePage || "unknown") + "\n" +
                (entry.app || "") + " · " + (entry.summary || "") + "\n" + (entry.body || "")
        }
        ComboBox { id: picker; width: parent.width; model: root.skills; popup.height: Style.space(168); popup.popupType: Popup.Item; Accessible.name: "Skill" }
        TextField { id: instruction; width: parent.width; maximumLength: 4000; placeholderText: "What should the agent do? (optional)" }
        Button {
          text: "Send to default agent"
          enabled: !discover.running && picker.currentIndex >= 0
          onClicked: {
            Quickshell.execDetached([root.agentHelper, "--send", Policy.agentPrompt(entry,
              picker.currentIndex > 0 ? picker.currentText : "", instruction.text)])
            root.composing = false
          }
        }
      }

      // Herald-style interactive actions (Approve / Decline / Custom + Reply toggle)
      Flow {
        id: actionsFlow
        width: parent.width
        spacing: Style.space(6)
        visible: root.isLive && (root.hasActions || (root.hasInlineReply && !root.replyOnly && !root.replyOpen))

        Repeater {
          model: (root.isLive && entry && entry.actions && entry.actions.length > 0) ? entry.actions : []
          delegate: Rectangle {
            id: actBtn
            required property var modelData
            required property int index

            readonly property string actId: String(modelData.id || "")
            readonly property string actLabel: String(modelData.label || actId)
            readonly property bool isDecline: /^(decline|deny|reject|cancel|no)$/i.test(actId) || /^(decline|deny|reject)$/i.test(actLabel)
            readonly property bool isPrimary: !isDecline && (index === 0 || /^(approve|accept|allow|yes|ok|confirm)$/i.test(actId))

            height: Style.space(26)
            width: actText.implicitWidth + Style.space(18)
            radius: Style.space(6)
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
              onPressed: { root.pressRevision = Number(entry.revision || 0) }
              onClicked: function(mouse) {
                mouse.accepted = true
                if (root.pressRevision !== Number(entry.revision || 0)) return
                root.actionTriggered(actBtn.actId)
              }
            }
          }
        }

        // Toggle inline reply box when paired with Approve/Decline buttons
        Rectangle {
          visible: root.isLive && root.hasInlineReply && !root.replyOnly && !root.replyOpen
          height: Style.space(26)
          width: replyToggleTxt.implicitWidth + Style.space(16)
          radius: Style.space(6)
          color: replyToggleHover.hovered ? Util.alpha(root.textPrimary, 0.14) : Util.alpha(root.textPrimary, 0.07)
          border.width: 1
          border.color: Util.alpha(root.textPrimary, 0.18)

          HoverHandler { id: replyToggleHover }

          Text {
            id: replyToggleTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.t("action.reply", "Reply")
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
          radius: Style.space(6)
          color: Util.alpha(root.themeOnAccent, 0.72)
          border.width: 1
          border.color: replyInput.activeFocus ? root.themeAccentInk : Util.alpha(root.textPrimary, 0.22)

          TextInput {
            id: replyInput
            anchors.fill: parent
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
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
          width: sendTxt.implicitWidth + Style.space(16)
          height: Style.space(28)
          radius: Style.space(6)
          readonly property bool canSend: replyInput.text.trim().length > 0
          color: canSend
            ? (sendHover.hovered ? Qt.lighter(root.themeAccentInk, 1.08) : root.themeAccentInk)
            : Util.alpha(root.textPrimary, 0.08)

          HoverHandler { id: sendHover }

          Text {
            id: sendTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.t("action.send", "Send")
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
            width: presetText.implicitWidth + Style.space(14)
            height: Style.space(24)
            radius: Style.space(6)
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
            radius: Style.space(6)
            color: Util.alpha(root.textPrimary, 0.05)
            border.width: snoozeMinutes.activeFocus ? 2 : 1
            border.color: snoozeMinutes.activeFocus ? root.themeAccentInk : Util.alpha(root.textPrimary, 0.16)
          }
          onActiveFocusChanged: if (root.isBanner) root.replyFocusChanged(activeFocus)
          onAccepted: if (acceptableInput) root.requestSnooze(Number(text))
        }
        Rectangle {
          id: snoozeConfirm
          readonly property bool ready: snoozeMinutes.acceptableInput && snoozeMinutes.text.length > 0
          width: snoozeConfirmText.implicitWidth + Style.space(16)
          height: Style.space(24)
          radius: Style.space(6)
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

      // macOS-style collapsed stack footer line ("4 more from Cursor")
      Row {
        width: parent.width
        spacing: Style.space(6)
        visible: root.showStackHint && root.stackExtraCount > 0

        Text {
          textFormat: Text.PlainText
          text: root.strings
            ? root.strings.tn("action.expandFrom", root.stackExtraCount)
                .arg(Commons.I18n.formatNumber(root.stackExtraCount))
                .arg(String(entry.app || "App"))
            : (root.stackExtraCount + " more from " + String(entry.app || "App"))
          color: root.stackHasPendingAsk ? root.themeAccentInk : root.textMuted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.weight: root.stackHasPendingAsk ? Font.DemiBold : Font.Normal
        }
      }
    }
  }
}
