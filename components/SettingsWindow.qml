import QtQuick 6.11
import QtQuick.Controls as QQC
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "../lib/Policy.js" as Policy

// Standalone Omarchy-native Settings Window for kudos.notifications.
// 5 non-overlapping panes (General, Focus & Workspaces, Apps & Rules,
// Appearance, Shortcuts) with live previews, flat hairline rows, search,
// undo stack, Test Alert, and keyboard-first navigation.
FloatingWindow {
  id: win
  required property var service

  title: "Notifications — Settings"
  visible: true
  color: win.surface
  implicitWidth: 960
  implicitHeight: 740
  minimumSize: Qt.size(820, 600)

  onVisibleChanged: {
    if (!visible && service) service.closeSettings()
  }

  // ------------------------------------------------------------------ state
  readonly property var d: service ? service.design : Policy.normalizeDesign({})
  readonly property var general: service && service.policy && service.policy.general ? service.policy.general : ({})
  readonly property var ws: service && service.policy && service.policy.workspace ? service.policy.workspace : ({ showOnSwitcher: true, badgeStyle: "Dot", mutedPages: [], currentPageOnly: false })
  readonly property var shortcuts: service && service.policy && service.policy.shortcuts ? service.policy.shortcuts : ({ muteAll: "SUPER + ALT + M", muteWorkspace: "SUPER + ALT + W" })
  readonly property var profiles: service && service.policy && service.policy.profiles ? service.policy.profiles : []

  readonly property var paneList: [
    { id: "general",    group: 0, glyph: "\u{f0493}", title: "General",            subtitle: "Notification types, banners, display, and history retention" },
    { id: "focus",      group: 0, glyph: "\u{f0594}", title: "Focus & Workspaces", subtitle: "Automated quiet schedules, 6-page workspace muting, and profile hotkeys" },
    { id: "apps",       group: 0, glyph: "\u{f003b}", title: "Apps & Rules",       subtitle: "Per-app mute, stacking vs coalescing, allowlist, and agent handoff" },
    { id: "appearance", group: 1, glyph: "\u{f03d8}", title: "Appearance",         subtitle: "Theme surface, drawer chrome, motion style, and card geometry" },
    { id: "shortcuts",  group: 1, glyph: "\u{f030c}", title: "Shortcuts",          subtitle: "Global Hyprland keybindings and active profile hotkeys" }
  ]

  property string activePane: service ? service.settingsPane : "general"
  property var paneHistory: ["general"]
  property int historyIdx: 0
  property string searchQuery: ""
  property bool helpOpen: false
  property var draft: null
  property bool pickingColor: false

  Connections {
    target: win.service
    function onSettingsPaneChanged() {
      if (win.service && win.service.settingsPane && win.service.settingsPane !== win.activePane) {
        win.navigateTo(win.service.settingsPane)
      }
    }
  }

  function navigateTo(paneId) {
    var id = String(paneId || "general")
    if (id === activePane) return
    activePane = id
    var nextHist = paneHistory.slice(0, historyIdx + 1)
    nextHist.push(id)
    paneHistory = nextHist
    historyIdx = nextHist.length - 1
    contentFlick.contentY = 0
  }

  function goBack() {
    if (historyIdx <= 0) return
    historyIdx = historyIdx - 1
    activePane = paneHistory[historyIdx]
    contentFlick.contentY = 0
  }

  function goForward() {
    if (historyIdx >= paneHistory.length - 1) return
    historyIdx = historyIdx + 1
    activePane = paneHistory[historyIdx]
    contentFlick.contentY = 0
  }

  readonly property var currentPaneMeta: {
    for (var i = 0; i < paneList.length; i++) {
      if (paneList[i].id === activePane) return paneList[i]
    }
    return paneList[0]
  }

  function matchesSearch(text) {
    var q = String(searchQuery || "").trim().toLowerCase()
    if (!q) return true
    return String(text || "").toLowerCase().indexOf(q) >= 0
  }

  // ------------------------------------------------------------------ tokens
  readonly property color surface: service ? service.surface : Commons.Color.popups.background
  readonly property color ink: service ? service.ink : Commons.Color.popups.text
  readonly property color muted: service ? service.mutedInk : Util.alpha(ink, 0.7)
  readonly property color dim: Util.alpha(ink, 0.42)
  readonly property color accent: service ? service.accentInk : Commons.Color.accent
  readonly property color danger: service ? service.dangerInk : Commons.Color.urgent
  readonly property color onAccent: service ? service.onAccent : Commons.Color.background
  readonly property bool lightSurface: Policy.luminance(surface) > 0.179

  readonly property color sidebarBg: lightSurface ? Qt.darker(surface, 1.04) : Qt.darker(surface, 1.16)
  readonly property color topbarBg: lightSurface ? Qt.darker(surface, 1.02) : Qt.darker(surface, 1.08)
  readonly property color stageBg: lightSurface ? Qt.darker(surface, 1.06) : Qt.darker(surface, 1.24)
  readonly property color cardBg: d.mode === "Custom" && service ? service.cardSurface : Qt.tint(surface, Util.alpha(ink, 0.04))
  readonly property color ctrlBg: Qt.tint(surface, Util.alpha(ink, 0.06))
  readonly property color activeNavBg: Qt.tint(surface, Util.alpha(accent, 0.14))
  readonly property color activeNavBorder: Util.alpha(accent, 0.48)
  readonly property color hairline: Util.alpha(ink, 0.09)
  readonly property color edge: Util.alpha(ink, 0.14)
  readonly property color knobColor: lightSurface ? surface : ink

  function motion(ms) { return service && typeof service.motion === "function" ? service.motion(ms) : ms }
  function parseTimeMinutes(hhmm) {
    var m = /^(\d{1,2}):(\d{2})$/.exec(String(hhmm || "").trim())
    if (!m) return 0
    return Math.max(0, Math.min(1439, Number(m[1]) * 60 + Number(m[2])))
  }
  function generalField(key, value) {
    var patch = {}
    patch[key] = value
    if (service) service.put("general", patch)
  }
  function designField(key, value) {
    var patch = {}
    patch[key] = value
    if (service) service.put("design", patch)
  }
  function setColor(key, hex) {
    var patch = {}
    patch[key] = hex
    if (key === "hex") patch.border = "Custom"
    if (service) service.put("design", patch)
  }
  function newDraft() {
    return {
      id: "profile-" + Date.now(),
      name: "",
      days: [1, 2, 3, 4, 5],
      start: "09:00",
      end: "12:00",
      priority: 15,
      enabled: true,
      muteBanners: true,
      muteSound: true,
      allowApps: [],
      mutedPages: [],
      shortcut: ""
    }
  }
  function editProfile(p) {
    draft = {
      id: String(p.id || ("profile-" + Date.now())),
      name: String(p.name || ""),
      days: (p.days && p.days.length !== undefined) ? Array.from(p.days) : [1, 2, 3, 4, 5],
      start: String(p.start || "09:00"),
      end: String(p.end || "12:00"),
      priority: Number(p.priority || 10),
      enabled: !!p.enabled,
      muteBanners: p.muteBanners !== false,
      muteSound: p.muteSound !== false,
      allowApps: (p.allowApps && p.allowApps.length !== undefined) ? Array.from(p.allowApps) : [],
      mutedPages: (p.mutedPages && p.mutedPages.length !== undefined) ? Array.from(p.mutedPages) : [],
      shortcut: String(p.shortcut || "")
    }
  }

  // Screen eyedropper via hyprpicker
  Process {
    id: picker
    property string target: ""
    command: ["/usr/bin/hyprpicker", "-f", "hex"]
    stdout: StdioCollector {
      onStreamFinished: {
        var hex = text.trim()
        if (Policy.hexRgb(hex)) win.setColor(picker.target, hex)
      }
    }
    onExited: win.pickingColor = false
  }
  function pickScreenColor(targetKey) {
    if (picker.running) return
    picker.target = targetKey
    win.pickingColor = true
    picker.running = true
  }

  // ------------------------------------------------------------------ reusable controls
  component Kicker: Text {
    textFormat: Text.PlainText
    color: win.muted
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    font.weight: Font.DemiBold
    font.letterSpacing: 1.1
    topPadding: Style.space(18)
    bottomPadding: Style.space(8)
  }

  component RectSwitch: Rectangle {
    id: sw
    property bool checked: false
    property bool interactive: true
    signal toggled(bool value)
    width: Style.space(38)
    height: Style.space(20)
    radius: Style.space(5)
    color: checked ? win.accent : Util.alpha(win.ink, 0.14)
    border.width: 1
    border.color: checked ? win.accent : Util.alpha(win.ink, 0.22)
    opacity: interactive ? 1 : 0.45
    Behavior on color { ColorAnimation { duration: win.motion(120) } }
    Rectangle {
      width: Style.space(14)
      height: Style.space(14)
      radius: Style.space(3)
      y: Style.space(3)
      x: sw.checked ? sw.width - width - Style.space(3) : Style.space(3)
      color: sw.checked ? win.onAccent : win.knobColor
      Behavior on x { NumberAnimation { duration: win.motion(140); easing.type: Easing.OutCubic } }
    }
    MouseArea {
      anchors.fill: parent
      enabled: sw.interactive
      cursorShape: Qt.PointingHandCursor
      onClicked: sw.toggled(!sw.checked)
    }
  }

  component SegControl: Rectangle {
    id: seg
    property var options: []
    property string current: ""
    property bool interactive: true
    signal picked(string value)
    height: Style.space(28)
    width: segRow.implicitWidth + Style.space(4)
    radius: Style.space(6)
    color: win.stageBg
    border.width: 1
    border.color: win.edge
    opacity: interactive ? 1 : 0.45
    Row {
      id: segRow
      x: Style.space(2)
      y: Style.space(2)
      height: parent.height - Style.space(4)
      spacing: Style.space(2)
      Repeater {
        model: seg.options
        delegate: Rectangle {
          required property var modelData
          readonly property bool isSel: String(modelData) === String(seg.current)
          height: parent.height
          width: Math.max(Style.space(54), optTxt.implicitWidth + Style.space(18))
          radius: Style.space(4)
          color: isSel ? win.activeNavBg : (optArea.containsMouse ? Util.alpha(win.ink, 0.06) : "transparent")
          border.width: isSel ? 1 : 0
          border.color: win.activeNavBorder
          Text {
            id: optTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: String(modelData)
            color: isSel ? win.accent : win.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.weight: isSel ? Font.DemiBold : Font.Normal
          }
          MouseArea {
            id: optArea
            anchors.fill: parent
            enabled: seg.interactive
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: seg.picked(String(modelData))
          }
        }
      }
    }
  }

  component ActionBtn: Rectangle {
    id: ab
    property string label: ""
    property string glyph: ""
    property bool primary: false
    property bool accentTone: false
    property bool dangerTone: false
    property bool interactive: true
    signal clicked()
    height: Style.space(28)
    width: Math.max(Style.space(28), abRow.implicitWidth + Style.space(18))
    radius: Style.space(5)
    opacity: interactive ? 1 : 0.42
    color: primary ? win.accent
      : accentTone ? win.activeNavBg
      : dangerTone ? Util.alpha(win.danger, 0.15)
      : (abArea.containsMouse ? Util.alpha(win.ink, 0.11) : win.ctrlBg)
    border.width: 1
    border.color: primary ? win.accent
      : accentTone ? win.activeNavBorder
      : dangerTone ? Util.alpha(win.danger, 0.5)
      : win.edge
    Row {
      id: abRow
      anchors.centerIn: parent
      spacing: Style.space(5)
      Text {
        visible: ab.glyph.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: ab.glyph
        color: ab.primary ? win.onAccent : ab.accentTone ? win.accent : ab.dangerTone ? win.danger : win.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        visible: ab.label.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: ab.label
        color: ab.primary ? win.onAccent : ab.accentTone ? win.accent : ab.dangerTone ? win.danger : win.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.weight: ab.primary || ab.accentTone ? Font.DemiBold : Font.Medium
      }
    }
    MouseArea {
      id: abArea
      anchors.fill: parent
      enabled: ab.interactive
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: ab.clicked()
    }
  }

  component FlatRow: Item {
    id: fr
    property string title: ""
    property string subtitle: ""
    property bool topRule: true
    property bool dimmed: false
    default property alias control: ctrlSlot.data
    width: parent ? parent.width : 0
    height: Math.max(Style.space(54), Math.max(textCol.implicitHeight, ctrlSlot.implicitHeight) + Style.space(18))
    visible: win.matchesSearch(title + " " + subtitle)
    Rectangle {
      visible: fr.topRule
      anchors.top: parent.top
      width: parent.width
      height: 1
      color: win.hairline
    }
    Column {
      id: textCol
      anchors.left: parent.left
      anchors.right: ctrlSlot.left
      anchors.rightMargin: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: fr.title
        color: fr.dimmed ? win.muted : win.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.weight: Font.Medium
        elide: Text.ElideRight
      }
      Text {
        visible: fr.subtitle.length > 0
        width: parent.width
        textFormat: Text.PlainText
        text: fr.subtitle
        color: fr.dimmed ? win.dim : win.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }
    Item {
      id: ctrlSlot
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      implicitWidth: childrenRect.width
      implicitHeight: childrenRect.height
      width: implicitWidth
      height: implicitHeight
    }
  }

  component StepperBox: Rectangle {
    id: sb
    property int value: 0
    property int minVal: 0
    property int maxVal: 100
    property int step: 1
    property string suffix: ""
    signal changed(int nextVal)
    height: Style.space(28)
    width: Style.space(104)
    radius: Style.space(5)
    color: win.ctrlBg
    border.width: 1
    border.color: win.edge
    Row {
      anchors.fill: parent
      Rectangle {
        width: Style.space(28); height: parent.height; color: "transparent"
        Text { anchors.centerIn: parent; text: "−"; color: sb.value > sb.minVal ? win.ink : win.dim; font.family: Style.font.family; font.pixelSize: Style.font.body }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (sb.value > sb.minVal) sb.changed(Math.max(sb.minVal, sb.value - sb.step)) }
      }
      Text {
        width: sb.width - Style.space(56); height: parent.height
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: String(sb.value) + sb.suffix
        color: win.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.DemiBold
      }
      Rectangle {
        width: Style.space(28); height: parent.height; color: "transparent"
        Text { anchors.centerIn: parent; text: "+"; color: sb.value < sb.maxVal ? win.ink : win.dim; font.family: Style.font.family; font.pixelSize: Style.font.body }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (sb.value < sb.maxVal) sb.changed(Math.min(sb.maxVal, sb.value + sb.step)) }
      }
    }
  }

  // ------------------------------------------------------------------ window body
  FocusScope {
    id: focusScope
    anchors.fill: parent
    focus: true

    Keys.onPressed: function(event) {
      var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
      if (ctrl && event.key >= Qt.Key_1 && event.key <= Qt.Key_5) {
        var idx = event.key - Qt.Key_1
        if (idx >= 0 && idx < win.paneList.length) {
          win.navigateTo(win.paneList[idx].id)
          event.accepted = true
          return
        }
      }
      if (ctrl && event.key === Qt.Key_Z) {
        if (win.service && win.service.canUndoPolicy) {
          win.service.undoPolicy()
          event.accepted = true
        }
        return
      }
      if (event.text === "/" && !searchField.activeFocus) {
        searchField.forceActiveFocus()
        event.accepted = true
        return
      }
      if (event.key === Qt.Key_Escape) {
        if (win.helpOpen) { win.helpOpen = false; event.accepted = true; return }
        if (win.searchQuery.length > 0) { win.searchQuery = ""; searchField.text = ""; event.accepted = true; return }
        if (win.draft !== null) { win.draft = null; event.accepted = true; return }
        if (win.service) win.service.closeSettings()
        event.accepted = true
      }
    }

    // Outer frame border
    Rectangle {
      anchors.fill: parent
      color: win.surface
      border.width: 1
      border.color: win.edge

      // ============================================================== LEFT SIDEBAR
      Rectangle {
        id: sidebar
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Style.space(216)
        color: win.sidebarBg

        // Search input
        Rectangle {
          id: searchBox
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(12)
          height: Style.space(32)
          radius: Style.space(5)
          color: win.stageBg
          border.width: 1
          border.color: searchField.activeFocus ? win.activeNavBorder : win.edge

          Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{f0349}"
            color: win.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          TextInput {
            id: searchField
            anchors.left: parent.left
            anchors.leftMargin: Style.space(28)
            anchors.right: kbdHint.left
            anchors.rightMargin: Style.space(6)
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            verticalAlignment: TextInput.AlignVCenter
            color: win.ink
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            onTextChanged: win.searchQuery = text
            Text {
              anchors.fill: parent
              verticalAlignment: TextInput.AlignVCenter
              visible: searchField.text.length === 0
              textFormat: Text.PlainText
              text: "Search"
              color: win.dim
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
          Rectangle {
            id: kbdHint
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(18)
            height: Style.space(20)
            radius: Style.space(3)
            color: win.cardBg
            border.width: 1
            border.color: win.edge
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: searchField.text.length > 0 ? "×" : "/"
              color: win.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (searchField.text.length > 0) { searchField.text = ""; win.searchQuery = "" }
                else searchField.forceActiveFocus()
              }
            }
          }
        }

        // Navigation items (5 panes, 2 groups)
        Column {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: searchBox.bottom
          anchors.topMargin: Style.space(12)
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          spacing: Style.space(4)

          Repeater {
            model: win.paneList
            delegate: Column {
              required property var modelData
              required property int index
              width: parent.width
              spacing: Style.space(4)

              // Group divider before Appearance (group 1)
              Item {
                visible: index === 3
                width: parent.width
                height: Style.space(14)
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width
                  height: 1
                  color: win.hairline
                }
              }

              Rectangle {
                id: navBtn
                readonly property bool isActive: win.activePane === modelData.id
                width: parent.width
                height: Style.space(34)
                radius: Style.space(6)
                color: navBtn.isActive ? win.activeNavBg : (navArea.containsMouse ? Util.alpha(win.ink, 0.05) : "transparent")
                border.width: navBtn.isActive ? 1 : 0
                border.color: win.activeNavBorder

                Row {
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(10)
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(9)
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: modelData.glyph
                    color: navBtn.isActive ? win.accent : win.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                  }
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: modelData.title
                    color: navBtn.isActive ? win.ink : win.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.weight: navBtn.isActive ? Font.DemiBold : Font.Normal
                    elide: Text.ElideRight
                  }
                }
                MouseArea {
                  id: navArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: win.navigateTo(modelData.id)
                }
              }
            }
          }
        }

        // Footer
        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: Style.space(42)
          color: "transparent"
          Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: win.hairline }
          Row {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(14)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(8)
            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(7); height: width; radius: width / 2
              color: "#9ece6a"
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "Notifications 1.4"
              color: win.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }
      }

      // Sidebar right divider
      Rectangle {
        id: sbDivider
        anchors.left: sidebar.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 1
        color: win.hairline
      }

      // ============================================================== TOP CHROME BAR
      Rectangle {
        id: topbar
        anchors.left: sbDivider.right
        anchors.right: parent.right
        anchors.top: parent.top
        height: Style.space(46)
        color: win.topbarBg

        Row {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: "‹"
            color: win.historyIdx > 0 ? win.ink : win.dim
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.goBack() }
          }
          Text {
            textFormat: Text.PlainText
            text: "›"
            color: win.historyIdx < win.paneHistory.length - 1 ? win.ink : win.dim
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.goForward() }
          }
          Item { width: Style.space(6); height: 1 }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: win.currentPaneMeta.title
            color: win.ink
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.weight: Font.DemiBold
          }
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          ActionBtn {
            glyph: "\u{f054c}"
            label: "Undo"
            interactive: !!(win.service && win.service.canUndoPolicy)
            onClicked: if (win.service) win.service.undoPolicy()
          }
          ActionBtn {
            label: "Test Alert"
            accentTone: true
            onClicked: if (win.service) win.service.sendTestAlert()
          }
          ActionBtn {
            label: "?"
            accentTone: win.helpOpen
            onClicked: win.helpOpen = !win.helpOpen
          }
        }

        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: win.hairline }
      }

      // ============================================================== MAIN SCROLLABLE PANE
      Flickable {
        id: contentFlick
        anchors.left: sbDivider.right
        anchors.right: parent.right
        anchors.top: topbar.bottom
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: mainCol.implicitHeight + Style.space(48)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

        Column {
          id: mainCol
          x: Style.space(28)
          y: Style.space(22)
          width: contentFlick.width - Style.space(56)
          spacing: Style.space(2)

          // Pane header
          Row {
            width: parent.width
            spacing: Style.space(12)
            bottomPadding: Style.space(16)
            Text {
              anchors.top: parent.top
              anchors.topMargin: Style.space(2)
              textFormat: Text.PlainText
              text: win.currentPaneMeta.glyph
              color: win.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.title
            }
            Column {
              spacing: Style.space(3)
              Text {
                textFormat: Text.PlainText
                text: win.currentPaneMeta.title
                color: win.ink
                font.family: Style.font.family
                font.pixelSize: Style.font.title
                font.weight: Font.Bold
              }
              Text {
                textFormat: Text.PlainText
                text: win.currentPaneMeta.subtitle
                color: win.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }

          // ========================================================== PANE 0: GENERAL
          Column {
            visible: win.activePane === "general"
            width: parent.width

            // Live Bar Preview stage
            Rectangle {
              width: parent.width
              height: Style.space(86)
              radius: Style.space(6)
              color: win.stageBg
              border.width: 1
              border.color: win.edge

              Text {
                x: Style.space(14); y: Style.space(10)
                textFormat: Text.PlainText
                text: "LIVE BAR PREVIEW"
                color: win.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.weight: Font.DemiBold
                font.letterSpacing: 1.0
              }
              Text {
                anchors.right: parent.right; anchors.rightMargin: Style.space(14); y: Style.space(10)
                textFormat: Text.PlainText
                text: "Ctrl+1..5 switches panes"
                color: win.dim
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }

              Rectangle {
                x: Style.space(14); y: Style.space(34)
                width: parent.width - Style.space(28)
                height: Style.space(36)
                radius: Style.space(5)
                color: Qt.darker(win.stageBg, 1.18)
                border.width: 1
                border.color: win.hairline

                Row {
                  anchors.left: parent.left; anchors.leftMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(5)
                  Repeater {
                    model: [1, 2, 3, 4, 5, 6]
                    delegate: Rectangle {
                      required property int modelData
                      readonly property bool isCur: modelData === 1
                      readonly property bool hasUnread: modelData === 2 && win.ws.showOnSwitcher !== false
                      readonly property bool isMuted: win.ws.mutedPages && win.ws.mutedPages.indexOf(modelData) >= 0
                      readonly property string style: String(win.ws.badgeStyle || "Dot")
                      height: Style.space(22)
                      width: (hasUnread && style === "Count") ? Style.space(38) : Style.space(26)
                      radius: Style.space(4)
                      color: isCur ? win.activeNavBg
                        : (hasUnread && style === "Glow") ? Util.alpha(win.accent, 0.24)
                        : hasUnread ? Util.alpha(win.ink, 0.06) : "transparent"
                      border.width: isCur || (hasUnread && (style === "Ring" || style === "Count")) ? 1 : 0
                      border.color: isCur ? win.activeNavBorder : win.accent

                      Row {
                        anchors.centerIn: parent
                        spacing: Style.space(4)
                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: String(modelData)
                          color: isCur ? win.accent : isMuted ? win.dim : win.ink
                          font.family: Style.font.family
                          font.pixelSize: Style.font.caption
                          font.weight: isCur ? Font.Bold : Font.Normal
                        }
                        Rectangle {
                          visible: hasUnread && style === "Count"
                          anchors.verticalCenter: parent.verticalCenter
                          width: Style.space(14); height: Style.space(14); radius: Style.space(7)
                          color: win.accent
                          Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText; text: "3"; color: win.onAccent
                            font.family: Style.font.family; font.pixelSize: Style.font.caption - 1; font.weight: Font.Bold
                          }
                        }
                      }
                      Rectangle {
                        visible: hasUnread && style === "Dot"
                        anchors.top: parent.top; anchors.right: parent.right; anchors.margins: Style.space(2)
                        width: Style.space(5); height: width; radius: width / 2
                        color: win.accent
                      }
                      Rectangle {
                        visible: isMuted
                        anchors.top: parent.top; anchors.right: parent.right; anchors.margins: Style.space(2)
                        width: Style.space(5); height: width; radius: width / 2
                        color: "#e0af68"
                      }
                    }
                  }
                }

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: Qt.formatDateTime(new Date(), "ddd d MMM  HH:mm")
                  color: win.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }

                Rectangle {
                  anchors.right: parent.right; anchors.rightMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  height: Style.space(24); width: Style.space(54); radius: Style.space(5)
                  color: win.activeNavBg
                  border.width: 1; border.color: win.activeNavBorder
                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "\u{f009a}  " + (win.service ? win.service.unreadCount : 0)
                    color: win.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.weight: Font.DemiBold
                  }
                }
              }
            }

            Kicker { text: "NOTIFICATION TYPES" }
            FlatRow {
              topRule: false
              title: "Show popups"
              subtitle: "Display live toast banners on screen (off keeps alerts in drawer only)"
              RectSwitch { checked: win.general.popupsEnabled !== false; onToggled: function(v) { win.generalField("popupsEnabled", v) } }
            }
            FlatRow {
              title: "Play sound"
              subtitle: "Play a subtle chime when new notifications arrive"
              RectSwitch { checked: win.general.soundEnabled !== false; onToggled: function(v) { win.generalField("soundEnabled", v) } }
            }
            FlatRow {
              title: "Show workspace badges"
              subtitle: "Display unread indicators on P1–P6 in the top bar switcher"
              RectSwitch { checked: win.ws.showOnSwitcher !== false; onToggled: function(v) { if (win.service) win.service.setShowOnSwitcher(v) } }
            }
            FlatRow {
              title: "Workspace badge style"
              subtitle: "Indicator style rendered on workspaces with unread alerts"
              dimmed: win.ws.showOnSwitcher === false
              SegControl {
                options: ["Dot", "Count", "Glow", "Ring"]
                current: String(win.ws.badgeStyle || "Dot")
                interactive: win.ws.showOnSwitcher !== false
                onPicked: function(v) { if (win.service) win.service.setWorkspaceBadgeStyle(v) }
              }
            }

            Kicker { text: "BANNERS & INTERACTION" }
            FlatRow {
              topRule: false
              title: "Banner duration"
              subtitle: "Seconds before a popup tucks into the drawer"
              StepperBox {
                value: Math.round(Policy.clampBannerDuration(win.general.bannerDurationMs !== undefined ? win.general.bannerDurationMs : 7000) / 1000)
                minVal: 2; maxVal: 60; step: 1; suffix: " s"
                onChanged: function(v) { win.generalField("bannerDurationMs", v * 1000) }
              }
            }
            FlatRow {
              title: "Keep banners until acted"
              subtitle: "Hold popups on screen until dismissed or answered"
              RectSwitch { checked: !!win.general.keepBannersUntilActed; onToggled: function(v) { win.generalField("keepBannersUntilActed", v) } }
            }
            FlatRow {
              title: "Click notification to copy"
              subtitle: "Copy notification text on click instead of focusing the source app"
              RectSwitch { checked: !!win.general.clickToCopy; onToggled: function(v) { win.generalField("clickToCopy", v) } }
            }
            FlatRow {
              title: "Show notification body"
              subtitle: "Show message preview lines on cards and banners"
              RectSwitch { checked: win.general.showBody !== false; onToggled: function(v) { win.generalField("showBody", v) } }
            }
            FlatRow {
              title: "Rich media thumbnails"
              subtitle: "Show inline previews for screenshots and album art"
              RectSwitch { checked: win.general.showMediaThumbnails !== false; onToggled: function(v) { win.generalField("showMediaThumbnails", v) } }
            }

            Kicker { text: "HISTORY & RETENTION" }
            FlatRow {
              topRule: false
              title: "Bar badge"
              subtitle: "How unread notifications are indicated on the bell widget"
              SegControl {
                options: ["Count", "Dot", "Highlight", "None"]
                current: String(win.general.badge || "Count")
                onPicked: function(v) { win.generalField("badge", v) }
              }
            }
            FlatRow {
              title: "Keep history"
              subtitle: "Days to retain archived notifications in the drawer"
              StepperBox {
                value: Number(win.general.keepDays !== undefined ? win.general.keepDays : 14)
                minVal: 1; maxVal: 90; step: 1; suffix: " d"
                onChanged: function(v) { win.generalField("keepDays", v) }
              }
            }
            FlatRow {
              title: "Max stored items"
              subtitle: "Maximum notifications retained in history"
              StepperBox {
                value: Number(win.general.maxItems !== undefined ? win.general.maxItems : 400)
                minVal: 50; maxVal: 1000; step: 50; suffix: ""
                onChanged: function(v) { win.generalField("maxItems", v) }
              }
            }
            FlatRow {
              title: "Default snooze"
              subtitle: "Minutes used by the one-click Snooze action on cards"
              StepperBox {
                value: Policy.clampSnoozeMinutes(win.general.defaultSnoozeMinutes)
                minVal: 5; maxVal: 120; step: 5; suffix: " m"
                onChanged: function(v) { win.generalField("defaultSnoozeMinutes", v) }
              }
            }
          }

          // ========================================================== PANE 1: FOCUS & WORKSPACES
          Column {
            visible: win.activePane === "focus"
            width: parent.width

            // 24-hour Schedule Timeline Stage
            Rectangle {
              width: parent.width
              height: Style.space(98)
              radius: Style.space(6)
              color: win.stageBg
              border.width: 1
              border.color: win.edge

              Text {
                x: Style.space(14); y: Style.space(11)
                textFormat: Text.PlainText
                text: "24-HOUR SCHEDULE COVERAGE"
                color: win.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.weight: Font.DemiBold
                font.letterSpacing: 1.0
              }
              ActionBtn {
                anchors.right: parent.right; anchors.rightMargin: Style.space(12); y: Style.space(7)
                label: "+ New Profile"
                primary: true
                onClicked: win.draft = win.newDraft()
              }

              // Timeline bar
              Item {
                id: timelineTrack
                x: Style.space(14); y: Style.space(42)
                width: parent.width - Style.space(28)
                height: Style.space(22)
                Rectangle {
                  anchors.fill: parent
                  radius: Style.space(4)
                  color: win.cardBg
                  border.width: 1; border.color: win.edge
                }
                Repeater {
                  model: win.profiles
                  delegate: Item {
                    required property var modelData
                    required property int index
                    anchors.fill: parent
                    readonly property int startM: win.parseTimeMinutes(modelData.start)
                    readonly property int endM: win.parseTimeMinutes(modelData.end)
                    readonly property bool overnight: endM <= startM
                    readonly property color tone: index % 2 === 0 ? "#bb9af7" : win.accent
                    // First segment
                    Rectangle {
                      x: parent.width * (Math.max(0, startM) / 1440.0)
                      y: 2; height: parent.height - 4
                      width: Math.max(4, parent.width * ((overnight ? (1440 - startM) : (endM - startM)) / 1440.0))
                      radius: Style.space(3)
                      color: Util.alpha(tone, modelData.enabled ? 0.28 : 0.12)
                      border.width: 1; border.color: Util.alpha(tone, modelData.enabled ? 0.85 : 0.35)
                      Text {
                        visible: parent.width > Style.space(44)
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: String(modelData.name || "Profile")
                        color: tone
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                      }
                    }
                    // Wrapped morning segment for overnight profiles
                    Rectangle {
                      visible: overnight && endM > 0
                      x: 2; y: 2; height: parent.height - 4
                      width: Math.max(4, parent.width * (endM / 1440.0) - 2)
                      radius: Style.space(3)
                      color: Util.alpha(tone, modelData.enabled ? 0.28 : 0.12)
                      border.width: 1; border.color: Util.alpha(tone, modelData.enabled ? 0.85 : 0.35)
                      Text {
                        visible: parent.width > Style.space(44)
                        anchors.left: parent.left; anchors.leftMargin: Style.space(6)
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: String(modelData.name || "Profile")
                        color: tone
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.DemiBold
                      }
                    }
                  }
                }
                // Current time needle
                Rectangle {
                  readonly property real frac: {
                    var dt = new Date()
                    return (dt.getHours() * 60 + dt.getMinutes()) / 1440.0
                  }
                  x: Math.round(parent.width * frac)
                  y: -3; width: 2; height: parent.height + 6
                  color: "#9ece6a"
                }
              }

              // Hour ticks
              Item {
                x: Style.space(14); y: Style.space(70)
                width: parent.width - Style.space(28); height: Style.space(16)
                Text { x: 0; text: "00:00"; color: win.dim; font.family: Style.font.family; font.pixelSize: Style.font.caption - 1 }
                Text { x: parent.width * 0.25 - width / 2; text: "06:00"; color: win.dim; font.family: Style.font.family; font.pixelSize: Style.font.caption - 1 }
                Text { x: parent.width * 0.50 - width / 2; text: "12:00"; color: win.dim; font.family: Style.font.family; font.pixelSize: Style.font.caption - 1 }
                Text { x: parent.width * 0.75 - width / 2; text: "18:00"; color: win.dim; font.family: Style.font.family; font.pixelSize: Style.font.caption - 1 }
                Text { anchors.right: parent.right; text: "24:00"; color: win.dim; font.family: Style.font.family; font.pixelSize: Style.font.caption - 1 }
              }
            }

            Kicker { text: "WORKSPACES (P1–P6)" }
            FlatRow {
              topRule: false
              title: "Scope drawer to current page"
              subtitle: "Show only notifications from the active workspace page"
              RectSwitch { checked: !!win.ws.currentPageOnly; onToggled: function(v) { if (win.service) win.service.setCurrentPageOnly(v) } }
            }
            FlatRow {
              title: "Mute workspaces"
              subtitle: "Silence popups and sound for specific desktop pages"
              Row {
                spacing: Style.space(5)
                Repeater {
                  model: [1, 2, 3, 4, 5, 6]
                  delegate: Rectangle {
                    required property int modelData
                    readonly property bool isMuted: win.ws.mutedPages && win.ws.mutedPages.indexOf(modelData) >= 0
                    width: Style.space(36); height: Style.space(26); radius: Style.space(5)
                    color: isMuted ? Util.alpha(win.danger, 0.18) : win.ctrlBg
                    border.width: 1
                    border.color: isMuted ? win.danger : win.edge
                    Text {
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "P" + modelData
                      color: isMuted ? win.danger : win.ink
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      font.weight: isMuted ? Font.Bold : Font.Medium
                    }
                    MouseArea {
                      anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                      onClicked: if (win.service) win.service.toggleMutedPage(modelData)
                    }
                  }
                }
              }
            }

            Kicker { text: "SCHEDULED PROFILES" }
            Repeater {
              model: win.profiles
              delegate: Rectangle {
                required property var modelData
                required property int index
                readonly property bool isEditing: !!(win.draft && String(win.draft.id) === String(modelData.id))
                width: parent.width
                height: Style.space(54)
                radius: Style.space(6)
                color: isEditing ? win.activeNavBg : "transparent"
                border.width: isEditing ? 1 : 0
                border.color: win.activeNavBorder

                Rectangle {
                  visible: index > 0 && !isEditing
                  anchors.top: parent.top; width: parent.width; height: 1; color: win.hairline
                }

                Rectangle {
                  x: Style.space(8); anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(9); height: width; radius: width / 2
                  color: index % 2 === 0 ? "#bb9af7" : win.accent
                }

                Column {
                  anchors.left: parent.left; anchors.leftMargin: Style.space(26)
                  anchors.right: profCtrls.left; anchors.rightMargin: Style.space(12)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)
                  Text {
                    textFormat: Text.PlainText
                    text: String(modelData.name || "Untitled")
                    color: win.ink
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.weight: Font.DemiBold
                  }
                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: {
                      var pages = (modelData.mutedPages && modelData.mutedPages.length > 0)
                        ? ("Workspaces " + Array.from(modelData.mutedPages).map(function(p) { return "P" + p }).join(", "))
                        : "All workspaces"
                      return String(modelData.start || "00:00") + " – " + String(modelData.end || "00:00") + "  ·  " + pages
                    }
                    color: win.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                }

                Row {
                  id: profCtrls
                  anchors.right: parent.right; anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(8)

                  Rectangle {
                    visible: String(modelData.shortcut || "").length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    height: Style.space(24)
                    width: scTxt.implicitWidth + Style.space(14)
                    radius: Style.space(4)
                    color: win.stageBg
                    border.width: 1; border.color: isEditing ? win.activeNavBorder : win.edge
                    Text {
                      id: scTxt
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: String(modelData.shortcut || "")
                      color: isEditing ? win.accent : win.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                    }
                  }
                  ActionBtn {
                    anchors.verticalCenter: parent.verticalCenter
                    label: isEditing ? "Editing" : "Edit"
                    primary: isEditing
                    onClicked: if (isEditing) win.draft = null; else win.editProfile(modelData)
                  }
                  RectSwitch {
                    anchors.verticalCenter: parent.verticalCenter
                    checked: !!modelData.enabled
                    onToggled: if (win.service) win.service.toggleProfile(String(modelData.id))
                  }
                }
              }
            }

            // Inline 2-column Profile Editor
            Rectangle {
              visible: win.draft !== null
              width: parent.width
              height: edInner.implicitHeight + Style.space(28)
              radius: Style.space(6)
              color: win.cardBg
              border.width: 1
              border.color: win.activeNavBorder

              Column {
                id: edInner
                x: Style.space(16); y: Style.space(14)
                width: parent.width - Style.space(32)
                spacing: Style.space(14)

                Row {
                  width: parent.width
                  spacing: Style.space(20)
                  readonly property real colW: (width - Style.space(20)) / 2

                  // Left column
                  Column {
                    width: parent.colW
                    spacing: Style.space(10)

                    Column {
                      width: parent.width; spacing: Style.space(4)
                      Text { text: "Name"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                      Rectangle {
                        width: parent.width; height: Style.space(30); radius: Style.space(5)
                        color: win.stageBg; border.width: 1; border.color: win.edge
                        TextInput {
                          anchors.fill: parent; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10)
                          verticalAlignment: TextInput.AlignVCenter
                          color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
                          text: win.draft ? String(win.draft.name || "") : ""
                          onTextChanged: if (win.draft) win.draft.name = text
                        }
                      }
                    }

                    Column {
                      width: parent.width; spacing: Style.space(4)
                      Text { text: "Active days"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                      Row {
                        width: parent.width; spacing: Style.space(4)
                        Repeater {
                          model: ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
                          delegate: Rectangle {
                            required property string modelData
                            required property int index
                            readonly property bool on: !!(win.draft && win.draft.days && win.draft.days.indexOf(index) >= 0)
                            width: (parent.width - Style.space(24)) / 7
                            height: Style.space(26); radius: Style.space(5)
                            color: on ? win.activeNavBg : win.stageBg
                            border.width: 1; border.color: on ? win.activeNavBorder : win.edge
                            Text {
                              anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData
                              color: on ? win.accent : win.muted
                              font.family: Style.font.family; font.pixelSize: Style.font.caption; font.weight: on ? Font.DemiBold : Font.Normal
                            }
                            MouseArea {
                              anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                              onClicked: {
                                if (!win.draft) return
                                var d2 = Object.assign({}, win.draft)
                                var arr = Array.from(d2.days || [])
                                var pos = arr.indexOf(index)
                                if (pos >= 0) arr.splice(pos, 1); else arr.push(index)
                                arr.sort()
                                d2.days = arr
                                win.draft = d2
                              }
                            }
                          }
                        }
                      }
                    }

                    Row {
                      width: parent.width; spacing: Style.space(8)
                      Column {
                        width: (parent.width - Style.space(24)) / 2; spacing: Style.space(4)
                        Text { text: "Starts"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                        Rectangle {
                          width: parent.width; height: Style.space(30); radius: Style.space(5)
                          color: win.stageBg; border.width: 1; border.color: win.edge
                          TextInput {
                            anchors.fill: parent; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10)
                            verticalAlignment: TextInput.AlignVCenter
                            color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
                            text: win.draft ? String(win.draft.start || "09:00") : ""
                            onTextChanged: if (win.draft) win.draft.start = text
                          }
                        }
                      }
                      Text { anchors.bottom: parent.bottom; bottomPadding: Style.space(6); text: "→"; color: win.muted; font.family: Style.font.family }
                      Column {
                        width: (parent.width - Style.space(24)) / 2; spacing: Style.space(4)
                        Text { text: "Ends"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                        Rectangle {
                          width: parent.width; height: Style.space(30); radius: Style.space(5)
                          color: win.stageBg; border.width: 1; border.color: win.edge
                          TextInput {
                            anchors.fill: parent; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10)
                            verticalAlignment: TextInput.AlignVCenter
                            color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
                            text: win.draft ? String(win.draft.end || "12:00") : ""
                            onTextChanged: if (win.draft) win.draft.end = text
                          }
                        }
                      }
                    }

                    Column {
                      width: parent.width; spacing: Style.space(4)
                      Text { text: "Shortcut key (optional)"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                      Rectangle {
                        width: parent.width; height: Style.space(30); radius: Style.space(5)
                        color: win.stageBg; border.width: 1; border.color: win.edge
                        TextInput {
                          anchors.fill: parent; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10)
                          verticalAlignment: TextInput.AlignVCenter
                          color: win.accent; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
                          text: win.draft ? String(win.draft.shortcut || "") : ""
                          onTextChanged: if (win.draft) win.draft.shortcut = text
                          Text {
                            anchors.fill: parent; verticalAlignment: TextInput.AlignVCenter
                            visible: parent.text.length === 0
                            text: "e.g. SUPER + ALT + 1"
                            color: win.dim; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
                          }
                        }
                      }
                    }
                  }

                  // Right column
                  Column {
                    width: parent.colW
                    spacing: Style.space(10)

                    Item {
                      width: parent.width; height: Style.space(26)
                      Text { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Mute popups"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall }
                      RectSwitch {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        checked: !!(win.draft && win.draft.muteBanners)
                        onToggled: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.muteBanners = v; win.draft = d2 } }
                      }
                    }
                    Item {
                      width: parent.width; height: Style.space(26)
                      Text { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Mute sound"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall }
                      RectSwitch {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        checked: !!(win.draft && win.draft.muteSound)
                        onToggled: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.muteSound = v; win.draft = d2 } }
                      }
                    }

                    Column {
                      width: parent.width; spacing: Style.space(4)
                      Text { text: "Target workspaces (empty = all)"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                      Row {
                        width: parent.width; spacing: Style.space(4)
                        Repeater {
                          model: [1, 2, 3, 4, 5, 6]
                          delegate: Rectangle {
                            required property int modelData
                            readonly property bool on: !!(win.draft && win.draft.mutedPages && win.draft.mutedPages.indexOf(modelData) >= 0)
                            width: (parent.width - Style.space(20)) / 6
                            height: Style.space(26); radius: Style.space(5)
                            color: on ? win.activeNavBg : win.stageBg
                            border.width: 1; border.color: on ? win.activeNavBorder : win.edge
                            Text {
                              anchors.centerIn: parent; textFormat: Text.PlainText; text: "P" + modelData
                              color: on ? win.accent : win.muted
                              font.family: Style.font.family; font.pixelSize: Style.font.caption; font.weight: on ? Font.DemiBold : Font.Normal
                            }
                            MouseArea {
                              anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                              onClicked: {
                                if (!win.draft) return
                                var d2 = Object.assign({}, win.draft)
                                var arr = Array.from(d2.mutedPages || [])
                                var pos = arr.indexOf(modelData)
                                if (pos >= 0) arr.splice(pos, 1); else arr.push(modelData)
                                arr.sort()
                                d2.mutedPages = arr
                                win.draft = d2
                              }
                            }
                          }
                        }
                      }
                    }

                    Column {
                      width: parent.width; spacing: Style.space(4)
                      Text { text: "Allowed apps (comma-separated)"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                      Rectangle {
                        width: parent.width; height: Style.space(30); radius: Style.space(5)
                        color: win.stageBg; border.width: 1; border.color: win.edge
                        TextInput {
                          anchors.fill: parent; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10)
                          verticalAlignment: TextInput.AlignVCenter
                          color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
                          text: win.draft && win.draft.allowApps ? Array.from(win.draft.allowApps).join(", ") : ""
                          onEditingFinished: {
                            if (!win.draft) return
                            var d2 = Object.assign({}, win.draft)
                            d2.allowApps = text.split(",").map(function(s) { return s.trim() }).filter(Boolean)
                            win.draft = d2
                          }
                        }
                      }
                    }

                    Item {
                      width: parent.width; height: Style.space(28)
                      Text { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Priority (higher wins overlap)"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                      StepperBox {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        value: win.draft ? Number(win.draft.priority || 10) : 10
                        minVal: 0; maxVal: 100; step: 5
                        onChanged: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.priority = v; win.draft = d2 } }
                      }
                    }
                  }
                }

                // Editor footer
                Rectangle { width: parent.width; height: 1; color: win.hairline }
                Item {
                  width: parent.width; height: Style.space(30)
                  Text {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: win.draft ? ("Priority " + Number(win.draft.priority || 10)) : ""
                    color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption
                  }
                  Row {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(8)
                    ActionBtn {
                      label: "Delete"; dangerTone: true
                      onClicked: {
                        if (win.service && win.draft) win.service.commitProfile(win.draft.id, null)
                        win.draft = null
                      }
                    }
                    ActionBtn {
                      label: "Cancel"
                      onClicked: win.draft = null
                    }
                    ActionBtn {
                      label: "Save profile"; primary: true
                      onClicked: {
                        if (win.service && win.draft) {
                          var p = Object.assign({}, win.draft)
                          if (!String(p.name || "").trim()) p.name = "Focus Profile"
                          win.service.upsertProfile(p)
                        }
                        win.draft = null
                      }
                    }
                  }
                }
              }
            }
          }

          // ========================================================== PANE 2: APPS & RULES
          Column {
            visible: win.activePane === "apps"
            width: parent.width

            Kicker { text: "AGENT HANDOFF" }
            FlatRow {
              topRule: false
              title: "Default agent skill"
              subtitle: "Skill attached when sending a notification card to an agent"
              SegControl {
                options: ["computer-use", "omarchy-diagnose-crash"]
                current: String(win.general.agentSkill || "computer-use")
                onPicked: function(v) { win.generalField("agentSkill", v) }
              }
            }

            Kicker { text: "DETECTED & CONFIGURED APPS" }
            Text {
              visible: !win.service || !win.service.knownApps || win.service.knownApps.length === 0
              textFormat: Text.PlainText
              text: "No apps seen yet. Send a Test Alert or wait for notifications to configure per-app rules."
              color: win.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              topPadding: Style.space(8)
            }

            Repeater {
              model: win.service ? win.service.knownApps : []
              delegate: FlatRow {
                required property var modelData
                required property int index
                readonly property string appKey: String(modelData.key || "")
                readonly property string appName: String(modelData.name || appKey)
                readonly property var rule: win.service && win.service.policy && win.service.policy.apps ? (win.service.policy.apps[appKey] || {}) : ({})
                readonly property bool isMuted: !!(rule.muteBanners || rule.muteSound)
                readonly property bool isAllowed: !!(win.service && win.service.policy && win.service.policy.globalMute && win.service.policy.globalMute.allowApps && win.service.policy.globalMute.allowApps.indexOf(appKey) >= 0)
                topRule: index > 0
                title: appName
                subtitle: isMuted ? "Muted (banners & sound off)" : (rule.coalesce === "coalesce" ? "Coalescing updates into one card" : "Stacking notifications individually")
                Row {
                  spacing: Style.space(8)
                  ActionBtn {
                    label: isAllowed ? "Allowed in Focus" : "Allow in Focus"
                    accentTone: isAllowed
                    onClicked: if (win.service) win.service.toggleGlobalAllowApp(appKey)
                  }
                  SegControl {
                    options: ["Stack", "Coalesce"]
                    current: rule.coalesce === "coalesce" ? "Coalesce" : "Stack"
                    onPicked: function(v) { if (win.service) win.service.setAppCoalesce(appKey, appName, v === "Coalesce" ? "coalesce" : "stack") }
                  }
                  RectSwitch {
                    anchors.verticalCenter: parent.verticalCenter
                    checked: !isMuted
                    onToggled: function(v) { if (win.service) win.service.setAppMute(appKey, appName, !v, !v, v ? "off" : "forever") }
                  }
                }
              }
            }
          }

          // ========================================================== PANE 3: APPEARANCE
          Column {
            visible: win.activePane === "appearance"
            width: parent.width

            // Split Live Preview Stage
            Rectangle {
              width: parent.width
              height: Style.space(170)
              radius: Style.space(6)
              color: Qt.darker(win.stageBg, 1.12)
              border.width: 1
              border.color: win.edge
              clip: true

              Text {
                x: Style.space(14); y: Style.space(10)
                textFormat: Text.PlainText
                text: "LIVE PREVIEW — " + (win.d.showDrawerBackground === false ? "FLOATING MODE" : ("DRAWER " + Number(win.d.drawerOpacity) + "%")) + " · " + String(win.d.openAnimation || "Fan").toUpperCase()
                color: win.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.weight: Font.DemiBold
                font.letterSpacing: 0.9
              }

              // Left: Floating approval banner preview
              Rectangle {
                x: Style.space(14); y: Style.space(34)
                width: (parent.width - Style.space(42)) * 0.52
                height: Style.space(120)
                radius: Style.space(win.d.radius)
                color: win.cardBg
                border.width: Math.max(1, win.d.thickness)
                border.color: win.activeNavBorder

                Rectangle {
                  x: Style.space(12); y: Style.space(12)
                  width: Style.space(28); height: width; radius: Style.space(6)
                  color: win.activeNavBg; border.width: 1; border.color: win.activeNavBorder
                  Text { anchors.centerIn: parent; text: "C"; color: win.accent; font.family: Style.font.family; font.pixelSize: Style.font.body; font.bold: true }
                }
                Text { x: Style.space(48); y: Style.space(11); text: "CURSOR"; color: win.accent; font.family: Style.font.family; font.pixelSize: Style.font.caption - 1; font.weight: Font.Bold }
                Text { x: Style.space(48); y: Style.space(26); text: "Run shell command?"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; font.weight: Font.DemiBold }
                Text { x: Style.space(48); y: Style.space(44); text: "npm test -- --watch=false"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                Row {
                  x: Style.space(48); y: Style.space(76); spacing: Style.space(8)
                  ActionBtn { label: "Approve"; primary: true }
                  ActionBtn { label: "Decline" }
                }
              }

              // Right: Mini drawer preview
              Rectangle {
                readonly property bool bgOn: win.d.showDrawerBackground !== false
                x: Style.space(28) + (parent.width - Style.space(42)) * 0.52
                y: Style.space(32)
                width: (parent.width - Style.space(42)) * 0.48
                height: Style.space(124)
                radius: Style.space(win.d.radius)
                color: bgOn && win.service ? win.service.drawerFill : "transparent"
                border.width: bgOn ? 1 : 0
                border.color: win.edge

                Rectangle {
                  x: Style.space(8); y: Style.space(8)
                  width: parent.width - Style.space(16); height: Style.space(26)
                  radius: Style.space(13)
                  color: win.cardBg; border.width: 1; border.color: win.edge
                  Text { x: Style.space(12); anchors.verticalCenter: parent.verticalCenter; text: "Notifications"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.weight: Font.DemiBold }
                }
                Rectangle {
                  x: Style.space(16); y: Style.space(50)
                  width: parent.width - Style.space(32); height: Style.space(62)
                  radius: Style.space(win.d.radius)
                  color: Qt.darker(win.cardBg, 1.08); border.width: 1; border.color: win.hairline
                }
                Rectangle {
                  x: Style.space(8); y: Style.space(42)
                  width: parent.width - Style.space(16); height: Style.space(62)
                  radius: Style.space(win.d.radius)
                  color: win.cardBg; border.width: Math.max(1, win.d.thickness); border.color: win.edge
                  Text { x: Style.space(10); y: Style.space(8); text: "SLACK · 3 new"; color: win.accent; font.family: Style.font.family; font.pixelSize: Style.font.caption - 1; font.weight: Font.DemiBold }
                  Text { x: Style.space(10); y: Style.space(24); text: "Alex: Ready for release?"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.weight: Font.Medium }
                  Text { x: Style.space(10); y: Style.space(41); text: "Click stack to unfold"; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption - 1 }
                }
              }
            }

            Kicker { text: "THEME" }
            FlatRow {
              topRule: false
              title: "Color mode"
              subtitle: "Follow Omarchy theme live or set custom colors"
              SegControl {
                options: ["Follow Omarchy", "Dark", "Light", "Custom"]
                current: String(win.d.mode || "Follow Omarchy")
                onPicked: function(v) { win.designField("mode", v) }
              }
            }

            // Custom palette swatches (revealed only in Custom mode)
            Rectangle {
              visible: win.d.mode === "Custom"
              width: parent.width
              height: customGrid.implicitHeight + Style.space(20)
              radius: Style.space(6)
              color: win.cardBg
              border.width: 1; border.color: win.edge
              Grid {
                id: customGrid
                x: Style.space(12); y: Style.space(10)
                width: parent.width - Style.space(24)
                columns: 2
                columnSpacing: Style.space(16)
                rowSpacing: Style.space(10)
                Repeater {
                  model: [
                    { key: "panel",   label: "Panel surface" },
                    { key: "card",    label: "Card surface" },
                    { key: "primary", label: "Primary text" },
                    { key: "muted",   label: "Muted text" },
                    { key: "accent",  label: "Accent" },
                    { key: "urgent",  label: "Urgent" }
                  ]
                  delegate: Row {
                    required property var modelData
                    width: (customGrid.width - Style.space(16)) / 2
                    spacing: Style.space(8)
                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(20); height: width; radius: Style.space(4)
                      color: String(win.d[modelData.key] || "#181c23")
                      border.width: 1; border.color: win.edge
                    }
                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(100)
                      textFormat: Text.PlainText; text: modelData.label
                      color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.caption
                    }
                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(86); height: Style.space(26); radius: Style.space(4)
                      color: win.stageBg; border.width: 1; border.color: win.edge
                      TextInput {
                        anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8)
                        verticalAlignment: TextInput.AlignVCenter
                        color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.caption
                        text: String(win.d[modelData.key] || "")
                        onEditingFinished: if (Policy.hexRgb(text.trim())) win.setColor(modelData.key, text.trim())
                      }
                    }
                    ActionBtn {
                      anchors.verticalCenter: parent.verticalCenter
                      glyph: "\u{f020a}"
                      onClicked: win.pickScreenColor(modelData.key)
                    }
                  }
                }
              }
            }

            Kicker { text: "DRAWER CHROME & MOTION" }
            FlatRow {
              topRule: false
              title: "Drawer background"
              subtitle: "Off renders floating cards directly over your wallpaper"
              RectSwitch { checked: win.d.showDrawerBackground !== false; onToggled: function(v) { win.designField("showDrawerBackground", v) } }
            }
            FlatRow {
              title: "Background opacity"
              subtitle: win.d.showDrawerBackground !== false ? "Panel translucency behind cards" : "Available when drawer background is turned on"
              dimmed: win.d.showDrawerBackground === false
              Row {
                spacing: Style.space(10)
                QQC.Slider {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(150)
                  from: 0; to: 100; stepSize: 5
                  enabled: win.d.showDrawerBackground !== false
                  value: Number(win.d.drawerOpacity !== undefined ? win.d.drawerOpacity : 100)
                  onMoved: win.designField("drawerOpacity", Math.round(value))
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(36); horizontalAlignment: Text.AlignRight
                  textFormat: Text.PlainText
                  text: Math.round(Number(win.d.drawerOpacity !== undefined ? win.d.drawerOpacity : 100)) + "%"
                  color: win.d.showDrawerBackground !== false ? win.ink : win.dim
                  font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
                }
              }
            }
            FlatRow {
              title: "Drawer background color"
              subtitle: "Leave empty to follow theme surface"
              dimmed: win.d.showDrawerBackground === false
              Row {
                spacing: Style.space(6)
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(96); height: Style.space(28); radius: Style.space(5)
                  color: win.stageBg; border.width: 1; border.color: win.edge
                  opacity: win.d.showDrawerBackground !== false ? 1 : 0.45
                  TextInput {
                    anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8)
                    verticalAlignment: TextInput.AlignVCenter
                    enabled: win.d.showDrawerBackground !== false
                    color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.caption
                    text: String(win.d.drawerBgColor || "")
                    onEditingFinished: {
                      var v = text.trim()
                      if (!v || Policy.hexRgb(v)) win.designField("drawerBgColor", v)
                    }
                    Text {
                      anchors.fill: parent; verticalAlignment: TextInput.AlignVCenter
                      visible: parent.text.length === 0
                      text: "Theme"
                      color: win.dim; font.family: Style.font.family; font.pixelSize: Style.font.caption
                    }
                  }
                }
                ActionBtn {
                  glyph: "\u{f020a}"
                  interactive: win.d.showDrawerBackground !== false
                  onClicked: win.pickScreenColor("drawerBgColor")
                }
                ActionBtn {
                  label: "Theme"
                  interactive: win.d.showDrawerBackground !== false && String(win.d.drawerBgColor || "").length > 0
                  onClicked: win.designField("drawerBgColor", "")
                }
              }
            }
            FlatRow {
              title: "Open animation"
              subtitle: "Motion when opening the drawer or unfolding a card group"
              SegControl {
                options: ["Fan", "Slide", "Scale", "None"]
                current: String(win.d.openAnimation || "Fan")
                onPicked: function(v) { win.designField("openAnimation", v) }
              }
            }

            Kicker { text: "GEOMETRY & BORDERS" }
            Row {
              width: parent.width
              spacing: Style.space(8)
              readonly property real cardW: (width - Style.space(24)) / 4
              Repeater {
                model: [
                  { key: "panelPadding", label: "Panel pad", min: 6, max: 24, step: 2 },
                  { key: "cardPadding",  label: "Card pad",  min: 6, max: 22, step: 1 },
                  { key: "radius",       label: "Radius",    min: 0, max: 20, step: 2 },
                  { key: "gap",          label: "Card gap",  min: 2, max: 18, step: 2 }
                ]
                delegate: Rectangle {
                  required property var modelData
                  width: parent.cardW; height: Style.space(58); radius: Style.space(6)
                  color: win.cardBg; border.width: 1; border.color: win.edge
                  Text { x: Style.space(10); y: Style.space(8); text: modelData.label; color: win.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption }
                  Text { x: Style.space(10); y: Style.space(28); text: String(win.d[modelData.key]) + " px"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; font.weight: Font.DemiBold }
                  Row {
                    anchors.right: parent.right; anchors.rightMargin: Style.space(8); y: Style.space(26); spacing: Style.space(8)
                    Text {
                      text: "−"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.body
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.designField(modelData.key, Math.max(modelData.min, Number(win.d[modelData.key]) - modelData.step)) }
                    }
                    Text {
                      text: "+"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.body
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.designField(modelData.key, Math.min(modelData.max, Number(win.d[modelData.key]) + modelData.step)) }
                    }
                  }
                }
              }
            }
            Item { width: 1; height: Style.space(8) }
            FlatRow {
              topRule: false
              title: "Border style"
              subtitle: "Card and panel outline color source"
              SegControl {
                options: ["Theme", "Subtle", "Accent", "Custom"]
                current: String(win.d.border || "Theme")
                onPicked: function(v) { win.designField("border", v) }
              }
            }
            FlatRow {
              title: "Border thickness"
              subtitle: "Stroke width around cards"
              StepperBox {
                value: Number(win.d.thickness !== undefined ? win.d.thickness : 1)
                minVal: 0; maxVal: 4; step: 1; suffix: " px"
                onChanged: function(v) { win.designField("thickness", v) }
              }
            }
            FlatRow {
              title: "Reset appearance"
              subtitle: "Restore default Omarchy theme, padding, radius, and animation"
              ActionBtn {
                label: "Reset defaults"; dangerTone: true
                onClicked: if (win.service) win.service.resetDesign()
              }
            }
          }

          // ========================================================== PANE 4: SHORTCUTS
          Column {
            visible: win.activePane === "shortcuts"
            width: parent.width

            Kicker { text: "GLOBAL HYPRLAND SHORTCUTS" }
            FlatRow {
              topRule: false
              title: "Mute / unmute all notifications"
              subtitle: "Global DND toggle synced to ~/.config/hypr/kudos-notifications-shortcuts.lua"
              Row {
                spacing: Style.space(6)
                Rectangle {
                  width: Style.space(180); height: Style.space(28); radius: Style.space(5)
                  color: win.stageBg; border.width: 1; border.color: win.edge
                  TextInput {
                    anchors.fill: parent; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10)
                    verticalAlignment: TextInput.AlignVCenter
                    color: win.accent; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
                    text: String(win.shortcuts.muteAll || "")
                    onEditingFinished: if (win.service) win.service.setShortcut("muteAll", text)
                  }
                }
                ActionBtn { label: "Default"; onClicked: if (win.service) win.service.setShortcut("muteAll", "SUPER + ALT + M") }
              }
            }
            FlatRow {
              title: "Mute / unmute current workspace"
              subtitle: "Toggles mute on whichever workspace page (P1–P6) is active"
              Row {
                spacing: Style.space(6)
                Rectangle {
                  width: Style.space(180); height: Style.space(28); radius: Style.space(5)
                  color: win.stageBg; border.width: 1; border.color: win.edge
                  TextInput {
                    anchors.fill: parent; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10)
                    verticalAlignment: TextInput.AlignVCenter
                    color: win.accent; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
                    text: String(win.shortcuts.muteWorkspace || "")
                    onEditingFinished: if (win.service) win.service.setShortcut("muteWorkspace", text)
                  }
                }
                ActionBtn { label: "Default"; onClicked: if (win.service) win.service.setShortcut("muteWorkspace", "SUPER + ALT + W") }
              }
            }

            Kicker { text: "PROFILE SHORTCUTS" }
            Repeater {
              model: win.profiles
              delegate: FlatRow {
                required property var modelData
                required property int index
                topRule: index > 0
                title: String(modelData.name || "Profile")
                subtitle: String(modelData.shortcut || "").length > 0 ? ("Bound to " + modelData.shortcut) : "No shortcut assigned"
                ActionBtn {
                  label: "Configure →"
                  onClicked: { win.navigateTo("focus"); win.editProfile(modelData) }
                }
              }
            }
          }
        }
      }

      // Keyboard shortcuts help popover
      Rectangle {
        visible: win.helpOpen
        anchors.top: topbar.bottom
        anchors.right: parent.right
        anchors.margins: Style.space(12)
        width: Style.space(260)
        height: helpCol.implicitHeight + Style.space(24)
        radius: Style.space(6)
        color: win.cardBg
        border.width: 1
        border.color: win.activeNavBorder
        z: 20

        Column {
          id: helpCol
          x: Style.space(14); y: Style.space(12)
          width: parent.width - Style.space(28)
          spacing: Style.space(6)
          Text { text: "KEYBOARD SHORTCUTS"; color: win.accent; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.weight: Font.Bold; font.letterSpacing: 1.0 }
          Text { text: "Ctrl+1..5   Switch panes"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.caption }
          Text { text: "/           Focus search"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.caption }
          Text { text: "Ctrl+Z      Undo last change"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.caption }
          Text { text: "Esc         Close window"; color: win.ink; font.family: Style.font.family; font.pixelSize: Style.font.caption }
        }
      }
    }
  }
}
