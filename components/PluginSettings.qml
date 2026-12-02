import QtQuick 6.11
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons

// V3 Plugins pane: built on the exact same surface, ink, callout, toggle, and
// button tokens as the rest of SettingsWindow.
Column {
  id: page
  required property var bridge
  required property color ink
  property var service: bridge ? bridge.service : null
  spacing: Style.space(18)

  readonly property color cardBg: service ? service.chrome.cardSurface : Util.alpha(ink, 0.04)
  readonly property color wellBg: service ? service.chrome.wellSurface : Util.alpha(ink, 0.06)
  readonly property color selectedBg: service ? service.chrome.selectedSurface : Util.alpha(ink, 0.10)
  readonly property color ink2: service ? service.chrome.ink2 : Util.alpha(ink, 0.72)
  readonly property color ink3: service ? service.chrome.ink3 : Util.alpha(ink, 0.58)
  readonly property color hairline: service ? service.chrome.hairline : Util.alpha(ink, 0.08)
  readonly property color borderLine: service ? service.chrome.borderLine : Util.alpha(ink, 0.12)
  readonly property color strongLine: service ? service.chrome.strongLine : Util.alpha(ink, 0.16)
  readonly property color accent: service ? service.chrome.accentInk : Commons.Color.accent
  readonly property color onAccent: service ? service.chrome.onAccent : Commons.Color.background
  readonly property color danger: service ? service.chrome.dangerInk : Commons.Color.urgent
  readonly property color dangerSoft: service ? service.chrome.dangerSoft : Util.alpha(danger, 0.14)
  readonly property color warn: service ? service.chrome.warnInk : "#e0af68"
  readonly property color warnSoft: service ? service.chrome.warnSoft : Util.alpha(warn, 0.14)
  readonly property color warnLine: service ? service.chrome.warnLine : Util.alpha(warn, 0.32)
  readonly property color ok: service ? service.chrome.okInk : "#9ece6a"
  readonly property string uiFont: service ? service.chromeFont : "Adwaita Sans"
  readonly property string monoFont: service ? service.monoFont : Style.font.family

  property string confirmRemove: ""
  property bool confirmReview: false
  property bool reviewing: false

  function describeRule(rule) {
    var mKeys = Object.keys(rule.match || {})
    var dKeys = Object.keys(rule.decide || {})
    var whenTxt = mKeys.length ? mKeys.map(k => k + " is " + rule.match[k]).join(" and ") : "any notification"
    var doTxt = dKeys.length ? dKeys.map(k => k + " = " + rule.decide[k]).join(", ") : "no change"
    return "When " + whenTxt + " → " + doTxt
  }

  function declarationLines(manifest) {
    var lines = []
    if (manifest.entrypoint) lines.push("• Runs Lua entrypoint " + manifest.entrypoint)
    for (var rule of (manifest.rules || [])) lines.push("• " + describeRule(rule))
    for (var group of ["views", "commands", "settings"]) {
      var list = manifest[group] || []
      if (list.length) lines.push("• Adds " + list.length + " " + group + ": " + list.map(i => i.label).join(", "))
    }
    return lines.join("\n")
  }

  component Action: PluginButton { ink: page.ink; service: page.service }

  component Input: TextField {
    id: fld
    maximumLength: 4096
    implicitHeight: Style.space(30)
    color: page.ink
    placeholderTextColor: page.ink3
    font.family: page.uiFont
    font.pixelSize: Style.font.bodySmall
    leftPadding: Style.space(10)
    rightPadding: Style.space(10)
    background: Rectangle {
      color: page.wellBg
      radius: Style.space(7)
      border.width: fld.activeFocus ? 2 : 1
      border.color: fld.activeFocus ? page.accent : page.borderLine
    }
  }

  component Toggle: Rectangle {
    id: tg
    property bool checked: false
    property string accessibleLabel: ""
    signal toggled()
    activeFocusOnTab: true
    width: Style.space(36)
    height: Style.space(20)
    radius: height / 2
    color: checked ? page.accent : page.strongLine
    border.width: activeFocus ? 2 : 0
    border.color: Util.alpha(page.accent, 0.65)
    Accessible.role: Accessible.CheckBox
    Accessible.name: accessibleLabel
    Accessible.checked: checked
    Keys.onSpacePressed: function(e) { e.accepted = true; tg.toggled() }
    Keys.onReturnPressed: function(e) { e.accepted = true; tg.toggled() }
    Rectangle {
      width: Style.space(14); height: width; radius: width / 2
      anchors.verticalCenter: parent.verticalCenter
      x: tg.checked ? (parent.width - width - Style.space(3)) : Style.space(3)
      color: tg.checked ? page.onAccent : page.ink
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    MouseArea { anchors.fill: parent; onClicked: tg.toggled() }
  }

  Process {
    id: picker
    command: [decodeURIComponent(Qt.resolvedUrl("../bin/plugin-picker").toString().slice(7))]
    stdout: SplitParser { onRead: line => {
      var result = JSON.parse(line)
      if (result.path) page.bridge.stage(result.path)
      else page.bridge.status = result.error
    } }
    onExited: code => { if (code) page.bridge.status = "File chooser unavailable. Check the desktop portal and retry." }
  }

  // Pending cleanup notice
  Rectangle {
    visible: !!page.bridge.pending
    width: parent.width
    height: pendingRow.implicitHeight + Style.space(20)
    radius: Style.space(8)
    color: page.warnSoft
    border.width: 1
    border.color: page.warnLine
    Row {
      id: pendingRow
      x: Style.space(14); y: Style.space(10)
      width: parent.width - Style.space(28)
      spacing: Style.space(10)
      Text {
        width: parent.width - retryBtn.width - Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: page.warn
        font.family: page.uiFont
        font.pixelSize: Style.font.bodySmall
        text: page.bridge.pending
        Accessible.role: Accessible.AlertMessage
      }
      Action { id: retryBtn; text: "Retry cleanup"; onClicked: page.bridge.send({ op: "retry" }) }
    }
  }

  // Status feedback banner
  Rectangle {
    visible: !!page.bridge.status
    width: parent.width
    height: statusTxt.implicitHeight + Style.space(18)
    radius: Style.space(8)
    color: page.wellBg
    border.width: 1
    border.color: page.borderLine
    Text {
      id: statusTxt
      x: Style.space(12); y: Style.space(9)
      width: parent.width - Style.space(24)
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      color: page.ink2
      font.family: page.uiFont
      font.pixelSize: Style.font.bodySmall
      text: page.bridge.status
      Accessible.role: Accessible.AlertMessage
    }
  }

  // Section 1: Installed plugins header + S1 card
  Column {
    width: parent.width
    spacing: Style.space(12)

    Item {
      width: parent.width
      height: Style.space(40)
      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(8)
        Text {
          textFormat: Text.PlainText
          text: "Installed plugins"
          color: page.ink
          font.family: page.uiFont
          font.pixelSize: Style.fontPx(1.25)
          font.weight: Font.Medium
        }
        Text {
          visible: page.bridge.rows.length > 0
          textFormat: Text.PlainText
          text: String(page.bridge.rows.length)
          color: page.ink3
          font.family: page.monoFont
          font.pixelSize: Style.font.caption
        }
      }
      Action {
        anchors.right: importButton.left
        anchors.rightMargin: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        variant: "text"
        text: "Plugin guide"
        Accessible.description: "Open the WatchOut plugin authoring guide on GitHub"
        onClicked: Qt.openUrlExternally("https://github.com/owainharris/omarchy-notifications/blob/main/examples/plugins/README.md")
      }
      Rectangle {
        id: importButton
        activeFocusOnTab: true
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: Style.space(26)
        width: importLbl.implicitWidth + Style.space(12)
        radius: Style.space(6)
        color: importHover.hovered ? Util.alpha(page.accent, 0.10) : "transparent"
        border.width: activeFocus ? 2 : 0
        border.color: Util.alpha(page.accent, 0.65)
        opacity: picker.running ? 0.5 : 1
        Accessible.role: Accessible.Button
        Accessible.name: "Import plugin"
        HoverHandler { id: importHover; cursorShape: Qt.PointingHandCursor }
        Keys.onReturnPressed: function(e) { e.accepted = true; if (!picker.running) { page.confirmReview = false; picker.running = true } }
        Keys.onSpacePressed: function(e) { e.accepted = true; if (!picker.running) { page.confirmReview = false; picker.running = true } }
        Text {
          id: importLbl
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "Import plugin…"
          color: page.accent
          font.family: page.uiFont
          font.pixelSize: Style.font.bodySmall
          font.weight: Font.Medium
        }
        MouseArea {
          anchors.fill: parent
          enabled: !picker.running
          onClicked: { page.confirmReview = false; picker.running = true }
        }
      }
    }

    Rectangle {
      width: parent.width
      height: installedCol.implicitHeight + Style.space(8)
      radius: Style.space(10)
      color: page.cardBg
      border.width: 1
      border.color: page.hairline

      Column {
        id: installedCol
        x: Style.space(16)
        y: Style.space(4)
        width: parent.width - Style.space(32)

        Text {
          visible: page.bridge.rows.length === 0
          width: parent.width
          topPadding: Style.space(16)
          bottomPadding: Style.space(16)
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          color: page.ink2
          font.family: page.uiFont
          font.pixelSize: Style.font.bodySmall
          text: "No plugins installed. Import a local package to add custom rules, shortcuts, or drawer views."
        }

        Repeater {
          model: page.bridge.rows
          delegate: Column {
            id: installed
            required property var modelData
            required property int index
            readonly property string owner: modelData.manifest.id
            width: parent.width
            spacing: Style.space(8)
            topPadding: Style.space(12)
            bottomPadding: Style.space(12)

            Rectangle { visible: installed.index > 0; width: parent.width; height: 1; color: page.hairline }

            Item {
              width: parent.width
              height: Math.max(plugMetaCol.implicitHeight, plugCtrlRow.implicitHeight)

              Row {
                anchors.left: parent.left
                anchors.right: plugCtrlRow.left
                anchors.rightMargin: Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(10)

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(28); height: width; radius: Style.space(7)
                  color: page.selectedBg
                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String(installed.modelData.manifest.name || "P").charAt(0).toUpperCase()
                    color: page.ink
                    font.family: page.uiFont
                    font.pixelSize: Style.font.bodySmall
                    font.weight: Font.Bold
                  }
                }

                Column {
                  id: plugMetaCol
                  width: parent.width - Style.space(38)
                  spacing: Style.space(3)
                  Row {
                    spacing: Style.space(8)
                    Text {
                      textFormat: Text.PlainText
                      text: String(installed.modelData.manifest.name || "")
                      color: page.ink
                      font.family: page.uiFont
                      font.pixelSize: Style.font.subtitle
                      font.weight: Font.Medium
                    }
                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: "v" + String(installed.modelData.manifest.version || "")
                      color: page.ink3
                      font.family: page.monoFont
                      font.pixelSize: Style.font.caption
                    }
                  }
                  Row {
                    spacing: Style.space(6)
                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(7); height: width; radius: width / 2
                      color: installed.modelData.error ? page.danger : installed.modelData.enabled ? page.ok : page.ink3
                    }
                    Text {
                      width: plugMetaCol.width - Style.space(14)
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      text: installed.modelData.error || (installed.modelData.enabled ? "Enabled" : "Disabled")
                      color: installed.modelData.error ? page.danger : page.ink2
                      font.family: page.uiFont
                      font.pixelSize: Style.font.body
                    }
                  }
                }
              }

              Row {
                id: plugCtrlRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)
                Action {
                  visible: !!installed.modelData.error
                  text: "Restart"
                  onClicked: page.bridge.manage("restart", installed.owner)
                }
                Toggle {
                  anchors.verticalCenter: parent.verticalCenter
                  checked: !!installed.modelData.enabled
                  accessibleLabel: "Enable " + String(installed.modelData.manifest.name || "")
                  onToggled: page.bridge.manage("toggle", installed.owner)
                }
              }
            }

            // Human-readable rules (replaces raw JSON.stringify!)
            Text {
              visible: (installed.modelData.manifest.rules || []).length > 0
              width: parent.width
              wrapMode: Text.Wrap
              textFormat: Text.PlainText
              color: page.ink2
              font.family: page.uiFont
              font.pixelSize: Style.font.caption
              text: (installed.modelData.manifest.rules || []).map(r => page.describeRule(r)).join("\n")
            }

            Text {
              visible: text.length > 0
              width: parent.width
              wrapMode: Text.Wrap
              textFormat: Text.PlainText
              color: page.ink3
              font.family: page.uiFont
              font.pixelSize: Style.font.caption
              text: {
                var winners = []
                for (var entry of page.bridge.service.entries.slice(0, 25)) {
                  var owners = (entry.pluginDecision || {}).ownerIds || {}
                  var keys = Object.keys(owners).filter(k => owners[k] === installed.owner)
                  var description = entry.app + ": " + keys.join(", ")
                  if (keys.length && !winners.includes(description)) winners.push(description)
                }
                return winners.length ? "Applied recently: " + winners.join(" · ") : ""
              }
            }

            // Automatic approval access toggle
            Item {
              width: parent.width
              height: Style.space(28)
              Text {
                anchors.left: parent.left
                anchors.right: apprToggle.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "Automatic approval access"
                color: page.ink2
                font.family: page.uiFont
                font.pixelSize: Style.font.bodySmall
              }
              Toggle {
                id: apprToggle
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                checked: !!installed.modelData.approval
                accessibleLabel: "Automatic approval access for " + String(installed.modelData.manifest.name || "")
                onToggled: page.bridge.manage("approval", installed.owner, { enabled: !installed.modelData.approval })
              }
            }

            // Plugin-declared settings
            Repeater {
              model: installed.modelData.manifest.settings
              delegate: Item {
                id: dynRow
                required property var modelData
                width: parent.width
                height: modelData.type === "text" ? Style.space(52) : Style.space(30)
                Text {
                  x: 0; y: dynRow.modelData.type === "text" ? 0 : Style.space(6)
                  textFormat: Text.PlainText
                  text: String(dynRow.modelData.label || "")
                  color: page.ink2
                  font.family: page.uiFont
                  font.pixelSize: Style.font.caption
                }
                Input {
                  visible: dynRow.modelData.type === "text"
                  y: Style.space(18)
                  width: parent.width
                  Accessible.name: String(dynRow.modelData.label || "")
                  text: String(installed.modelData.values[dynRow.modelData.id] || "")
                  onEditingFinished: page.bridge.manage("setting", installed.owner, { key: dynRow.modelData.id, value: text })
                }
                Toggle {
                  visible: dynRow.modelData.type === "toggle"
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  checked: installed.modelData.values[dynRow.modelData.id] === true
                  accessibleLabel: String(dynRow.modelData.label || "")
                  onToggled: page.bridge.manage("setting", installed.owner, { key: dynRow.modelData.id, value: !(installed.modelData.values[dynRow.modelData.id] === true) })
                }
              }
            }

            // Priority & Remove actions
            Flow {
              width: parent.width
              spacing: Style.space(6)
              Action { text: "Move up"; variant: "ghost"; enabled: installed.index > 0; onClicked: page.bridge.manage("move", installed.owner, { delta: -1 }) }
              Action { text: "Move down"; variant: "ghost"; enabled: installed.index + 1 < page.bridge.rows.length; onClicked: page.bridge.manage("move", installed.owner, { delta: 1 }) }
              Action { text: "Remove…"; variant: "dangerSoft"; onClicked: page.confirmRemove = installed.owner }
            }

            // Spaced removal confirmation callout
            Rectangle {
              visible: page.confirmRemove === installed.owner
              width: parent.width
              height: remCol.implicitHeight + Style.space(20)
              radius: Style.space(8)
              color: page.dangerSoft
              Column {
                id: remCol
                x: Style.space(12); y: Style.space(10)
                width: parent.width - Style.space(24)
                spacing: Style.space(10)
                Text {
                  width: parent.width
                  wrapMode: Text.Wrap
                  textFormat: Text.PlainText
                  color: page.ink
                  font.family: page.uiFont
                  font.pixelSize: Style.font.bodySmall
                  text: "Remove this plugin, its settings and its data? Direct file edits and other changes made outside WatchOut may remain."
                }
                Row {
                  spacing: Style.space(8)
                  Action { text: "Remove plugin"; variant: "dangerSoft"; onClicked: { page.bridge.manage("remove", installed.owner); page.confirmRemove = "" } }
                  Action { text: "Keep plugin"; variant: "text"; onClicked: page.confirmRemove = "" }
                }
              }
            }
          }
        }
      }
    }
  }

  // Section 2: Staged plugin security review card
  Rectangle {
    id: review
    property var staged: page.bridge.review
    visible: !!staged
    width: parent.width
    height: reviewCol.implicitHeight + Style.space(32)
    radius: Style.space(10)
    color: page.cardBg
    border.width: 1
    border.color: page.borderLine

    Column {
      id: reviewCol
      x: Style.space(16); y: Style.space(16)
      width: parent.width - Style.space(32)
      spacing: Style.space(12)

      // High-visibility full-account access warning callout
      Rectangle {
        width: parent.width
        height: warnCol.implicitHeight + Style.space(18)
        radius: Style.space(8)
        color: page.warnSoft
        border.width: 1
        border.color: page.warnLine
        Column {
          id: warnCol
          x: Style.space(12); y: Style.space(9)
          width: parent.width - Style.space(24)
          spacing: Style.space(3)
          Text {
            textFormat: Text.PlainText
            text: "Full desktop account access"
            color: page.warn
            font.family: page.uiFont
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.DemiBold
          }
          Text {
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            color: page.ink
            font.family: page.uiFont
            font.pixelSize: Style.font.caption
            text: "Installing gives this plugin full access to your desktop account. It can read your files, run programs and change desktop settings."
          }
        }
      }

      Row {
        spacing: Style.space(8)
        Text {
          textFormat: Text.PlainText
          text: review.staged ? String(review.staged.manifest.name || "") : ""
          color: page.ink
          font.family: page.uiFont
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: review.staged ? ("v" + String(review.staged.manifest.version || "")) : ""
          color: page.ink3
          font.family: page.monoFont
          font.pixelSize: Style.font.caption
        }
      }

      // Path & SHA-256 in mono well
      Rectangle {
        width: parent.width
        height: digestTxt.implicitHeight + Style.space(14)
        radius: Style.space(6)
        color: page.wellBg
        Text {
          id: digestTxt
          x: Style.space(10); y: Style.space(7)
          width: parent.width - Style.space(20)
          wrapMode: Text.WrapAnywhere
          textFormat: Text.PlainText
          color: page.ink3
          font.family: page.monoFont
          font.pixelSize: Style.font.caption
          text: review.staged ? (review.staged.path + "\nSHA-256  " + review.staged.digest) : ""
        }
      }

      Text {
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: page.ink2
        font.family: page.uiFont
        font.pixelSize: Style.font.bodySmall
        text: review.staged ? page.declarationLines(review.staged.manifest) : ""
      }

      Text {
        visible: !!review.staged && !!review.staged.installed
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: page.ink3
        font.family: page.uiFont
        font.pixelSize: Style.font.caption
        text: visible ? ("Currently installed v" + review.staged.installed.version + "\n" + page.declarationLines(review.staged.installed)) : ""
      }

      Rectangle { width: parent.width; height: 1; color: page.hairline }

      Flow {
        width: parent.width
        spacing: Style.space(8)
        Action { variant: "primary"; text: review.staged && review.staged.installed ? "Update plugin" : "Install plugin"; onClicked: page.bridge.send({ op: "install", digest: review.staged.digest }) }
        Action { variant: "ghost"; text: "Review with AI"; onClicked: page.confirmReview = !page.confirmReview }
        Action { variant: "text"; text: "Open files"; onClicked: Qt.openUrlExternally("file://" + review.staged.directory) }
        Action { variant: "text"; text: "Cancel"; onClicked: page.bridge.send({ op: "cancel" }) }
      }

      Column {
        visible: page.confirmReview
        width: parent.width
        spacing: Style.space(8)
        Text { textFormat: Text.PlainText; text: "Ollama server"; color: page.ink3; font.family: page.uiFont; font.pixelSize: Style.font.caption }
        Input { id: endpoint; text: "http://127.0.0.1:11434"; placeholderText: "http://127.0.0.1:11434"; Accessible.name: "Ollama server URL"; width: parent.width }
        Text {
          width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText; color: page.ink3
          font.family: page.uiFont; font.pixelSize: Style.font.caption
          text: review.staged ? ("Files sent for review: " + review.staged.reviewable.join(", ")) : ""
        }
        Text { textFormat: Text.PlainText; text: "Installed Ollama model"; color: page.ink3; font.family: page.uiFont; font.pixelSize: Style.font.caption }
        Input { id: model; placeholderText: "e.g. qwen2.5-coder:14b"; Accessible.name: "Installed Ollama model"; width: parent.width }
        Action {
          variant: "primary"
          text: page.reviewing ? "Reviewing…" : "Send for review"
          enabled: model.text.trim().length > 0 && !page.reviewing
          onClicked: { page.reviewing = true; page.bridge.send({ op: "review", digest: review.staged.digest, model: model.text.trim(), endpoint: endpoint.text.trim() }) }
        }
        Text {
          visible: !!page.bridge.findings
          width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText; color: page.ink2
          font.family: page.uiFont; font.pixelSize: Style.font.bodySmall
          text: page.bridge.findings
          onTextChanged: if (text.length > 0) page.reviewing = false
        }
      }
    }
  }

  PluginViews { width: parent.width; bridge: page.bridge; ink: page.ink; service: page.service; settings: true }
}
