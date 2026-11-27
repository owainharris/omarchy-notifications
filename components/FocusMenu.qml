import QtQuick 6.11
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Inline Focus, Mute, Per-App Mute, Allowlist, and Scheduled Profiles drawer
// inside the Notification Center — unified on V3 tokens and keyboard-accessible controls.
Rectangle {
  id: root
  readonly property color textPrimary: service ? service.ink : Commons.Color.popups.text
  readonly property color textSecondary: service ? service.ink2 : Util.alpha(textPrimary, 0.72)
  readonly property color textMuted: service ? service.ink3 : Util.alpha(textPrimary, 0.58)
  readonly property color themeOnAccent: service ? service.onAccent : Commons.Color.background
  readonly property color themeAccentInk: service ? service.accentInk : Commons.Color.accent
  readonly property color cardBg: service ? service.cardSurface : Commons.Color.popups.background
  readonly property color wellBg: service ? service.wellSurface : Qt.darker(cardBg, 1.15)
  readonly property color selectedBg: service ? service.selectedSurface : Qt.tint(cardBg, Util.alpha(textPrimary, 0.08))
  readonly property color strongLine: service ? service.strongLine : Util.alpha(textPrimary, 0.16)
  readonly property color hairline: service ? service.hairline : Util.alpha(textPrimary, 0.06)
  readonly property color borderLine: service ? service.borderLine : Util.alpha(textPrimary, 0.10)
  readonly property string uiFont: service ? service.uiFont : "Adwaita Sans"
  readonly property string monoFont: service ? service.monoFont : Style.font.family
  readonly property string iconFont: service ? service.iconFont : Style.font.family

  property var service: null
  property var strings: null
  property string targetAppKey: ""
  property string targetAppName: ""

  signal closed()

  readonly property var policy: service ? service.policy : ({})
  readonly property var knownApps: service ? service.knownApps : []
  property string selectedDuration: "1h"

  function motion(ms) { return service && typeof service.motion === "function" ? service.motion(ms) : Style.duration(ms) }

  implicitHeight: Math.min(Style.space(480), drawerFlick.contentHeight + Style.space(24))
  radius: Style.space(12)
  color: root.cardBg
  border.width: 1
  border.color: root.borderLine
  clip: true

  function t(key, fallback) {
    if (!strings) return fallback || key
    var v = strings.t(key)
    return (v && v !== key) ? v : (fallback || key)
  }

  function currentGlobalChannel() {
    var g = policy && policy.globalMute ? policy.globalMute : {}
    if (g.banners && g.sound) return "both"
    if (g.banners) return "banners"
    if (g.sound) return "sound"
    return "none"
  }

  function currentAppRule() {
    if (!targetAppKey || !policy || !policy.apps || !policy.apps[targetAppKey]) {
      return { muteBanners: false, muteSound: false, until: 0, coalesce: "stack" }
    }
    return policy.apps[targetAppKey]
  }

  function currentAppChannel() {
    var r = currentAppRule()
    if (r.muteBanners && r.muteSound) return "both"
    if (r.muteBanners) return "banners"
    if (r.muteSound) return "sound"
    return "none"
  }

  // Shared V3 round-knob toggle
  component V3Toggle: Rectangle {
    id: tg
    property bool checked: false
    property string accessibleLabel: ""
    signal toggled()
    activeFocusOnTab: true
    width: Style.space(36)
    height: Style.space(20)
    radius: height / 2
    color: checked ? root.themeAccentInk : root.strongLine
    border.width: activeFocus ? 2 : 0
    border.color: Util.alpha(root.themeAccentInk, 0.65)
    Accessible.role: Accessible.CheckBox
    Accessible.name: accessibleLabel
    Accessible.checked: checked
    Behavior on color { ColorAnimation { duration: root.motion(110) } }
    Keys.onSpacePressed: function(e) { e.accepted = true; tg.toggled() }
    Keys.onReturnPressed: function(e) { e.accepted = true; tg.toggled() }
    Rectangle {
      width: Style.space(14)
      height: width
      radius: width / 2
      anchors.verticalCenter: parent.verticalCenter
      x: tg.checked ? (parent.width - width - Style.space(3)) : Style.space(3)
      color: tg.checked ? root.themeOnAccent : root.textPrimary
      Behavior on x { NumberAnimation { duration: root.motion(130); easing.type: Easing.OutCubic } }
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    MouseArea { anchors.fill: parent; onClicked: tg.toggled() }
  }

  Flickable {
    id: drawerFlick
    anchors.fill: parent
    anchors.margins: Style.space(12)
    contentWidth: width
    contentHeight: drawerCol.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
      id: drawerCol
      width: drawerFlick.width
      spacing: Style.space(14)

      // Header row
      Row {
        width: parent.width
        spacing: Style.space(6)

        Text {
          width: parent.width - closeBtn.width - Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.targetAppKey
            ? ("Mute " + (root.targetAppName || root.targetAppKey))
            : root.t("focus.title", "Focus & Mute")
          color: root.textPrimary
          font.family: root.uiFont
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          elide: Text.ElideRight
        }

        Rectangle {
          id: closeBtn
          activeFocusOnTab: true
          width: Style.space(28)
          height: width
          radius: Style.space(7)
          color: closeHover.hovered ? root.selectedBg : "transparent"
          border.width: activeFocus ? 2 : 0
          border.color: Util.alpha(root.themeAccentInk, 0.65)
          Accessible.role: Accessible.Button
          Accessible.name: "Close Focus menu"
          HoverHandler { id: closeHover; cursorShape: Qt.PointingHandCursor }
          Keys.onReturnPressed: function(e) { e.accepted = true; root.closed() }
          Keys.onSpacePressed: function(e) { e.accepted = true; root.closed() }
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{f0156}"
            color: closeHover.hovered ? root.textPrimary : root.textMuted
            font.family: root.iconFont
            font.pixelSize: Style.font.bodySmall
          }
          MouseArea { anchors.fill: parent; onClicked: root.closed() }
        }
      }

      // Channel segmented control (neutral S3 active inside well track)
      Column {
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: root.t("focus.channel", "Mute target")
          color: root.textMuted
          font.family: root.uiFont
          font.pixelSize: Style.font.caption
          font.weight: Font.DemiBold
        }

        Rectangle {
          width: parent.width
          height: Style.space(32)
          radius: Style.space(7)
          color: root.wellBg

          Row {
            anchors.fill: parent
            anchors.margins: Style.space(3)
            spacing: Style.space(2)

            Repeater {
              model: [
                { id: "none", label: root.t("focus.channel.none", "Off") },
                { id: "banners", label: root.t("focus.channel.banners", "Popups") },
                { id: "sound", label: root.t("focus.channel.sound", "Sound") },
                { id: "both", label: root.t("focus.channel.both", "Both") }
              ]
              delegate: Rectangle {
                id: chanSeg
                required property var modelData
                readonly property bool active: (root.targetAppKey ? root.currentAppChannel() : root.currentGlobalChannel()) === modelData.id
                activeFocusOnTab: true
                width: (parent.width - Style.space(6)) / 4
                height: parent.height
                radius: Style.space(5)
                color: active ? root.selectedBg : (segHover.hovered ? Util.alpha(root.textPrimary, 0.05) : "transparent")
                border.width: activeFocus ? 2 : 0
                border.color: Util.alpha(root.themeAccentInk, 0.65)
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData.label
                Accessible.checked: active
                function pick() {
                  if (!root.service) return
                  var muteB = modelData.id === "banners" || modelData.id === "both"
                  var muteS = modelData.id === "sound" || modelData.id === "both"
                  var dur = modelData.id === "none" ? "none" : root.selectedDuration
                  if (root.targetAppKey) root.service.setAppMute(root.targetAppKey, root.targetAppName, muteB, muteS, dur)
                  else root.service.setGlobalMute(muteB, muteS, dur)
                }
                HoverHandler { id: segHover; cursorShape: Qt.PointingHandCursor }
                Keys.onReturnPressed: function(e) { e.accepted = true; pick() }
                Keys.onSpacePressed: function(e) { e.accepted = true; pick() }
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: active ? root.textPrimary : root.textMuted
                  font.family: root.uiFont
                  font.pixelSize: Style.font.bodySmall
                  font.weight: active ? Font.DemiBold : Font.Normal
                }
                MouseArea { anchors.fill: parent; onClicked: chanSeg.pick() }
              }
            }
          }
        }
      }

      // Duration chips
      Column {
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: root.t("focus.duration", "Duration")
          color: root.textMuted
          font.family: root.uiFont
          font.pixelSize: Style.font.caption
          font.weight: Font.DemiBold
        }

        Flow {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [
              { id: "15m", label: root.t("focus.dur.15m", "15 min") },
              { id: "1h", label: root.t("focus.dur.1h", "1 hour") },
              { id: "4h", label: root.t("focus.dur.4h", "4 hours") },
              { id: "tomorrow", label: root.t("focus.dur.tomorrow", "Until tomorrow") },
              { id: "forever", label: root.t("focus.dur.forever", "Until off") }
            ]
            delegate: Rectangle {
              id: durChip
              required property var modelData
              readonly property bool selected: root.selectedDuration === modelData.id
              activeFocusOnTab: true
              height: Style.space(26)
              width: durTxt.implicitWidth + Style.space(16)
              radius: Style.space(6)
              color: selected ? root.selectedBg : durHover.hovered ? Util.alpha(root.textPrimary, 0.06) : root.wellBg
              border.width: activeFocus ? 2 : 0
              border.color: Util.alpha(root.themeAccentInk, 0.65)
              Accessible.role: Accessible.RadioButton
              Accessible.name: modelData.label
              Accessible.checked: selected
              function pick() {
                root.selectedDuration = modelData.id
                if (!root.service) return
                var cur = root.targetAppKey ? root.currentAppChannel() : root.currentGlobalChannel()
                if (cur !== "none") {
                  var muteB = cur === "banners" || cur === "both"
                  var muteS = cur === "sound" || cur === "both"
                  if (root.targetAppKey) root.service.setAppMute(root.targetAppKey, root.targetAppName, muteB, muteS, modelData.id)
                  else root.service.setGlobalMute(muteB, muteS, modelData.id)
                }
              }
              HoverHandler { id: durHover; cursorShape: Qt.PointingHandCursor }
              Keys.onReturnPressed: function(e) { e.accepted = true; pick() }
              Keys.onSpacePressed: function(e) { e.accepted = true; pick() }
              Text {
                id: durTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData.label
                color: selected ? root.textPrimary : root.textSecondary
                font.family: root.uiFont
                font.pixelSize: Style.font.bodySmall
                font.weight: selected ? Font.Medium : Font.Normal
              }
              MouseArea { anchors.fill: parent; onClicked: durChip.pick() }
            }
          }
        }
      }

      // Per-app coalesce toggle (row label + switch share hit target)
      Item {
        visible: root.targetAppKey.length > 0
        width: parent.width
        height: Style.space(32)

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: if (root.service) root.service.setAppCoalesce(root.targetAppKey, root.targetAppName, coalesceToggle.checked ? "stack" : "latest")
        }
        Text {
          anchors.left: parent.left
          anchors.right: coalesceToggle.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.t("focus.app.coalesce", "Merge repeated updates")
          color: root.textPrimary
          font.family: root.uiFont
          font.pixelSize: Style.font.bodySmall
        }
        V3Toggle {
          id: coalesceToggle
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          checked: root.currentAppRule().coalesce === "latest"
          accessibleLabel: root.t("focus.app.coalesce", "Merge repeated updates")
          onToggled: if (root.service) root.service.setAppCoalesce(root.targetAppKey, root.targetAppName, checked ? "stack" : "latest")
        }
      }

      // Focus Allowlist (Global mode only)
      Column {
        visible: root.targetAppKey.length === 0 && root.knownApps.length > 0
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: root.t("focus.allowlist", "Allow only selected apps")
          color: root.textMuted
          font.family: root.uiFont
          font.pixelSize: Style.font.caption
          font.weight: Font.DemiBold
        }

        Flow {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: root.knownApps
            delegate: Rectangle {
              id: allowChip
              required property var modelData
              readonly property var allowList: (root.policy && root.policy.globalMute && root.policy.globalMute.allowApps && root.policy.globalMute.allowApps.length !== undefined)
                ? root.policy.globalMute.allowApps : []
              readonly property bool allowed: allowList.indexOf(modelData.appKey) >= 0
              activeFocusOnTab: true
              height: Style.space(26)
              width: allowRow.implicitWidth + Style.space(16)
              radius: Style.space(6)
              color: allowed ? (service ? service.accentSoft : Util.alpha(root.themeAccentInk, 0.14)) : allowHover.hovered ? root.selectedBg : root.wellBg
              border.width: activeFocus ? 2 : 0
              border.color: Util.alpha(root.themeAccentInk, 0.65)
              Accessible.role: Accessible.CheckBox
              Accessible.name: String(modelData.appName || modelData.appKey)
              Accessible.checked: allowed
              HoverHandler { id: allowHover; cursorShape: Qt.PointingHandCursor }
              Keys.onReturnPressed: function(e) { e.accepted = true; if (root.service) root.service.toggleGlobalAllowApp(modelData.appKey) }
              Keys.onSpacePressed: function(e) { e.accepted = true; if (root.service) root.service.toggleGlobalAllowApp(modelData.appKey) }
              Row {
                id: allowRow
                anchors.centerIn: parent
                spacing: Style.space(4)
                Text {
                  visible: allowChip.allowed
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "\u{f012c}"
                  color: root.themeAccentInk
                  font.family: root.iconFont
                  font.pixelSize: Style.font.caption
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: String(modelData.appName || modelData.appKey)
                  color: allowChip.allowed ? root.textPrimary : root.textSecondary
                  font.family: root.uiFont
                  font.pixelSize: Style.font.bodySmall
                }
              }
              MouseArea {
                anchors.fill: parent
                onClicked: if (root.service) root.service.toggleGlobalAllowApp(modelData.appKey)
              }
            }
          }
        }
      }

      // Workspace Mute (Pages 1-6, neutral S3 selected inside well track)
      Column {
        visible: root.targetAppKey.length === 0
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: "Mute workspaces"
          color: root.textMuted
          font.family: root.uiFont
          font.pixelSize: Style.font.caption
          font.weight: Font.DemiBold
        }

        Rectangle {
          width: parent.width
          height: Style.space(30)
          radius: Style.space(7)
          color: root.wellBg

          Row {
            anchors.fill: parent
            anchors.margins: Style.space(3)
            spacing: Style.space(2)

            Repeater {
              model: 6
              delegate: Rectangle {
                id: pageBtn
                required property int index
                readonly property int pageNum: index + 1
                readonly property var mutedList: (root.policy && root.policy.workspace && root.policy.workspace.mutedPages) ? root.policy.workspace.mutedPages : []
                readonly property bool isMuted: mutedList.indexOf(pageNum) >= 0
                activeFocusOnTab: true
                width: (parent.width - Style.space(10)) / 6
                height: parent.height
                radius: Style.space(5)
                color: isMuted ? root.selectedBg : (pgHover.hovered ? Util.alpha(root.textPrimary, 0.05) : "transparent")
                border.width: activeFocus ? 2 : 0
                border.color: Util.alpha(root.themeAccentInk, 0.65)
                Accessible.role: Accessible.CheckBox
                Accessible.name: "Mute workspace P" + pageNum
                Accessible.checked: isMuted
                HoverHandler { id: pgHover; cursorShape: Qt.PointingHandCursor }
                Keys.onReturnPressed: function(e) { e.accepted = true; if (root.service) root.service.toggleMutedPage(pageNum) }
                Keys.onSpacePressed: function(e) { e.accepted = true; if (root.service) root.service.toggleMutedPage(pageNum) }
                Row {
                  anchors.centerIn: parent
                  spacing: Style.space(3)
                  Text {
                    visible: pageBtn.isMuted
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: "\u{f009b}"
                    color: root.textSecondary
                    font.family: root.iconFont
                    font.pixelSize: Style.font.caption - 1
                  }
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: "P" + pageNum
                    color: pageBtn.isMuted ? root.textPrimary : root.textMuted
                    font.family: root.monoFont
                    font.pixelSize: Style.font.caption
                    font.weight: pageBtn.isMuted ? Font.DemiBold : Font.Normal
                    font.features: ({ "tnum": 1 })
                  }
                }
                MouseArea { anchors.fill: parent; onClicked: if (root.service) root.service.toggleMutedPage(pageNum) }
              }
            }
          }
        }
      }

      // Scheduled Profiles (Global mode)
      Column {
        visible: root.targetAppKey.length === 0
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: root.t("focus.profiles", "Scheduled profiles")
          color: root.textMuted
          font.family: root.uiFont
          font.pixelSize: Style.font.caption
          font.weight: Font.DemiBold
        }

        Repeater {
          model: (root.policy && root.policy.profiles && root.policy.profiles.length !== undefined) ? root.policy.profiles : []
          delegate: Rectangle {
            required property var modelData
            width: drawerCol.width
            height: Style.space(44)
            radius: Style.space(8)
            color: root.wellBg

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: if (root.service) root.service.toggleProfile(String(modelData.id))
            }

            Row {
              anchors.fill: parent
              anchors.leftMargin: Style.space(12)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(8)

              Column {
                width: parent.width - profToggle.width - Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  textFormat: Text.PlainText
                  text: String(modelData.name || modelData.id)
                  color: root.textPrimary
                  font.family: root.uiFont
                  font.pixelSize: Style.font.bodySmall
                  font.weight: Font.Medium
                  elide: Text.ElideRight
                  width: parent.width
                }

                Text {
                  textFormat: Text.PlainText
                  text: String(modelData.start || "") + " – " + String(modelData.end || "")
                    + " · " + (modelData.muteBanners && modelData.muteSound ? "Popups & sound off"
                               : (modelData.muteBanners ? "Popups off" : "Sound off"))
                  color: root.textMuted
                  font.family: root.uiFont
                  font.pixelSize: Style.font.caption
                  font.features: ({ "tnum": 1 })
                  elide: Text.ElideRight
                  width: parent.width
                }
              }

              V3Toggle {
                id: profToggle
                anchors.verticalCenter: parent.verticalCenter
                checked: !!modelData.enabled
                accessibleLabel: String(modelData.name || modelData.id)
                onToggled: if (root.service) root.service.toggleProfile(String(modelData.id))
              }
            }
          }
        }
      }

      // Resume all alerts
      Rectangle {
        visible: root.targetAppKey.length === 0 && root.currentGlobalChannel() !== "none"
        activeFocusOnTab: true
        width: parent.width
        height: Style.space(30)
        radius: Style.space(7)
        color: resetHover.hovered ? root.selectedBg : root.wellBg
        border.width: activeFocus ? 2 : 0
        border.color: Util.alpha(root.themeAccentInk, 0.65)
        Accessible.role: Accessible.Button
        Accessible.name: root.t("focus.reset", "Resume all alerts")
        HoverHandler { id: resetHover; cursorShape: Qt.PointingHandCursor }
        Keys.onReturnPressed: function(e) { e.accepted = true; if (root.service) root.service.setGlobalMute(false, false, "none") }
        Keys.onSpacePressed: function(e) { e.accepted = true; if (root.service) root.service.setGlobalMute(false, false, "none") }
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.t("focus.reset", "Resume all alerts")
          color: root.themeAccentInk
          font.family: root.uiFont
          font.pixelSize: Style.font.bodySmall
          font.weight: Font.Medium
        }
        MouseArea {
          anchors.fill: parent
          onClicked: if (root.service) root.service.setGlobalMute(false, false, "none")
        }
      }
    }
  }
}
