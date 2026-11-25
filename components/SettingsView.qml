import QtQuick
import QtQuick.Controls
import Quickshell.Io
import QtQuick.Layouts
import qs.Commons
import "../lib/Policy.js" as Policy

Pane {
  id: view
  required property var service
  required property string mediaLabel
  required property var panelRoot
  signal back()
  property var draft: null
  readonly property var d: service.design
  padding: Style.space(8)
  background: Rectangle { color: view.service.surface }
  palette.window: service.surface
  palette.windowText: service.ink
  palette.text: service.ink
  palette.highlight: service.accentInk
  palette.highlightedText: service.onAccent
  palette.buttonText: service.ink
  palette.base: service.surface
  palette.button: Qt.tint(service.surface, Util.alpha(service.ink, 0.12))
  function setColor(key, hex) {
    var patch = {}
    patch[key] = hex
    if (key === "hex") patch.border = "Custom"
    service.put("design",patch)
  }
  Component.onDestruction: panelRoot.picking = false
  Process {
    id: picker
    property string target
    command: ["/usr/bin/hyprpicker","-f","hex"]
    stdout: StdioCollector { onStreamFinished: if (Policy.hexRgb(text.trim())) view.setColor(picker.target,text.trim()) }
    onExited: view.panelRoot.picking = false
  }
  function field(key, value) {
    var patch = {}
    patch[key] = value
    service.put(tabs.currentIndex === 2 ? "design" : "general", patch)
  }
  component Heading: Text {
    textFormat: Text.PlainText
    color: view.service.ink
    font.bold: true
    font.pixelSize: Style.font.body
  }
  component NumberRow: RowLayout {
    required property string title
    required property string keyName
    required property int current
    property int minimum: 0
    required property int maximum
    property int increment: 1
    width: parent.width
    Label { text: parent.title; Layout.fillWidth: true }
    SpinBox {
      from: parent.minimum
      to: parent.maximum
      stepSize: parent.increment
      value: parent.current
      editable: true
      onValueModified: view.field(parent.keyName, value)
    }
  }
  ColumnLayout {
    anchors.fill: parent
    RowLayout {
      ToolButton { text: "‹ Back"; onClicked: view.back() }
      Heading { text: "Notification settings" }
    }
    TabBar {
      id: tabs
      Layout.fillWidth: true
      TabButton { text: "General" }
      TabButton { text: "Profiles" }
      TabButton { text: "Design" }
    }
    ScrollView {
      id: scroll
      Layout.fillWidth: true
      Layout.fillHeight: true
      contentWidth: availableWidth
      clip: true
      Column {
        width: scroll.availableWidth
        spacing: Style.space(6)
        Column {
          visible: tabs.currentIndex === 0
          width: parent.width
          Heading { text: "Behavior" }
          Switch { text: "Notification sounds"; checked: view.panelRoot.soundEnabled; onClicked: view.field("soundEnabled", checked) }
          Switch { text: "Show message previews"; checked: view.panelRoot.showBody; onClicked: view.field("showBody", checked) }
          Switch { text: view.mediaLabel; enabled: view.panelRoot.showBody; checked: view.panelRoot.showMediaThumbnails; onClicked: view.field("showMediaThumbnails", checked) }
          NumberRow { title: "Banner duration (ms)"; keyName: "bannerDurationMs"; minimum: 2000; maximum: 30000; increment: 1000; current: view.panelRoot.bannerDurationMs }
          RowLayout {
            width: parent.width
            Label { text: "Unread badge"; Layout.fillWidth: true }
            ComboBox { model: ["Count","Dot","Highlight","None"]; currentIndex: model.indexOf(view.panelRoot.badge); onActivated: view.field("badge", currentText) }
          }
          Heading { text: "Workspaces" }
          Switch {
            text: "Only show notifications from current workspace"
            checked: !!(view.service.policy.workspace && view.service.policy.workspace.currentPageOnly)
            onClicked: view.service.setCurrentPageOnly(checked)
          }
          Switch {
            text: "Show unread badge on workspace switcher"
            checked: !(view.service.policy.workspace && view.service.policy.workspace.showOnSwitcher === false)
            onClicked: view.service.setShowOnSwitcher(checked)
          }
          Label { text: "Mute notifications from selected workspaces" }
          Row {
            width: parent.width
            spacing: Style.space(4)
            Repeater {
              model: 6
              Button {
                required property int index
                readonly property int pageNum: index + 1
                readonly property var mutedList: (view.service.policy.workspace && view.service.policy.workspace.mutedPages) ? view.service.policy.workspace.mutedPages : []
                width: (parent.width - Style.space(20)) / 6
                text: "P" + pageNum
                checkable: true
                checked: mutedList.indexOf(pageNum) >= 0
                onClicked: view.service.toggleMutedPage(pageNum)
              }
            }
          }
          Heading { text: "History" }
          NumberRow { title: "Days to keep"; keyName: "keepDays"; minimum: 1; maximum: 90; current: view.panelRoot.keepDays }
          NumberRow { title: "Maximum items"; keyName: "maxItems"; minimum: 50; maximum: 2000; increment: 50; current: view.panelRoot.maxItems }
          Heading { text: "App overrides" }
          Repeater {
            model: view.service.knownApps
            RowLayout {
              required property var modelData
              readonly property var rule: view.service.policy.apps[modelData.appKey] || {}
              width: parent.width
              Label { textFormat: Text.PlainText; text: parent.modelData.appName || parent.modelData.appKey; Layout.fillWidth: true; elide: Text.ElideRight }
              Button { text: "Unmute"; enabled: !!(parent.rule.muteBanners || parent.rule.muteSound); onClicked: view.service.setAppMute(parent.modelData.appKey,parent.modelData.appName,false,false,"") }
              CheckBox { text: "Coalesce"; checked: parent.rule.coalesce === "latest"; onClicked: view.service.setAppCoalesce(parent.modelData.appKey,parent.modelData.appName,checked ? "latest" : "stack") }
            }
          }
        }
        Column {
          width: parent.width
          visible: tabs.currentIndex === 1 && !view.draft
          Heading { text: "Scheduled profiles" }
          Repeater {
            model: view.service.policy.profiles
            RowLayout {
              required property var modelData
              width: parent.width
              Switch { checked: parent.modelData.enabled; Accessible.name: parent.modelData.name; onClicked: view.service.toggleProfile(parent.modelData.id) }
              Column {
                Layout.fillWidth: true
                Label { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: parent.parent.modelData.name }
                Label { textFormat: Text.PlainText; text: parent.parent.modelData.start + " – " + parent.parent.modelData.end }
              }
              Button { text: "Edit"; onClicked: view.draft = Object.assign({},parent.modelData) }
              Button { text: "Remove"; onClicked: view.service.commitProfile(parent.modelData.id,null) }
            }
          }
          Button { text: "+ Add profile"; onClicked: view.draft = {id:"profile-"+Date.now(),name:"",days:[1,2,3,4,5],start:"09:00",end:"17:00",priority:10,enabled:true,muteBanners:true,muteSound:true,allowApps:[]} }
        }
        Loader {
          width: parent.width
          active: tabs.currentIndex === 1 && !!view.draft
          sourceComponent: Column {
            spacing: Style.space(5)
            readonly property var p: view.draft || {}
            Heading { text: "Profile details" }
            TextField { id: nameField; width: parent.width; placeholderText: "Profile name"; text: parent.p.name || "" }
            Row {
              width: parent.width
              Repeater {
                model: ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"]
                Button {
                  required property int index
                  required property string modelData
                  text: modelData; width: parent.width / 7; checkable: true
                  checked: !!view.draft && view.draft.days.indexOf(index) >= 0
                  onClicked: { var days = view.draft.days.filter(n => n !== index); if (checked) days.push(index); view.draft.days = days }
                }
              }
            }
            RowLayout {
              width: parent.width
              Label { text: "Start" }
              TextField { id: start; Layout.fillWidth: true; text: parent.parent.p.start || ""; inputMask: "99:99" }
              Label { text: "End" }
              TextField { id: end; Layout.fillWidth: true; text: parent.parent.p.end || ""; inputMask: "99:99" }
            }
            Switch { id: popups; text: "Mute popups"; checked: !!parent.p.muteBanners }
            Switch { id: sound; text: "Mute sound"; checked: !!parent.p.muteSound }
            Row { Label { text: "Priority  "; anchors.verticalCenter: parent.verticalCenter } SpinBox { id: priority; from: -999; to: 999; value: parent.parent.p.priority || 0 } }
            Label { text: "Allowed apps (comma-separated IDs)" }
            TextField { id: apps; width: parent.width; text: (parent.p.allowApps || []).join(", ") }
            Row {
              Button {
                text: "Save profile"
                enabled: nameField.text.trim() && Policy.parseMinutes(start.text)>=0 && Policy.parseMinutes(end.text)>=0 && start.text !== end.text
                onClicked: {
                  view.service.upsertProfile(Object.assign({},view.draft,{name:nameField.text.trim(),start:start.text,end:end.text,priority:priority.value,muteBanners:popups.checked,muteSound:sound.checked,allowApps:apps.text.split(",").map(s=>s.trim()).filter(Boolean)}))
                  view.draft = null
                }
              }
              Button { text: "Cancel"; onClicked: view.draft = null }
            }
          }
        }
        Column {
          width: parent.width
          visible: tabs.currentIndex === 2
          spacing: Style.space(4)
          NotificationCard { width: parent.width; service: view.service; entry: ({app:"Calendar", summary:"Design review", body:"Starts in five minutes.", ts:view.panelRoot.now}) }
          RowLayout {
            width: parent.width
            Label { text: "Theme"; Layout.fillWidth: true }
            ComboBox { Layout.preferredWidth: Style.space(150); model: ["Follow Omarchy","Dark","Light","Custom"]; currentIndex: model.indexOf(view.d.mode); onActivated: view.field("mode",currentText) }
          }
          RowLayout {
            width: parent.width
            Label { text: "Border color"; Layout.fillWidth: true }
            ComboBox { model: ["Theme","Accent","Subtle","Custom"]; currentIndex: model.indexOf(view.d.border); onActivated: view.field("border",currentText) }
          }
          Column {
            width: parent.width
            visible: view.d.mode === "Custom" || view.d.border === "Custom"
            spacing: Style.space(4)
            ComboBox {
              id: role
              width: parent.width
              model: view.d.mode === "Custom" ? ["Panel background","Card background","Primary text","Secondary text","Accent","Urgent","Border"] : ["Border"]
              readonly property string keyName: view.d.mode === "Custom" ? ["panel","card","primary","muted","accent","urgent","hex"][Math.max(0,currentIndex)] : "hex"
            }
            TextField {
              width: parent.width
              text: view.d[role.keyName]
              validator: RegularExpressionValidator { regularExpression: /#[0-9a-fA-F]{6}/ }
              onTextEdited: if (acceptableInput) view.setColor(role.keyName,text)
            }
            Row {
              width: parent.width
              Repeater {
                model: ["R","G","B"]
                Column {
                  required property int index
                  required property string modelData
                  width: parent.width/3
                  Label { text: parent.modelData }
                  SpinBox {
                    width: parent.width
                    from: 0; to: 255; editable: true
                    value: (Policy.hexRgb(view.d[role.keyName]) || [0,0,0])[parent.index]
                    onValueModified: {
                      var channels = Policy.hexRgb(view.d[role.keyName])
                      channels[parent.index] = value
                      view.setColor(role.keyName,Policy.rgbHex(channels))
                    }
                  }
                }
              }
            }
            Button {
              text: "Pick from screen"
              enabled: !picker.running
              onClicked: { picker.target = role.keyName; view.panelRoot.picking = true; picker.running = true }
            }
          }
          Repeater {
            model: [["Panel padding","panelPadding",32],["Card padding","cardPadding",32],["Border thickness","thickness",4],["Corner radius","radius",24],["Notification gap","gap",32],["Group gap","groupGap",40]]
            NumberRow { required property var modelData; title: modelData[0]; keyName: modelData[1]; maximum: modelData[2]; current: view.d[keyName] }
          }
          Button { text: "Reset to defaults"; onClicked: view.service.resetDesign() }
        }
      }
    }
  }
}
