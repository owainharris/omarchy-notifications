import QtQuick 6.11
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Inline Focus, Mute, Per-App Mute, Allowlist, and Scheduled Profiles drawer
// inside the Notification Center.
Rectangle {
  id: root
  readonly property color themeInk: service ? service.ink : Commons.Color.popups.text
  readonly property color themeOnAccent: service ? service.onAccent : Commons.Color.background
  readonly property color themeAccentInk: service ? service.accentInk : Commons.Color.accent

  property var service: null
  property var strings: null
  property string targetAppKey: ""     // non-empty when muting a specific app
  property string targetAppName: ""

  signal closed()

  readonly property var policy: service ? service.policy : ({})
  readonly property var knownApps: service ? service.knownApps : []
  readonly property color textPrimary: root.themeInk
  readonly property color textMuted: Util.alpha(textPrimary, 0.58)

  property string selectedDuration: targetAppKey ? "1h" : "1h"

  implicitHeight: Math.min(Style.space(480), drawerFlick.contentHeight + Style.space(20))
  radius: Math.max(Style.space(10), Style.cornerRadius)
  color: service ? service.cardSurface : Commons.Color.popups.background
  border.width: 1
  border.color: Util.alpha(textPrimary, 0.16)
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

  Flickable {
    id: drawerFlick
    anchors.fill: parent
    anchors.margins: Style.space(10)
    contentWidth: width
    contentHeight: drawerCol.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
      id: drawerCol
      width: drawerFlick.width
      spacing: Style.space(12)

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
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          elide: Text.ElideRight
        }

        Rectangle {
          id: closeBtn
          width: Style.space(22)
          height: Style.space(22)
          radius: Style.space(6)
          color: closeDrawerHover.hovered ? Util.alpha(root.textPrimary, 0.14) : "transparent"
          HoverHandler { id: closeDrawerHover }
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{f0156}"
            color: root.textMuted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.closed()
          }
        }
      }

      // --------------------------------------------- Channel segmented control
      Column {
        width: parent.width
        spacing: Style.space(5)

        Text {
          textFormat: Text.PlainText
          text: root.t("focus.channel", "Mute target")
          color: root.textMuted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Row {
          width: parent.width
          spacing: Style.space(4)

          Repeater {
            model: [
              { id: "none", label: root.t("focus.channel.none", "Off") },
              { id: "banners", label: root.t("focus.channel.banners", "Popups") },
              { id: "sound", label: root.t("focus.channel.sound", "Sound") },
              { id: "both", label: root.t("focus.channel.both", "Both") }
            ]
            delegate: Rectangle {
              required property var modelData
              readonly property bool active: (root.targetAppKey ? root.currentAppChannel() : root.currentGlobalChannel()) === modelData.id
              width: (parent.width - Style.space(12)) / 4
              height: Style.space(26)
              radius: Style.space(6)
              color: active ? root.themeAccentInk : (segHover.hovered ? Util.alpha(root.textPrimary, 0.12) : Util.alpha(root.textPrimary, 0.06))
              HoverHandler { id: segHover }
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData.label
                color: active ? root.themeOnAccent : root.textPrimary
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.weight: active ? Font.DemiBold : Font.Normal
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (!root.service) return
                  var muteB = modelData.id === "banners" || modelData.id === "both"
                  var muteS = modelData.id === "sound" || modelData.id === "both"
                  var dur = modelData.id === "none" ? "none" : root.selectedDuration
                  if (root.targetAppKey) {
                    root.service.setAppMute(root.targetAppKey, root.targetAppName, muteB, muteS, dur)
                  } else {
                    root.service.setGlobalMute(muteB, muteS, dur)
                  }
                }
              }
            }
          }
        }
      }

      // ------------------------------------------------------- Duration chips
      Column {
        width: parent.width
        spacing: Style.space(5)

        Text {
          textFormat: Text.PlainText
          text: root.t("focus.duration", "Duration")
          color: root.textMuted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Flow {
          width: parent.width
          spacing: Style.space(5)

          Repeater {
            model: [
              { id: "15m", label: root.t("focus.dur.15m", "15 min") },
              { id: "1h", label: root.t("focus.dur.1h", "1 hour") },
              { id: "4h", label: root.t("focus.dur.4h", "4 hours") },
              { id: "tomorrow", label: root.t("focus.dur.tomorrow", "Until tomorrow") },
              { id: "forever", label: root.t("focus.dur.forever", "Until off") }
            ]
            delegate: Rectangle {
              required property var modelData
              readonly property bool selected: root.selectedDuration === modelData.id
              height: Style.space(24)
              width: durTxt.implicitWidth + Style.space(14)
              radius: Style.space(6)
              color: selected ? Util.alpha(root.themeAccentInk, 0.22) : Util.alpha(root.textPrimary, 0.06)
              border.width: 1
              border.color: selected ? root.themeAccentInk : Util.alpha(root.textPrimary, 0.14)

              Text {
                id: durTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData.label
                color: selected ? root.themeAccentInk : root.textPrimary
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.selectedDuration = modelData.id
                  if (!root.service) return
                  var cur = root.targetAppKey ? root.currentAppChannel() : root.currentGlobalChannel()
                  if (cur !== "none") {
                    var muteB = cur === "banners" || cur === "both"
                    var muteS = cur === "sound" || cur === "both"
                    if (root.targetAppKey) {
                      root.service.setAppMute(root.targetAppKey, root.targetAppName, muteB, muteS, modelData.id)
                    } else {
                      root.service.setGlobalMute(muteB, muteS, modelData.id)
                    }
                  }
                }
              }
            }
          }
        }
      }

      // ------------------------------ Per-app coalesce toggle (when targeting an app)
      Row {
        visible: root.targetAppKey.length > 0
        width: parent.width
        spacing: Style.space(8)

        Text {
          width: parent.width - coalesceToggle.width - Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.t("focus.app.coalesce", "Merge repeated updates")
          color: root.textPrimary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Rectangle {
          id: coalesceToggle
          readonly property bool isOn: root.currentAppRule().coalesce === "latest"
          width: Style.space(34)
          height: Style.space(18)
          radius: height / 2
          color: isOn ? root.themeAccentInk : Util.alpha(root.textPrimary, 0.2)
          Rectangle {
            width: Style.space(14)
            height: Style.space(14)
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            x: coalesceToggle.isOn ? (parent.width - width - Style.space(2)) : Style.space(2)
            color: root.themeOnAccent
            Behavior on x { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (root.service) {
                root.service.setAppCoalesce(root.targetAppKey, root.targetAppName, coalesceToggle.isOn ? "stack" : "latest")
              }
            }
          }
        }
      }

      // ------------------------------ Focus Allowlist (Global mode only)
      Column {
        visible: root.targetAppKey.length === 0 && root.knownApps.length > 0
        width: parent.width
        spacing: Style.space(5)

        Text {
          textFormat: Text.PlainText
          text: root.t("focus.allowlist", "Allow only selected apps")
          color: root.textMuted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Flow {
          width: parent.width
          spacing: Style.space(5)

          Repeater {
            model: root.knownApps
            delegate: Rectangle {
              required property var modelData
              readonly property var allowList: (root.policy && root.policy.globalMute && root.policy.globalMute.allowApps && root.policy.globalMute.allowApps.length !== undefined)
                ? root.policy.globalMute.allowApps : []
              readonly property bool allowed: allowList.indexOf(modelData.appKey) >= 0

              height: Style.space(24)
              width: allowTxt.implicitWidth + Style.space(14)
              radius: Style.space(6)
              color: allowed ? Util.alpha(root.themeAccentInk, 0.22) : Util.alpha(root.textPrimary, 0.06)
              border.width: 1
              border.color: allowed ? root.themeAccentInk : Util.alpha(root.textPrimary, 0.14)

              Text {
                id: allowTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: (allowed ? "\u{f012c} " : "") + String(modelData.appName || modelData.appKey)
                color: allowed ? root.themeAccentInk : root.textPrimary
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (root.service) root.service.toggleGlobalAllowApp(modelData.appKey)
                }
              }
            }
          }
        }
      }

      // --------------------------------------- Workspace Mute (Pages 1-6)
      Column {
        visible: root.targetAppKey.length === 0
        width: parent.width
        spacing: Style.space(5)

        Text {
          textFormat: Text.PlainText
          text: "Mute workspaces"
          color: root.textMuted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Row {
          width: parent.width
          spacing: Style.space(4)

          Repeater {
            model: 6
            delegate: Rectangle {
              required property int index
              readonly property int pageNum: index + 1
              readonly property var mutedList: (root.policy && root.policy.workspace && root.policy.workspace.mutedPages) ? root.policy.workspace.mutedPages : []
              readonly property bool isMuted: mutedList.indexOf(pageNum) >= 0

              width: (parent.width - Style.space(20)) / 6
              height: Style.space(24)
              radius: Style.space(6)
              color: isMuted ? Util.alpha(root.themeAccentInk, 0.24) : Util.alpha(root.textPrimary, 0.06)
              border.width: 1
              border.color: isMuted ? root.themeAccentInk : Util.alpha(root.textPrimary, 0.14)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "P" + pageNum
                color: isMuted ? root.themeAccentInk : root.textPrimary
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.weight: isMuted ? Font.DemiBold : Font.Normal
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: if (root.service) root.service.toggleMutedPage(pageNum)
              }
            }
          }
        }
      }

      // --------------------------------------- Scheduled Profiles (Global mode)
      Column {
        visible: root.targetAppKey.length === 0
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: root.t("focus.profiles", "Scheduled profiles")
          color: root.textMuted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Repeater {
          model: (root.policy && root.policy.profiles && root.policy.profiles.length !== undefined) ? root.policy.profiles : []
          delegate: Rectangle {
            required property var modelData
            width: drawerCol.width
            height: Style.space(38)
            radius: Style.space(7)
            color: Util.alpha(root.textPrimary, 0.05)
            border.width: 1
            border.color: modelData.enabled ? Util.alpha(root.themeAccentInk, 0.45) : Util.alpha(root.textPrimary, 0.12)

            Row {
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(8)

              Column {
                width: parent.width - profToggle.width - Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)

                Text {
                  textFormat: Text.PlainText
                  text: String(modelData.name || modelData.id)
                  color: root.textPrimary
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.weight: Font.DemiBold
                  elide: Text.ElideRight
                  width: parent.width
                }

                Text {
                  textFormat: Text.PlainText
                  text: String(modelData.start || "") + " - " + String(modelData.end || "")
                    + " · " + (modelData.muteBanners && modelData.muteSound ? "Popups & sound off"
                               : (modelData.muteBanners ? "Popups off" : "Sound off"))
                  color: root.textMuted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                  width: parent.width
                }
              }

              Rectangle {
                id: profToggle
                width: Style.space(34)
                height: Style.space(18)
                radius: height / 2
                anchors.verticalCenter: parent.verticalCenter
                color: modelData.enabled ? root.themeAccentInk : Util.alpha(root.textPrimary, 0.2)

                Rectangle {
                  width: Style.space(14)
                  height: Style.space(14)
                  radius: width / 2
                  anchors.verticalCenter: parent.verticalCenter
                  x: modelData.enabled ? (parent.width - width - Style.space(2)) : Style.space(2)
                  color: root.themeOnAccent
                  Behavior on x { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (root.service) root.service.toggleProfile(String(modelData.id))
                  }
                }
              }
            }
          }
        }
      }

      // Reset all mutes shortcut
      Rectangle {
        visible: root.targetAppKey.length === 0 && root.currentGlobalChannel() !== "none"
        width: parent.width
        height: Style.space(28)
        radius: Style.space(6)
        color: resetHover.hovered ? Util.alpha(root.themeAccentInk, 0.2) : Util.alpha(root.textPrimary, 0.06)
        HoverHandler { id: resetHover }
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.t("focus.reset", "Resume all alerts")
          color: root.themeAccentInk
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.weight: Font.DemiBold
        }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (root.service) root.service.setGlobalMute(false, false, "none")
          }
        }
      }
    }
  }
}
