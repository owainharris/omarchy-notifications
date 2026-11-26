import QtQuick 6.11
import QtQuick.Controls as QQC
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "../lib/Policy.js" as Policy

// Settings for the notification center: grouped cards with inset hairlines,
// pill toggles, steppers and segmented controls. Every color comes from the
// service's design tokens so it reads the same in all four theme modes.
Item {
  id: view
  required property var service
  required property string mediaLabel
  required property var panelRoot
  signal back()
  property var draft: null
  readonly property var d: service.design
  readonly property var general: service.policy.general || {}
  readonly property int tab: Math.max(0, Math.min(2, Number(panelRoot.settingsTab) || 0))

  // ------------------------------------------------------------- tokens
  readonly property color ink: service.ink
  readonly property color muted: service.mutedInk
  readonly property color accent: service.accentInk
  readonly property color danger: service.dangerInk
  readonly property color surface: service.surface
  readonly property bool lightSurface: Policy.luminance(surface) > 0.179
  readonly property color cardBg: d.mode === "Custom" ? service.cardSurface : Qt.tint(surface, Util.alpha(ink, 0.045))
  readonly property color fieldBg: Qt.tint(cardBg, Util.alpha(ink, 0.035))
  readonly property color selectedFill: Qt.tint(cardBg, Util.alpha(accent, 0.2))
  readonly property color hairline: Util.alpha(ink, 0.09)
  readonly property color edge: Util.alpha(ink, 0.13)
  readonly property color knob: lightSurface ? surface : ink
  readonly property int inset: Style.space(12)
  readonly property int rowH: Style.space(40)

  function generalField(key, value) {
    var patch = {}
    patch[key] = value
    service.put("general", patch)
  }
  function designField(key, value) {
    var patch = {}
    patch[key] = value
    service.put("design", patch)
  }
  function setColor(key, hex) {
    var patch = {}
    patch[key] = hex
    if (key === "hex") patch.border = "Custom"
    service.put("design", patch)
  }
  function newDraft() {
    return {id:"profile-"+Date.now(),name:"",days:[1,2,3,4,5],start:"09:00",end:"17:00",priority:10,enabled:true,muteBanners:true,muteSound:true,allowApps:[]}
  }
  function editProfile(p) {
    draft = Object.assign({}, p)
    Qt.callLater(function() { if (editorAnchor) flick.contentY = Math.max(0, Math.min(editorAnchor.y - Style.space(4), flick.contentHeight - flick.height)) })
  }

  Component.onDestruction: panelRoot.picking = false
  Process {
    id: picker
    property string target
    command: ["/usr/bin/hyprpicker","-f","hex"]
    stdout: StdioCollector { onStreamFinished: if (Policy.hexRgb(text.trim())) view.setColor(picker.target,text.trim()) }
    onExited: view.panelRoot.picking = false
  }

  Rectangle { anchors.fill: parent; color: view.surface }

  // ------------------------------------------------------------- building blocks
  component Label2: Text {
    textFormat: Text.PlainText
    color: view.ink
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
  }
  component Caption: Label2 {
    color: view.muted
    font.pixelSize: Style.font.caption
  }
  component SectionLabel: Label2 {
    color: view.muted
    font.pixelSize: Style.font.bodySmall
    font.weight: Font.DemiBold
    leftPadding: Style.space(4)
  }
  component Hairline: Rectangle {
    x: view.inset
    width: parent ? parent.width - 2 * view.inset : 0
    height: 1
    color: view.hairline
  }
  component Group: Rectangle {
    default property alias content: groupCol.data
    width: parent ? parent.width : 0
    height: groupCol.implicitHeight
    radius: Style.space(10)
    color: view.cardBg
    border.width: 1
    border.color: view.edge
    Column { id: groupCol; width: parent.width }
  }
  component Section: Column {
    id: sec
    property alias title: sectionTitle.text
    property string action: ""
    signal actionClicked()
    width: parent ? parent.width : 0
    spacing: Style.space(6)
    Item {
      width: parent.width
      height: sectionTitle.implicitHeight
      SectionLabel {
        id: sectionTitle
        width: parent.width - (actionLabel.visible ? actionLabel.width + Style.space(8) : 0)
      }
      Label2 {
        id: actionLabel
        visible: sec.action.length > 0
        anchors.right: parent.right
        anchors.rightMargin: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        text: sec.action
        color: view.accent
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.DemiBold
        Accessible.role: Accessible.Button
        Accessible.name: sec.action
        MouseArea { anchors.fill: parent; anchors.margins: -Style.space(4); cursorShape: Qt.PointingHandCursor; onClicked: sec.actionClicked() }
      }
    }
  }
  component SettingRow: Item {
    id: sr
    property string title
    property string subtitle: ""
    property bool rule: true
    property bool dim: false
    default property alias trailing: trail.data
    width: parent ? parent.width : 0
    height: subtitle.length > 0 ? Style.space(50) : view.rowH
    Hairline { visible: sr.rule }
    Column {
      anchors.left: parent.left
      anchors.leftMargin: view.inset
      anchors.right: trail.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      opacity: sr.dim ? 0.45 : 1
      Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      Label2 { width: parent.width; text: sr.title }
      Caption { width: parent.width; visible: text.length > 0; text: sr.subtitle }
    }
    Row {
      id: trail
      anchors.right: parent.right
      anchors.rightMargin: view.inset
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)
    }
  }
  component PillToggle: Item {
    id: pt
    property bool checked: false
    property string label: ""
    signal toggled(bool value)
    width: Style.space(38)
    height: Style.space(22)
    opacity: enabled ? 1 : 0.4
    activeFocusOnTab: true
    Accessible.role: Accessible.CheckBox
    Accessible.checked: checked
    Accessible.name: label
    Keys.onSpacePressed: pt.toggled(!pt.checked)
    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: pt.checked ? view.accent : Util.alpha(view.ink, 0.16)
      border.width: pt.activeFocus ? 2 : 1
      border.color: pt.activeFocus ? Util.alpha(view.accent, 0.8) : pt.checked ? view.accent : Util.alpha(view.ink, 0.1)
      Behavior on color { ColorAnimation { duration: Style.duration(140) } }
    }
    Rectangle {
      width: parent.height - Style.space(6)
      height: width
      radius: width / 2
      y: Style.space(3)
      x: pt.checked ? pt.width - width - Style.space(3) : Style.space(3)
      color: pt.checked ? view.knob : Qt.tint(view.surface, Util.alpha(view.ink, view.lightSurface ? 0.02 : 0.72))
      border.width: view.lightSurface ? 1 : 0
      border.color: Util.alpha(view.ink, 0.12)
      Behavior on x { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
    }
    MouseArea {
      anchors.fill: parent
      anchors.margins: -Style.space(4)
      cursorShape: Qt.PointingHandCursor
      onClicked: pt.toggled(!pt.checked)
    }
  }
  component StepButton: Item {
    id: sb
    property string glyph
    signal hit()
    width: Style.space(26)
    height: parent ? parent.height : Style.space(26)
    Rectangle {
      anchors.fill: parent
      anchors.margins: Style.space(2)
      radius: Style.space(5)
      color: sbArea.pressed ? Util.alpha(view.ink, 0.14) : sbArea.containsMouse && sb.enabled ? Util.alpha(view.ink, 0.07) : "transparent"
    }
    Label2 {
      anchors.centerIn: parent
      text: sb.glyph
      font.pixelSize: Style.font.title
      color: sb.enabled ? view.ink : Util.alpha(view.muted, 0.5)
    }
    MouseArea {
      id: sbArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: sb.hit()
      onPressAndHold: repeatTimer.start()
      onReleased: repeatTimer.stop()
      onCanceled: repeatTimer.stop()
    }
    Timer { id: repeatTimer; interval: 70; repeat: true; onTriggered: if (sb.enabled) sb.hit(); else stop() }
  }
  component Stepper: Rectangle {
    id: st
    property int value: 0
    property int from: 0
    property int to: 100
    property int step: 1
    property var format: function(v) { return Commons.I18n.formatNumber(v) }
    property int valueWidth: Style.space(52)
    signal moved(int value)
    function bump(dir) {
      var n = Math.max(from, Math.min(to, value + dir * step))
      if (n !== value) moved(n)
    }
    width: valueWidth + Style.space(52) + 2
    height: Style.space(26)
    radius: Style.space(7)
    color: Util.alpha(view.ink, 0.03)
    border.width: 1
    border.color: view.edge
    opacity: enabled ? 1 : 0.45
    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    WheelHandler { onWheel: function(e) { st.bump(e.angleDelta.y > 0 ? 1 : -1) } }
    Row {
      anchors.fill: parent
      StepButton { glyph: "−"; enabled: st.value > st.from; onHit: st.bump(-1); Accessible.name: "Decrease" }
      Rectangle { width: 1; height: parent.height - Style.space(10); anchors.verticalCenter: parent.verticalCenter; color: view.hairline }
      Label2 {
        width: st.valueWidth
        height: parent.height
        horizontalAlignment: Text.AlignHCenter
        text: st.format(st.value)
        font.features: { "tnum": 1 }
      }
      Rectangle { width: 1; height: parent.height - Style.space(10); anchors.verticalCenter: parent.verticalCenter; color: view.hairline }
      StepButton { glyph: "+"; enabled: st.value < st.to; onHit: st.bump(1); Accessible.name: "Increase" }
    }
  }
  component Segmented: Rectangle {
    id: seg
    property var options: []
    property var labels: null
    property var dots: null
    property string current: ""
    property bool strong: false
    signal picked(string value)
    height: Style.space(28)
    radius: Style.space(8)
    color: Util.alpha(view.ink, 0.04)
    border.width: 1
    border.color: view.edge
    Row {
      anchors.fill: parent
      anchors.margins: Style.space(2)
      Repeater {
        model: seg.options
        Item {
          id: segItem
          required property int index
          required property string modelData
          readonly property bool on: seg.current === modelData
          width: (seg.width - Style.space(4)) / Math.max(1, seg.options.length)
          height: parent.height
          Accessible.role: Accessible.RadioButton
          Accessible.checked: on
          Accessible.name: segLabel.text
          Rectangle {
            anchors.fill: parent
            radius: Style.space(6)
            color: segItem.on ? view.selectedFill : segHover.hovered ? Util.alpha(view.ink, 0.05) : "transparent"
            border.width: segItem.on ? 1 : 0
            border.color: Util.alpha(view.accent, 0.4)
            Behavior on color { ColorAnimation { duration: Style.duration(140) } }
          }
          Rectangle {
            visible: segItem.index > 0 && !segItem.on && seg.current !== seg.options[segItem.index - 1]
            width: 1
            height: parent.height * 0.5
            anchors.verticalCenter: parent.verticalCenter
            color: view.hairline
          }
          Row {
            anchors.centerIn: parent
            spacing: Style.space(5)
            Rectangle {
              visible: !!seg.dots
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(8)
              height: width
              radius: width / 2
              color: seg.dots ? seg.dots[segItem.index] : "transparent"
              border.width: 1
              border.color: Util.alpha(view.ink, 0.35)
            }
            Label2 {
              id: segLabel
              width: Math.min(implicitWidth, segItem.width - (seg.dots ? Style.space(17) : Style.space(6)))
              text: seg.labels ? seg.labels[segItem.index] : segItem.modelData
              color: segItem.on ? view.ink : view.muted
              font.pixelSize: seg.strong ? Style.font.body : Style.font.bodySmall
              font.weight: segItem.on ? Font.DemiBold : Font.Normal
            }
          }
          HoverHandler { id: segHover; cursorShape: Qt.PointingHandCursor }
          TapHandler { onTapped: seg.picked(segItem.modelData) }
        }
      }
    }
  }
  component ChipButton: Rectangle {
    id: cb
    property string text
    property string glyph: ""
    property string kind: "plain" // plain | danger | primary | accent
    property real minWidth: 0
    signal clicked()
    width: Math.max(minWidth, cbRow.implicitWidth + Style.space(20))
    height: Style.space(24)
    radius: Style.space(7)
    opacity: enabled ? 1 : 0.4
    color: kind === "primary" ? (cbArea.containsMouse ? Qt.lighter(view.accent, 1.08) : view.accent)
         : kind === "danger" ? Util.alpha(view.danger, cbArea.containsMouse ? 0.18 : 0.08)
         : kind === "accent" ? Util.alpha(view.accent, cbArea.containsMouse ? 0.2 : 0.12)
         : Util.alpha(view.ink, cbArea.containsMouse ? 0.1 : 0.05)
    border.width: 1
    border.color: kind === "primary" ? view.accent
                : kind === "danger" ? Util.alpha(view.danger, 0.45)
                : kind === "accent" ? Util.alpha(view.accent, 0.5)
                : view.edge
    Accessible.role: Accessible.Button
    Accessible.name: text
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    Row {
      id: cbRow
      anchors.centerIn: parent
      spacing: Style.space(6)
      Label2 {
        visible: cb.glyph.length > 0
        text: cb.glyph
        color: cbText.color
        font.pixelSize: Style.font.title
      }
      Label2 {
        id: cbText
        text: cb.text
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
        color: cb.kind === "primary" ? view.service.onAccent : cb.kind === "danger" ? view.danger : cb.kind === "accent" ? view.accent : view.ink
      }
    }
    MouseArea {
      id: cbArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: cb.clicked()
    }
  }
  component DayDots: Row {
    id: dd
    property var days: []
    spacing: Style.space(3)
    Repeater {
      model: ["S","M","T","W","T","F","S"]
      Rectangle {
        required property int index
        required property string modelData
        readonly property bool on: dd.days.indexOf(index) >= 0
        width: Style.space(15)
        height: width
        radius: width / 2
        color: on ? Util.alpha(view.accent, 0.24) : "transparent"
        border.width: 1
        border.color: on ? Util.alpha(view.accent, 0.6) : Util.alpha(view.ink, 0.18)
        Label2 {
          anchors.centerIn: parent
          text: parent.modelData
          font.pixelSize: Style.font.caption - 1
          font.weight: parent.on ? Font.DemiBold : Font.Normal
          color: parent.on ? view.accent : view.muted
        }
      }
    }
  }
  component Input: QQC.TextField {
    id: inp
    height: Style.space(30)
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    color: view.ink
    placeholderTextColor: Util.alpha(view.muted, 0.7)
    selectionColor: Util.alpha(view.accent, 0.4)
    selectedTextColor: view.ink
    leftPadding: Style.space(10)
    rightPadding: Style.space(10)
    topPadding: 0
    bottomPadding: 0
    verticalAlignment: TextInput.AlignVCenter
    background: Rectangle {
      radius: Style.space(7)
      color: view.fieldBg
      border.width: inp.activeFocus ? 2 : 1
      border.color: inp.activeFocus ? view.accent : inp.acceptableInput ? view.edge : Util.alpha(view.danger, 0.6)
    }
  }
  component PxSlider: Item {
    id: sl
    property int value: 0
    property int from: 0
    property int to: 32
    property string label: ""
    signal moved(int value)
    width: Style.space(118)
    height: Style.space(22)
    activeFocusOnTab: true
    Accessible.role: Accessible.Slider
    Accessible.name: label
    readonly property real frac: (Math.max(from, Math.min(to, value)) - from) / Math.max(1, to - from)
    function setAt(mx) {
      var f = (mx - knobDot.width / 2) / Math.max(1, width - knobDot.width)
      var v = Math.round(from + Math.max(0, Math.min(1, f)) * (to - from))
      if (v !== value) moved(v)
    }
    Keys.onLeftPressed: if (value > from) moved(value - 1)
    Keys.onRightPressed: if (value < to) moved(value + 1)
    Rectangle {
      id: track
      x: knobDot.width / 2
      width: parent.width - knobDot.width
      height: Style.space(4)
      radius: height / 2
      anchors.verticalCenter: parent.verticalCenter
      color: Util.alpha(view.ink, 0.14)
      Rectangle {
        width: parent.width * sl.frac
        height: parent.height
        radius: parent.radius
        color: view.accent
      }
    }
    Rectangle {
      id: knobDot
      width: Style.space(16)
      height: width
      radius: width / 2
      anchors.verticalCenter: parent.verticalCenter
      x: sl.frac * (sl.width - width)
      color: view.knob
      border.width: sl.activeFocus ? 2 : 1
      border.color: sl.activeFocus ? view.accent : Util.alpha(view.ink, 0.22)
      scale: slArea.pressed ? 1.1 : 1
      Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    }
    MouseArea {
      id: slArea
      anchors.fill: parent
      anchors.topMargin: -Style.space(6)
      anchors.bottomMargin: -Style.space(6)
      preventStealing: true
      cursorShape: Qt.PointingHandCursor
      onPressed: function(m) { sl.forceActiveFocus(); sl.setAt(m.x) }
      onPositionChanged: function(m) { if (pressed) sl.setAt(m.x) }
    }
  }
  component ValuePill: Rectangle {
    property alias text: vpText.text
    width: Style.space(44)
    height: Style.space(22)
    radius: Style.space(6)
    color: Util.alpha(view.ink, 0.03)
    border.width: 1
    border.color: view.edge
    Label2 {
      id: vpText
      anchors.centerIn: parent
      font.pixelSize: Style.font.bodySmall
      font.features: { "tnum": 1 }
    }
  }
  component FieldLabel: Caption {
    font.pixelSize: Style.font.caption
    color: view.muted
  }

  // ------------------------------------------------------------- layout
  ColumnLayout {
    anchors.fill: parent
    spacing: Style.space(10)

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(10)
      Rectangle {
        width: Style.space(28)
        height: width
        radius: Style.space(8)
        color: backArea.containsMouse ? Util.alpha(view.ink, 0.1) : Util.alpha(view.ink, 0.04)
        border.width: 1
        border.color: view.edge
        Accessible.role: Accessible.Button
        Accessible.name: "Back"
        Label2 { anchors.centerIn: parent; text: "󰅁"; font.pixelSize: Style.font.title }
        MouseArea { id: backArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.back() }
      }
      Label2 {
        Layout.fillWidth: true
        text: "Notifications"
        font.pixelSize: Style.font.heading
        font.weight: Font.DemiBold
      }
    }

    Segmented {
      Layout.fillWidth: true
      height: Style.space(30)
      strong: true
      options: ["General","Profiles","Design"]
      current: options[view.tab]
      onPicked: function(v) { view.panelRoot.settingsTab = options.indexOf(v); flick.contentY = 0 }
    }

    Flickable {
      id: flick
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true
      contentWidth: width
      contentHeight: pages.implicitHeight + Style.space(8)
      boundsBehavior: Flickable.StopAtBounds
      QQC.ScrollBar.vertical: QQC.ScrollBar {
        policy: flick.contentHeight > flick.height ? QQC.ScrollBar.AsNeeded : QQC.ScrollBar.AlwaysOff
        contentItem: Rectangle { implicitWidth: Style.space(4); radius: width / 2; color: Util.alpha(view.ink, 0.25) }
      }

      Column {
        id: pages
        width: flick.width - Style.space(8)
        spacing: Style.space(16)

        // ===================================================== General
        Section {
          visible: view.tab === 0
          title: "Notification types & behavior"
          Group {
            SettingRow {
              title: "Show popups"
              subtitle: "Display live banners on screen (off keeps alerts in drawer only)"
              rule: false
              PillToggle { label: parent.parent.title; checked: view.panelRoot.popupsEnabled; onToggled: function(v) { view.generalField("popupsEnabled", v) } }
            }
            SettingRow {
              title: "Play sound"
              subtitle: "Play a subtle sound on new notifications"
              PillToggle { label: parent.parent.title; checked: view.panelRoot.soundEnabled; onToggled: function(v) { view.generalField("soundEnabled", v) } }
            }
            SettingRow {
              title: "Show message previews"
              PillToggle { label: parent.parent.title; checked: view.panelRoot.showBody; onToggled: function(v) { view.generalField("showBody", v) } }
            }
            SettingRow {
              title: view.mediaLabel
              dim: !view.panelRoot.showBody
              PillToggle { label: parent.parent.title; enabled: view.panelRoot.showBody; checked: view.panelRoot.showMediaThumbnails; onToggled: function(v) { view.generalField("showMediaThumbnails", v) } }
            }
            SettingRow {
              title: "Click notification to copy"
              subtitle: "Copy title and body instead of focusing the app"
              PillToggle { label: parent.parent.title; checked: view.panelRoot.clickToCopy; onToggled: function(v) { view.generalField("clickToCopy", v) } }
            }
            SettingRow {
              title: "Keep until closed or acted on"
              subtitle: "Banners wait until you close, click or answer them"
              PillToggle { label: parent.parent.title; checked: view.panelRoot.keepBannersUntilActed; onToggled: function(v) { view.generalField("keepBannersUntilActed", v) } }
            }
            SettingRow {
              title: "Banner duration"
              dim: view.panelRoot.keepBannersUntilActed
              Stepper {
                enabled: !view.panelRoot.keepBannersUntilActed
                from: 2000; to: 60000; step: 1000
                value: Policy.clampBannerDuration(view.panelRoot.bannerDurationMs)
                format: function(v) { return Commons.I18n.formatNumber(Math.round(v / 1000)) + " s" }
                onMoved: function(v) { view.generalField("bannerDurationMs", v) }
              }
            }
            SettingRow {
              title: "Default snooze"
              Stepper {
                from: 1; to: 1440
                step: value >= 120 ? 30 : value >= 60 ? 15 : value >= 5 ? 5 : 1
                value: Policy.clampSnoozeMinutes(view.general.defaultSnoozeMin)
                format: function(v) { return Policy.formatSnoozeLabel(v) }
                onMoved: function(v) { view.generalField("defaultSnoozeMin", v) }
              }
            }
            Item {
              width: parent.width
              height: badgeCol.implicitHeight + Style.space(20)
              Hairline {}
              Column {
                id: badgeCol
                x: view.inset
                y: Style.space(10)
                width: parent.width - 2 * view.inset
                spacing: Style.space(8)
                Label2 { text: "Unread badge" }
                Segmented {
                  width: parent.width
                  options: ["Count","Dot","Highlight","None"]
                  current: view.panelRoot.badge
                  onPicked: function(v) { view.generalField("badge", v) }
                }
              }
            }
          }
        }

        Section {
          id: wsSection
          visible: view.tab === 0
          title: "Workspaces"
          readonly property var ws: view.service.policy.workspace || {}
          readonly property var mutedList: ws.mutedPages ? ws.mutedPages : []
          Group {
            SettingRow {
              title: "Current workspace only"
              subtitle: "Hide notifications from other workspaces"
              rule: false
              PillToggle { label: parent.parent.title; checked: !!wsSection.ws.currentPageOnly; onToggled: function(v) { view.service.setCurrentPageOnly(v) } }
            }
            SettingRow {
              title: "Show workspace badges"
              subtitle: "Show unread notification indicators on the workspace switcher"
              PillToggle { label: parent.parent.title; checked: wsSection.ws.showOnSwitcher !== false; onToggled: function(v) { view.service.setShowOnSwitcher(v) } }
            }
            Item {
              width: parent.width
              height: wsStyleCol.implicitHeight + Style.space(20)
              opacity: wsSection.ws.showOnSwitcher !== false ? 1 : 0.45
              Hairline {}
              Column {
                id: wsStyleCol
                x: view.inset
                y: Style.space(10)
                width: parent.width - 2 * view.inset
                spacing: Style.space(8)
                Label2 { text: "Workspace badge style" }
                Segmented {
                  width: parent.width
                  enabled: wsSection.ws.showOnSwitcher !== false
                  options: ["Dot","Count","Glow","Ring"]
                  current: wsSection.ws.badgeStyle || "Dot"
                  onPicked: function(v) { view.service.setWorkspaceBadgeStyle(v) }
                }
              }
            }
            Item {
              id: muteBlock
              readonly property var mutedList: wsSection.mutedList
              width: parent.width
              height: muteCol.implicitHeight + Style.space(20)
              Hairline {}
              Column {
                id: muteCol
                x: view.inset
                y: Style.space(10)
                width: parent.width - 2 * view.inset
                spacing: Style.space(8)
                Item {
                  width: parent.width
                  height: Style.space(18)
                  Label2 { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Mute workspaces" }
                  Caption {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: muteBlock.mutedList.length > 0 ? Commons.I18n.formatNumber(muteBlock.mutedList.length) + " muted" : "None muted"
                    color: muteBlock.mutedList.length > 0 ? view.danger : view.muted
                    font.weight: Font.Medium
                  }
                }
                Row {
                  width: parent.width
                  spacing: Style.space(5)
                  Repeater {
                    model: 6
                    Rectangle {
                      id: pagePill
                      required property int index
                      readonly property int pageNum: index + 1
                      readonly property bool isMuted: muteBlock.mutedList.indexOf(pageNum) >= 0
                      width: (parent.width - Style.space(25)) / 6
                      height: Style.space(26)
                      radius: height / 2
                      color: isMuted ? Util.alpha(view.danger, pillHover.hovered ? 0.2 : 0.13)
                                     : Util.alpha(view.ink, pillHover.hovered ? 0.09 : 0.04)
                      border.width: 1
                      border.color: isMuted ? Util.alpha(view.danger, 0.55) : view.edge
                      Accessible.role: Accessible.CheckBox
                      Accessible.checked: isMuted
                      Accessible.name: "Mute workspace " + pageNum
                      Behavior on color { ColorAnimation { duration: Style.duration(140) } }
                      Row {
                        anchors.centerIn: parent
                        spacing: Style.space(4)
                        Rectangle {
                          visible: pagePill.isMuted
                          anchors.verticalCenter: parent.verticalCenter
                          width: Style.space(5)
                          height: width
                          radius: width / 2
                          color: view.danger
                        }
                        Label2 {
                          text: "P" + pagePill.pageNum
                          font.pixelSize: Style.font.bodySmall
                          font.weight: pagePill.isMuted ? Font.DemiBold : Font.Normal
                          color: pagePill.isMuted ? view.danger : view.ink
                        }
                      }
                      HoverHandler { id: pillHover; cursorShape: Qt.PointingHandCursor }
                      TapHandler { onTapped: view.service.toggleMutedPage(pagePill.pageNum) }
                    }
                  }
                }
                Caption { width: parent.width; text: "Muted workspaces skip banners and sounds." }
              }
            }
          }
        }

        Section {
          visible: view.tab === 0
          title: "History"
          Group {
            SettingRow {
              title: "Keep history for"
              rule: false
              Stepper {
                from: 1; to: 90
                valueWidth: Style.space(60)
                value: view.panelRoot.keepDays
                format: function(v) { return Commons.I18n.formatNumber(v) + (v === 1 ? " day" : " days") }
                onMoved: function(v) { view.generalField("keepDays", v) }
              }
            }
            SettingRow {
              title: "Maximum items"
              Stepper {
                from: 50; to: 2000; step: 50
                valueWidth: Style.space(60)
                value: view.panelRoot.maxItems
                onMoved: function(v) { view.generalField("maxItems", v) }
              }
            }
          }
        }

        Section {
          id: shortcutsSection
          visible: view.tab === 0
          title: "Shortcuts"
          readonly property var sc: (view.service.policy && view.service.policy.shortcuts) ? view.service.policy.shortcuts : ({ muteAll: "SUPER + ALT + M", muteWorkspace: "SUPER + ALT + W" })
          Group {
            Item {
              width: parent.width
              height: scCol.implicitHeight + Style.space(22)
              Column {
                id: scCol
                x: view.inset
                y: Style.space(10)
                width: parent.width - 2 * view.inset
                spacing: Style.space(8)
                FieldLabel { text: "Mute / unmute all notifications" }
                Row {
                  width: parent.width
                  spacing: Style.space(6)
                  Input {
                    id: muteAllKeyInput
                    width: parent.width - muteAllClear.width - Style.space(6)
                    placeholderText: "e.g. SUPER + ALT + M"
                    text: String(shortcutsSection.sc.muteAll || "")
                    onEditingFinished: view.service.setShortcut("muteAll", text)
                  }
                  ChipButton {
                    id: muteAllClear
                    height: Style.space(30)
                    text: "Clear"
                    onClicked: { muteAllKeyInput.text = ""; view.service.setShortcut("muteAll", "") }
                  }
                }
                Rectangle { width: parent.width; height: 1; color: view.hairline }
                FieldLabel { text: "Mute / unmute current workspace" }
                Row {
                  width: parent.width
                  spacing: Style.space(6)
                  Input {
                    id: muteWsKeyInput
                    width: parent.width - muteWsClear.width - Style.space(6)
                    placeholderText: "e.g. SUPER + ALT + W"
                    text: String(shortcutsSection.sc.muteWorkspace || "")
                    onEditingFinished: view.service.setShortcut("muteWorkspace", text)
                  }
                  ChipButton {
                    id: muteWsClear
                    height: Style.space(30)
                    text: "Clear"
                    onClicked: { muteWsKeyInput.text = ""; view.service.setShortcut("muteWorkspace", "") }
                  }
                }
                Caption { width: parent.width; text: "Defaults avoid all Omarchy bindings. Changes apply live via Hyprland." }
              }
            }
          }
        }

        Section {
          visible: view.tab === 0
          title: "App overrides"
          Group {
            Item {
              visible: view.service.knownApps.length === 0
              width: parent.width
              height: view.rowH
              Caption { x: view.inset; width: parent.width - 2 * view.inset; height: parent.height; text: "Apps show up here after they send a notification." }
            }
            Repeater {
              model: view.service.knownApps
              Item {
                id: appRow
                required property var modelData
                required property int index
                readonly property var rule: view.service.policy.apps[modelData.appKey] || {}
                readonly property bool isMuted: !!(rule.muteBanners || rule.muteSound)
                readonly property string name: String(modelData.appName || modelData.appKey || "")
                width: parent.width
                height: Style.space(50)
                Hairline { visible: appRow.index > 0 }
                Rectangle {
                  id: avatar
                  x: view.inset
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(26)
                  height: width
                  radius: Style.space(7)
                  color: Util.alpha(appRow.isMuted ? view.danger : view.accent, 0.14)
                  border.width: 1
                  border.color: Util.alpha(appRow.isMuted ? view.danger : view.accent, 0.4)
                  Label2 {
                    anchors.centerIn: parent
                    text: appRow.name.length > 0 ? appRow.name.charAt(0).toUpperCase() : "?"
                    font.weight: Font.DemiBold
                    color: appRow.isMuted ? view.danger : view.accent
                  }
                }
                Column {
                  anchors.left: avatar.right
                  anchors.leftMargin: Style.space(10)
                  anchors.right: appTrail.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)
                  Label2 { width: parent.width; text: appRow.name }
                  Caption {
                    width: parent.width
                    text: appRow.rule.muteBanners && appRow.rule.muteSound ? "Banners + sound muted"
                        : appRow.rule.muteBanners ? "Banners muted"
                        : appRow.rule.muteSound ? "Sound muted" : "All notifications on"
                    color: appRow.isMuted ? view.danger : view.muted
                  }
                }
                Row {
                  id: appTrail
                  anchors.right: parent.right
                  anchors.rightMargin: view.inset
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(6)
                  ChipButton {
                    visible: appRow.isMuted
                    anchors.verticalCenter: parent.verticalCenter
                    kind: "accent"
                    text: "Unmute"
                    onClicked: view.service.setAppMute(appRow.modelData.appKey, appRow.modelData.appName, false, false, "")
                  }
                  Segmented {
                    width: Style.space(108)
                    height: Style.space(26)
                    options: ["stack","latest"]
                    labels: ["Stack","Latest"]
                    current: appRow.rule.coalesce === "latest" ? "latest" : "stack"
                    onPicked: function(v) { view.service.setAppCoalesce(appRow.modelData.appKey, appRow.modelData.appName, v) }
                  }
                }
              }
            }
          }
        }

        // ===================================================== Profiles
        Section {
          visible: view.tab === 1
          title: "Scheduled profiles"
          action: "+ Add profile"
          onActionClicked: view.editProfile(view.newDraft())
          Group {
            Item {
              visible: view.service.policy.profiles.length === 0
              width: parent.width
              height: view.rowH
              Caption { x: view.inset; width: parent.width - 2 * view.inset; height: parent.height; text: "No scheduled profiles yet." }
            }
            Repeater {
              model: view.service.policy.profiles
              Item {
                id: prof
                required property var modelData
                required property int index
                readonly property bool editing: !!view.draft && view.draft.id === modelData.id
                width: parent.width
                height: profCol.implicitHeight + Style.space(20)
                Hairline { visible: prof.index > 0 }
                Rectangle {
                  visible: prof.editing
                  x: 0
                  y: Style.space(8)
                  width: Style.space(3)
                  height: parent.height - Style.space(16)
                  radius: width / 2
                  color: view.accent
                }
                Column {
                  id: profCol
                  x: view.inset
                  y: Style.space(10)
                  width: parent.width - 2 * view.inset
                  spacing: Style.space(6)
                  Item {
                    width: parent.width
                    height: Style.space(22)
                    Label2 {
                      anchors.left: parent.left
                      anchors.right: profToggle.left
                      anchors.rightMargin: Style.space(8)
                      anchors.verticalCenter: parent.verticalCenter
                      text: prof.modelData.name
                      font.pixelSize: Style.font.subtitle
                      font.weight: Font.DemiBold
                      color: prof.modelData.enabled ? view.ink : view.muted
                    }
                    PillToggle {
                      id: profToggle
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      label: prof.modelData.name
                      checked: !!prof.modelData.enabled
                      onToggled: view.service.toggleProfile(prof.modelData.id)
                    }
                  }
                  Row {
                    spacing: Style.space(8)
                    Label2 { text: "󰥔"; color: view.muted; font.pixelSize: Style.font.body; anchors.verticalCenter: parent.verticalCenter }
                    Label2 {
                      anchors.verticalCenter: parent.verticalCenter
                      text: prof.modelData.start + " – " + prof.modelData.end
                      color: prof.modelData.enabled ? view.ink : view.muted
                      font.features: { "tnum": 1 }
                    }
                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: prioText.implicitWidth + Style.space(14)
                      height: Style.space(18)
                      radius: height / 2
                      color: Util.alpha(view.ink, 0.06)
                      Caption { id: prioText; anchors.centerIn: parent; text: "Priority " + Commons.I18n.formatNumber(prof.modelData.priority || 0) }
                    }
                    Rectangle {
                      visible: String(prof.modelData.shortcut || "").length > 0
                      anchors.verticalCenter: parent.verticalCenter
                      width: scPillText.implicitWidth + Style.space(12)
                      height: Style.space(18)
                      radius: height / 2
                      color: Util.alpha(view.accent, 0.14)
                      border.width: 1
                      border.color: Util.alpha(view.accent, 0.35)
                      Caption { id: scPillText; anchors.centerIn: parent; color: view.accent; text: String(prof.modelData.shortcut || "") }
                    }
                  }
                  Item {
                    width: parent.width
                    height: Style.space(24)
                    DayDots { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; days: prof.modelData.days || [] }
                    Row {
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(6)
                      ChipButton { text: "Edit"; onClicked: view.editProfile(prof.modelData) }
                      ChipButton {
                        text: "Delete"
                        kind: "danger"
                        onClicked: {
                          if (view.draft && view.draft.id === prof.modelData.id) view.draft = null
                          view.service.commitProfile(prof.modelData.id, null)
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }

        Item {
          id: editorAnchor
          visible: view.tab === 1 && !!view.draft
          width: parent.width
          height: editorLoader.item ? editorLoader.item.implicitHeight : 0
          Loader {
            id: editorLoader
            width: parent.width
            active: view.tab === 1 && !!view.draft
            sourceComponent: editorComponent
          }
        }

        // ===================================================== Design
        Group {
          visible: view.tab === 2
          Item {
            width: parent.width
            height: previewCol.implicitHeight + Style.space(22)
            Column {
              id: previewCol
              x: view.inset
              y: Style.space(10)
              width: parent.width - 2 * view.inset
              spacing: Style.space(8)
              FieldLabel { text: "Live preview" }
              NotificationCard {
                width: parent.width
                service: view.service
                entry: ({app:"Calendar", summary:"Design review", body:"Starts in five minutes.", ts:view.panelRoot.now})
              }
            }
          }
        }

        Section {
          visible: view.tab === 2
          title: "Appearance"
          Group {
            Item {
              width: parent.width
              height: appearanceCol.implicitHeight + Style.space(22)
              Column {
                id: appearanceCol
                x: view.inset
                y: Style.space(10)
                width: parent.width - 2 * view.inset
                spacing: Style.space(8)
                Label2 { text: "Theme" }
                Segmented {
                  width: parent.width
                  options: ["Follow Omarchy","Dark","Light","Custom"]
                  labels: ["Omarchy","Dark","Light","Custom"]
                  dots: [Commons.Color.accent, "#21242a", "#fafafa", view.d.accent]
                  current: view.d.mode
                  onPicked: function(v) { view.designField("mode", v) }
                }
                Item { width: 1; height: Style.space(2) }
                Rectangle { width: parent.width; height: 1; color: view.hairline }
                Item { width: 1; height: Style.space(2) }
                Label2 { text: "Border color" }
                Segmented {
                  width: parent.width
                  options: ["Theme","Accent","Subtle","Custom"]
                  current: view.d.border
                  onPicked: function(v) { view.designField("border", v) }
                }
              }
            }
          }
        }

        Section {
          id: colorsSection
          visible: view.tab === 2 && (view.d.mode === "Custom" || view.d.border === "Custom")
          title: view.d.mode === "Custom" ? "Custom colors" : "Custom border"
          property string pickedRole: "accent"
          readonly property var roleKeys: view.d.mode === "Custom" ? ["panel","card","primary","muted","accent","urgent","hex"] : ["hex"]
          readonly property var roleNames: view.d.mode === "Custom" ? ["Panel","Card","Primary","Muted","Accent","Urgent","Border"] : ["Border"]
          readonly property string roleKey: roleKeys.indexOf(pickedRole) >= 0 ? pickedRole : roleKeys[0]
          readonly property string roleName: roleNames[roleKeys.indexOf(roleKey)]
          readonly property var rgb: Policy.hexRgb(view.d[roleKey]) || [0,0,0]
          Group {
            Item {
              width: parent.width
              height: colorCol.implicitHeight + Style.space(22)
              Column {
                id: colorCol
                x: view.inset
                y: Style.space(12)
                width: parent.width - 2 * view.inset
                spacing: Style.space(10)
                Row {
                  id: swatchRow
                  width: parent.width
                  readonly property real cell: width / 7
                  Repeater {
                    model: colorsSection.roleKeys
                    Item {
                      id: swatch
                      required property int index
                      required property string modelData
                      readonly property bool on: colorsSection.roleKey === modelData
                      width: swatchRow.cell
                      height: swatchCol.implicitHeight
                      Accessible.role: Accessible.RadioButton
                      Accessible.checked: on
                      Accessible.name: colorsSection.roleNames[index]
                      Column {
                        id: swatchCol
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Style.space(5)
                        Item {
                          anchors.horizontalCenter: parent.horizontalCenter
                          width: Style.space(36)
                          height: width
                          Rectangle {
                            anchors.fill: parent
                            radius: Style.space(11)
                            color: "transparent"
                            border.width: 2
                            border.color: view.accent
                            opacity: swatch.on ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: Style.duration(140) } }
                          }
                          Rectangle {
                            anchors.fill: parent
                            anchors.margins: Style.space(4)
                            radius: Style.space(8)
                            color: view.d[swatch.modelData]
                            border.width: 1
                            border.color: Util.alpha(view.ink, 0.2)
                          }
                        }
                        Caption {
                          anchors.horizontalCenter: parent.horizontalCenter
                          text: colorsSection.roleNames[swatch.index]
                          color: swatch.on ? view.ink : view.muted
                          font.weight: swatch.on ? Font.DemiBold : Font.Normal
                        }
                      }
                      HoverHandler { cursorShape: Qt.PointingHandCursor }
                      TapHandler { onTapped: colorsSection.pickedRole = swatch.modelData }
                    }
                  }
                }
                Rectangle { width: parent.width; height: 1; color: view.hairline }
                Row {
                  id: hexRow
                  width: parent.width
                  spacing: Style.space(6)
                  readonly property real channelW: (width - 3 * spacing) * 0.18
                  Column {
                    width: hexRow.width - 3 * hexRow.channelW - 3 * hexRow.spacing
                    spacing: Style.space(4)
                    FieldLabel { text: "Hex" }
                    Input {
                      id: hexInput
                      width: parent.width
                      leftPadding: Style.space(30)
                      text: String(view.d[colorsSection.roleKey]).toUpperCase()
                      font.features: { "tnum": 1 }
                      validator: RegularExpressionValidator { regularExpression: /#[0-9a-fA-F]{6}/ }
                      onTextEdited: if (acceptableInput) view.setColor(colorsSection.roleKey, text.toLowerCase())
                      Rectangle {
                        x: Style.space(9)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(14)
                        height: width
                        radius: Style.space(4)
                        color: view.d[colorsSection.roleKey]
                        border.width: 1
                        border.color: Util.alpha(view.ink, 0.25)
                      }
                    }
                  }
                  Repeater {
                    model: ["R","G","B"]
                    Column {
                      required property int index
                      required property string modelData
                      width: hexRow.channelW
                      spacing: Style.space(4)
                      FieldLabel { text: parent.modelData }
                      Input {
                        width: parent.width
                        leftPadding: Style.space(4)
                        rightPadding: Style.space(4)
                        horizontalAlignment: TextInput.AlignHCenter
                        font.features: { "tnum": 1 }
                        text: String(colorsSection.rgb[parent.index])
                        validator: IntValidator { bottom: 0; top: 255 }
                        Accessible.name: parent.modelData
                        onTextEdited: {
                          if (!acceptableInput || text.length === 0) return
                          var channels = (Policy.hexRgb(view.d[colorsSection.roleKey]) || [0,0,0]).slice()
                          channels[parent.index] = Number(text)
                          view.setColor(colorsSection.roleKey, Policy.rgbHex(channels))
                        }
                      }
                    }
                  }
                }
                Rectangle {
                  width: parent.width
                  height: Style.space(30)
                  radius: height / 2
                  opacity: picker.running ? 0.5 : 1
                  color: Util.alpha(view.accent, pickArea.containsMouse ? 0.2 : 0.1)
                  border.width: 1
                  border.color: Util.alpha(view.accent, 0.55)
                  Accessible.role: Accessible.Button
                  Accessible.name: "Pick from screen"
                  Row {
                    anchors.centerIn: parent
                    spacing: Style.space(7)
                    Label2 { text: "󰈊"; color: view.accent; font.pixelSize: Style.font.title }
                    Label2 { text: picker.running ? "Click anywhere on screen…" : "Pick from screen"; color: view.accent; font.weight: Font.DemiBold }
                  }
                  MouseArea {
                    id: pickArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !picker.running
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { picker.target = colorsSection.roleKey; view.panelRoot.picking = true; picker.running = true }
                  }
                }
                Caption {
                  width: parent.width
                  wrapMode: Text.WordWrap
                  text: colorsSection.roleKeys.length > 1
                    ? "Edits " + colorsSection.roleName + ". Click a swatch to choose another role."
                    : "Edits the border color. Pick Custom theme to edit every role."
                }
              }
            }
          }
        }

        Section {
          id: drawerSection
          visible: view.tab === 2
          title: "Drawer"
          readonly property bool bgOn: view.d.showDrawerBackground !== false
          // "" = follow the theme surface; the rest are quiet dark/light bases.
          readonly property var swatches: ["", "#1a1b26", "#16161e", "#24283b", "#1e1e2e", "#2e3440", "#000000", "#f5f5f7"]
          Group {
            SettingRow {
              title: "Show drawer background"
              subtitle: "Off: cards float on the wallpaper, header becomes a pill bar"
              rule: false
              PillToggle {
                label: "Show drawer background"
                checked: drawerSection.bgOn
                onToggled: function(v) { view.designField("showDrawerBackground", v) }
              }
            }
            SettingRow {
              id: opacityRow
              title: "Background opacity"
              dim: !drawerSection.bgOn
              PxSlider {
                anchors.verticalCenter: parent.verticalCenter
                enabled: drawerSection.bgOn
                opacity: enabled ? 1 : 0.45
                label: opacityRow.title
                from: 0; to: 100
                value: view.d.drawerOpacity
                onMoved: function(v) { view.designField("drawerOpacity", v) }
              }
              ValuePill {
                anchors.verticalCenter: parent.verticalCenter
                opacity: drawerSection.bgOn ? 1 : 0.45
                text: Commons.I18n.formatNumber(view.d.drawerOpacity) + "%"
              }
            }
            Item {
              width: parent.width
              height: bgCol.implicitHeight + Style.space(22)
              Hairline {}
              Column {
                id: bgCol
                x: view.inset
                y: Style.space(11)
                width: parent.width - 2 * view.inset
                spacing: Style.space(9)
                opacity: drawerSection.bgOn ? 1 : 0.45
                enabled: drawerSection.bgOn
                Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
                Item {
                  width: parent.width
                  height: Style.space(20)
                  Label2 { anchors.verticalCenter: parent.verticalCenter; text: "Background color" }
                  Caption {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: view.d.drawerBgColor ? String(view.d.drawerBgColor).toUpperCase() : "Theme default"
                  }
                }
                Row {
                  spacing: Style.space(8)
                  Repeater {
                    model: drawerSection.swatches
                    Item {
                      id: bgSwatch
                      required property string modelData
                      readonly property bool on: String(view.d.drawerBgColor || "") === modelData
                      width: Style.space(28)
                      height: width
                      Accessible.role: Accessible.RadioButton
                      Accessible.checked: on
                      Accessible.name: modelData ? modelData : "Theme default"
                      Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "transparent"
                        border.width: 2
                        border.color: view.accent
                        opacity: bgSwatch.on ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Style.duration(140) } }
                      }
                      Rectangle {
                        anchors.fill: parent
                        anchors.margins: Style.space(4)
                        radius: width / 2
                        color: bgSwatch.modelData ? bgSwatch.modelData : view.service.surface
                        border.width: 1
                        border.color: Util.alpha(view.ink, 0.28)
                        Label2 {
                          visible: !bgSwatch.modelData
                          anchors.centerIn: parent
                          text: "A"
                          font.pixelSize: Style.font.caption
                          font.weight: Font.DemiBold
                          color: view.muted
                        }
                      }
                      HoverHandler { cursorShape: Qt.PointingHandCursor }
                      TapHandler { onTapped: view.designField("drawerBgColor", bgSwatch.modelData) }
                    }
                  }
                }
                Row {
                  width: parent.width
                  spacing: Style.space(6)
                  Input {
                    id: drawerHex
                    width: Style.space(120)
                    leftPadding: Style.space(30)
                    placeholderText: "Theme"
                    text: String(view.d.drawerBgColor || "").toUpperCase()
                    font.features: { "tnum": 1 }
                    validator: RegularExpressionValidator { regularExpression: /(#[0-9a-fA-F]{6})?/ }
                    Accessible.name: "Drawer background hex"
                    onTextEdited: {
                      if (text.length === 0) view.designField("drawerBgColor", "")
                      else if (acceptableInput) view.designField("drawerBgColor", text.toLowerCase())
                    }
                    Rectangle {
                      x: Style.space(9)
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(14)
                      height: width
                      radius: width / 2
                      color: view.d.drawerBgColor ? view.d.drawerBgColor : view.service.surface
                      border.width: 1
                      border.color: Util.alpha(view.ink, 0.25)
                    }
                  }
                  Rectangle {
                    height: Style.space(30)
                    width: drawerPickRow.implicitWidth + Style.space(22)
                    radius: height / 2
                    opacity: picker.running ? 0.5 : 1
                    color: Util.alpha(view.accent, drawerPickArea.containsMouse ? 0.2 : 0.1)
                    border.width: 1
                    border.color: Util.alpha(view.accent, 0.55)
                    Accessible.role: Accessible.Button
                    Accessible.name: "Pick drawer color from screen"
                    Row {
                      id: drawerPickRow
                      anchors.centerIn: parent
                      spacing: Style.space(6)
                      Label2 { text: "󰈊"; color: view.accent }
                      Label2 { text: "Pick"; color: view.accent; font.weight: Font.DemiBold }
                    }
                    MouseArea {
                      id: drawerPickArea
                      anchors.fill: parent
                      hoverEnabled: true
                      enabled: !picker.running
                      cursorShape: Qt.PointingHandCursor
                      onClicked: { picker.target = "drawerBgColor"; view.panelRoot.picking = true; picker.running = true }
                    }
                  }
                }
              }
            }
            SettingRow {
              title: "Open animation"
              Segmented {
                width: Style.space(210)
                options: ["Fan","Slide","Scale","None"]
                current: view.d.openAnimation
                onPicked: function(v) { view.designField("openAnimation", v) }
              }
            }
          }
          Caption {
            width: parent.width
            leftPadding: Style.space(4)
            wrapMode: Text.WordWrap
            text: "Fan cascades each card in like a dock folder; Slide and Scale move the whole drawer; None is instant. Applies even when desktop animations are off."
          }
        }

        Section {
          visible: view.tab === 2
          title: "Geometry"
          Group {
            Repeater {
              model: [["Panel padding","panelPadding",32],["Card padding","cardPadding",32],["Border thickness","thickness",4],["Corner radius","radius",24],["Notification gap","gap",32],["Group gap","groupGap",40]]
              SettingRow {
                id: geoRow
                required property var modelData
                required property int index
                readonly property string keyName: modelData[1]
                title: modelData[0]
                rule: index > 0
                Stepper {
                  visible: geoRow.keyName === "thickness"
                  from: 0; to: geoRow.modelData[2]
                  valueWidth: Style.space(44)
                  value: view.d[geoRow.keyName]
                  format: function(v) { return Commons.I18n.formatNumber(v) + " px" }
                  onMoved: function(v) { view.designField(geoRow.keyName, v) }
                }
                PxSlider {
                  visible: geoRow.keyName !== "thickness"
                  anchors.verticalCenter: parent.verticalCenter
                  label: geoRow.title
                  from: 0; to: geoRow.modelData[2]
                  value: view.d[geoRow.keyName]
                  onMoved: function(v) { view.designField(geoRow.keyName, v) }
                }
                ValuePill {
                  visible: geoRow.keyName !== "thickness"
                  anchors.verticalCenter: parent.verticalCenter
                  text: Commons.I18n.formatNumber(view.d[geoRow.keyName]) + " px"
                }
              }
            }
          }
        }

        Rectangle {
          visible: view.tab === 2
          width: parent.width
          height: Style.space(34)
          radius: Style.space(10)
          color: Util.alpha(view.danger, resetArea.containsMouse ? 0.14 : 0.05)
          border.width: 1
          border.color: Util.alpha(view.danger, 0.45)
          Accessible.role: Accessible.Button
          Accessible.name: "Reset design to defaults"
          Row {
            anchors.centerIn: parent
            spacing: Style.space(7)
            Label2 { text: "󰑐"; color: view.danger; font.pixelSize: Style.font.title }
            Label2 { text: "Reset design to defaults"; color: view.danger; font.weight: Font.DemiBold }
          }
          MouseArea { id: resetArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.service.resetDesign() }
        }
      }
    }
  }

  // ------------------------------------------------------------- profile editor
  Component {
    id: editorComponent
    Column {
      id: editor
      spacing: Style.space(6)
      readonly property var p: view.draft || {}
      readonly property bool isNew: !view.service.policy.profiles.some(function(x) { return x.id === editor.p.id })
      property var days: (p.days || []).slice()
      property var apps: (p.allowApps || []).slice()
      property var pages: (p.mutedPages || []).slice()
      readonly property bool valid: nameField.text.trim().length > 0 && Policy.parseMinutes(start.text) >= 0 && Policy.parseMinutes(end.text) >= 0 && start.text !== end.text
      readonly property string summary: {
        var names = ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"]
        var ds = days.slice().sort()
        var dayText = ds.length === 7 ? "Every day" : ds.length === 5 && ds.join() === "1,2,3,4,5" ? "Mon–Fri" : ds.length === 2 && ds.join() === "0,6" ? "Weekends" : ds.length === 0 ? "No days" : ds.map(function(i) { return names[i] }).join(", ")
        var a = Policy.parseMinutes(start.text), b = Policy.parseMinutes(end.text)
        if (a < 0 || b < 0 || a === b) return dayText
        var mins = (b - a + 1440) % 1440
        var h = Math.floor(mins / 60), m = mins % 60
        return dayText + " · " + (h > 0 ? h + " h" : "") + (h > 0 && m > 0 ? " " : "") + (m > 0 ? m + " min" : "")
      }
      function addApp(raw) {
        var s = String(raw || "").replace(/,/g, " ").trim()
        if (!s) return
        var next = apps.slice()
        s.split(/\s+/).forEach(function(x) { if (x && next.indexOf(x) < 0) next.push(x) })
        apps = next
      }
      function save() {
        if (!valid) return
        var pending = appInput.text.trim()
        if (pending) addApp(pending)
        view.service.upsertProfile(Object.assign({}, view.draft, {name:nameField.text.trim(),days:days.slice().sort(),start:start.text,end:end.text,priority:priority.value,muteBanners:popups.checked,muteSound:sound.checked,allowApps:apps.slice(),mutedPages:pages.slice().sort(),shortcut:Policy.normalizeShortcut(profShortcutField.text)}))
        view.draft = null
      }

      SectionLabel { width: parent.width; text: editor.isNew ? "New profile" : "Edit profile" }
      Group {
        Item {
          width: parent.width
          height: topCol.implicitHeight + Style.space(22)
          Column {
            id: topCol
            x: view.inset
            y: Style.space(10)
            width: parent.width - 2 * view.inset
            spacing: Style.space(6)
            FieldLabel { text: "Name" }
            Input { id: nameField; width: parent.width; placeholderText: "Profile name"; text: editor.p.name || ""; maximumLength: 60 }
            Item { width: 1; height: Style.space(2) }
            FieldLabel { text: "Days" }
            Row {
              id: dayRow
              width: parent.width
              spacing: Style.space(4)
              Repeater {
                model: ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"]
                Rectangle {
                  id: dayChip
                  required property int index
                  required property string modelData
                  readonly property bool on: editor.days.indexOf(index) >= 0
                  width: (dayRow.width - 6 * dayRow.spacing) / 7
                  height: Style.space(26)
                  radius: Style.space(7)
                  color: on ? Util.alpha(view.accent, 0.2) : Util.alpha(view.ink, dayHover.hovered ? 0.08 : 0.03)
                  border.width: 1
                  border.color: on ? Util.alpha(view.accent, 0.55) : view.edge
                  Accessible.role: Accessible.CheckBox
                  Accessible.checked: on
                  Accessible.name: modelData
                  Behavior on color { ColorAnimation { duration: Style.duration(120) } }
                  Label2 {
                    anchors.centerIn: parent
                    text: dayChip.modelData
                    font.pixelSize: Style.font.bodySmall
                    font.weight: dayChip.on ? Font.DemiBold : Font.Normal
                    color: dayChip.on ? view.accent : view.muted
                  }
                  HoverHandler { id: dayHover; cursorShape: Qt.PointingHandCursor }
                  TapHandler {
                    onTapped: {
                      var next = editor.days.filter(function(n) { return n !== dayChip.index })
                      if (!dayChip.on) next.push(dayChip.index)
                      editor.days = next
                    }
                  }
                }
              }
            }
            Item { width: 1; height: Style.space(2) }
            Row {
              width: parent.width
              spacing: Style.space(8)
              readonly property real half: (width - arrow.width - 2 * spacing) / 2
              Column {
                width: parent.half
                spacing: Style.space(4)
                FieldLabel { text: "Starts" }
                Input { id: start; width: parent.width; text: editor.p.start || ""; inputMask: "99:99"; font.features: { "tnum": 1 } }
              }
              Label2 { id: arrow; text: "→"; color: view.muted; anchors.bottom: parent.bottom; height: Style.space(30) }
              Column {
                width: parent.half
                spacing: Style.space(4)
                FieldLabel { text: "Ends" }
                Input { id: end; width: parent.width; text: editor.p.end || ""; inputMask: "99:99"; font.features: { "tnum": 1 } }
              }
            }
          }
        }
        SettingRow {
          title: "Mute popups"
          PillToggle { id: popups; label: "Mute popups"; checked: !!editor.p.muteBanners; onToggled: function(v) { checked = v } }
        }
        SettingRow {
          title: "Mute sound"
          PillToggle { id: sound; label: "Mute sound"; checked: !!editor.p.muteSound; onToggled: function(v) { checked = v } }
        }
        SettingRow {
          title: "Priority"
          subtitle: "Higher wins when profiles overlap"
          Stepper { id: priority; from: -999; to: 999; value: editor.p.priority || 0; onMoved: function(v) { value = v } }
        }
        Item {
          width: parent.width
          height: appsCol.implicitHeight + Style.space(20)
          Hairline {}
          Column {
            id: appsCol
            x: view.inset
            y: Style.space(10)
            width: parent.width - 2 * view.inset
            spacing: Style.space(6)
            FieldLabel { text: "Allowed apps" }
            Rectangle {
              width: parent.width
              height: appFlow.implicitHeight + Style.space(10)
              radius: Style.space(7)
              color: view.fieldBg
              border.width: appInput.activeFocus ? 2 : 1
              border.color: appInput.activeFocus ? view.accent : view.edge
              Flow {
                id: appFlow
                x: Style.space(5)
                y: Style.space(5)
                width: parent.width - Style.space(10)
                spacing: Style.space(5)
                Repeater {
                  model: editor.apps
                  Rectangle {
                    id: appChip
                    required property string modelData
                    width: chipRow.implicitWidth + Style.space(14)
                    height: Style.space(22)
                    radius: Style.space(6)
                    color: Util.alpha(view.ink, 0.08)
                    border.width: 1
                    border.color: view.edge
                    Row {
                      id: chipRow
                      anchors.centerIn: parent
                      spacing: Style.space(6)
                      Label2 { text: appChip.modelData; font.pixelSize: Style.font.bodySmall; width: Math.min(implicitWidth, Style.space(160)) }
                      Label2 {
                        text: "✕"
                        color: view.muted
                        font.pixelSize: Style.font.caption
                        Accessible.role: Accessible.Button
                        Accessible.name: "Remove " + appChip.modelData
                        MouseArea { anchors.fill: parent; anchors.margins: -Style.space(4); cursorShape: Qt.PointingHandCursor; onClicked: editor.apps = editor.apps.filter(function(a) { return a !== appChip.modelData }) }
                      }
                    }
                  }
                }
                QQC.TextField {
                  id: appInput
                  width: Math.max(Style.space(90), Math.min(appFlow.width, implicitWidth))
                  height: Style.space(22)
                  padding: 0
                  leftPadding: Style.space(4)
                  background: null
                  placeholderText: "Add app…"
                  placeholderTextColor: Util.alpha(view.muted, 0.7)
                  color: view.ink
                  selectionColor: Util.alpha(view.accent, 0.4)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  verticalAlignment: TextInput.AlignVCenter
                  onAccepted: { editor.addApp(text); text = "" }
                  onTextEdited: if (text.indexOf(",") >= 0) { editor.addApp(text); text = "" }
                  Keys.onPressed: function(e) {
                    if (e.key === Qt.Key_Backspace && text.length === 0 && editor.apps.length > 0) {
                      editor.apps = editor.apps.slice(0, -1)
                      e.accepted = true
                    }
                  }
                }
              }
            }
          }
        }
        Item {
          width: parent.width
          height: profPagesCol.implicitHeight + Style.space(20)
          Hairline {}
          Column {
            id: profPagesCol
            x: view.inset
            y: Style.space(10)
            width: parent.width - 2 * view.inset
            spacing: Style.space(6)
            Item {
              width: parent.width
              height: Style.space(16)
              FieldLabel { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Workspaces to mute" }
              Caption {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: editor.pages.length === 0 ? "All workspaces" : (editor.pages.length + " selected")
                color: editor.pages.length > 0 ? view.accent : view.muted
              }
            }
            Row {
              id: profPageRow
              width: parent.width
              spacing: Style.space(5)
              Repeater {
                model: 6
                Rectangle {
                  id: pChip
                  required property int index
                  readonly property int pageNum: index + 1
                  readonly property bool on: editor.pages.indexOf(pageNum) >= 0
                  width: (profPageRow.width - 5 * profPageRow.spacing) / 6
                  height: Style.space(26)
                  radius: height / 2
                  color: on ? Util.alpha(view.danger, 0.16) : Util.alpha(view.ink, pHover.hovered ? 0.08 : 0.03)
                  border.width: 1
                  border.color: on ? Util.alpha(view.danger, 0.5) : view.edge
                  Label2 {
                    anchors.centerIn: parent
                    text: (pChip.on ? "• " : "") + "P" + pChip.pageNum
                    font.pixelSize: Style.font.bodySmall
                    font.weight: pChip.on ? Font.DemiBold : Font.Normal
                    color: pChip.on ? view.danger : view.muted
                  }
                  HoverHandler { id: pHover; cursorShape: Qt.PointingHandCursor }
                  TapHandler {
                    onTapped: {
                      var next = editor.pages.filter(function(n) { return n !== pChip.pageNum })
                      if (!pChip.on) next.push(pChip.pageNum)
                      editor.pages = next
                    }
                  }
                }
              }
            }
            Caption { width: parent.width; text: "Leave all unselected to apply this profile to every workspace." }
            Rectangle { width: parent.width; height: 1; color: view.hairline }
            FieldLabel { text: "Shortcut (optional)" }
            Input {
              id: profShortcutField
              width: parent.width
              placeholderText: "e.g. SUPER + ALT + 1"
              text: String(editor.p.shortcut || "")
              maximumLength: 64
            }
          }
        }
        Item {
          width: parent.width
          height: Style.space(48)
          Hairline {}
          Caption {
            anchors.left: parent.left
            anchors.leftMargin: view.inset
            anchors.right: editorButtons.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            text: editor.summary
          }
          Row {
            id: editorButtons
            anchors.right: parent.right
            anchors.rightMargin: view.inset
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)
            ChipButton { height: Style.space(28); minWidth: Style.space(70); text: "Cancel"; onClicked: view.draft = null }
            ChipButton { height: Style.space(28); minWidth: Style.space(96); kind: "primary"; text: "Save profile"; enabled: editor.valid; onClicked: editor.save() }
          }
        }
      }
    }
  }
}
