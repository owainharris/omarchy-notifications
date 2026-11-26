import QtQuick 6.11
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons

Column {
  id: page
  required property var bridge
  required property color ink
  spacing: 8
  property string confirmRemove: ""
  property bool confirmReview: false
  function declarations(manifest) {
    var lines = []
    if (manifest.entrypoint) lines.push("Runs " + manifest.entrypoint)
    for (var rule of manifest.rules)
      lines.push("When " + (Object.keys(rule.match).map(k => k + " = " + rule.match[k]).join(", ") || "any notification") +
                 ": " + Object.keys(rule.decide).map(k => k + " = " + rule.decide[k]).join(", "))
    for (var group of ["views","commands","settings"])
      for (var item of manifest[group]) lines.push(group + ": " + item.label)
    return lines.join("\n")
  }
  component Action: PluginButton { ink: page.ink }
  component Input: TextField {
    maximumLength: 4096
    color: page.ink
    placeholderTextColor: Util.alpha(page.ink,.65)
    background: Rectangle {
      color: Util.alpha(page.ink,.06)
      radius: Style.space(5)
      border.color: Util.alpha(page.ink,.3)
    }
  }
  component Check: CheckBox {
    palette.windowText: page.ink
    palette.text: page.ink
    palette.buttonText: page.ink
  }
  component Copy: Text {
    font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
    width: parent.width; color: page.ink; textFormat: Text.PlainText; wrapMode: Text.Wrap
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
  Action { text: "Import plugin…"; enabled: !picker.running; onClicked: { page.confirmReview = false; picker.running = true } }
  Copy { text: page.bridge.pending; visible: !!text }
  Action { text: "Retry cleanup"; visible: !!page.bridge.pending; onClicked: page.bridge.send({op:"retry"}) }
  Copy { text: page.bridge.status; visible: !!text }
  Column {
    id: review
    property var staged: page.bridge.review
    width: parent.width; spacing: 6; visible: !!staged
    Copy { text: review.staged ? review.staged.manifest.name + "  " + review.staged.manifest.version : ""; font.bold: true }
    Copy { text: review.staged ? review.staged.path + "\nSHA-256  " + review.staged.digest : "" }
    Copy { text: review.staged ? "Package declarations\n" + page.declarations(review.staged.manifest) : "" }
    Copy { visible: !!review.staged && !!review.staged.installed; text: visible ? "Currently installed\n" + review.staged.installed.version + "\n" + page.declarations(review.staged.installed) : "" }
    Copy { text: "Installing gives this plugin full access to your desktop account. It can read your files, run programs and change desktop settings." }
    Flow {
      width: parent.width; spacing: 5
      Action { text: review.staged && review.staged.installed ? "Update" : "Install"; onClicked: page.bridge.send({op:"install",digest:review.staged.digest}) }
      Action { text: "Open staged files"; onClicked: Qt.openUrlExternally("file://" + review.staged.directory) }
      Action { text: "Review with AI"; onClicked: page.confirmReview = true }
      Action { text: "Cancel"; onClicked: page.bridge.send({op:"cancel"}) }
    }
    Column {
      visible: page.confirmReview; width: parent.width
      Input { id: endpoint; text: "http://127.0.0.1:11434"; placeholderText: "Ollama server"; width: parent.width }
      Copy { text: review.staged ? "Send these files to " + endpoint.text + ": " + review.staged.reviewable.join(", ") : "" }
      Input { id: model; placeholderText: "Installed Ollama model"; width: parent.width }
      Action { text: "Send for review"; enabled: !!model.text; onClicked: page.bridge.send({op:"review",digest:review.staged.digest,model:model.text,endpoint:endpoint.text}) }
      Copy { text: page.bridge.findings }
    }
  }
  Repeater {
    model: page.bridge.rows
    delegate: Column {
      id: installed
      required property var modelData
      required property int index
      readonly property string owner: modelData.manifest.id
      width: parent.width; spacing: 5
      Rectangle { width: parent.width; height: 1; color: Util.alpha(page.ink,.2) }
      Copy { font.bold: true; text: installed.modelData.manifest.name + "  " + installed.modelData.manifest.version }
      Copy { text: installed.modelData.error || (installed.modelData.enabled ? "Enabled" : "Disabled") }
      Copy {
        visible: !!text
        text: {
          var winners = []
          for (var entry of page.bridge.service.entries.slice(0,25)) {
            var owners = (entry.pluginDecision || {}).ownerIds || {}
            var keys = Object.keys(owners).filter(k => owners[k] === installed.owner)
            var description = entry.app + ": " + keys.join(", ")
            if (keys.length && !winners.includes(description)) winners.push(description)
          }
          return winners.length ? "Applied to recent notifications\n" + winners.join("\n") : ""
        }
      }
      Copy { visible: !!text; text: installed.modelData.manifest.rules.map(r => JSON.stringify(r.match) + " → " + JSON.stringify(r.decide)).join("\n") }
      Flow {
        spacing: 5
        width: parent.width
        Action { text: installed.modelData.enabled ? "Disable" : "Enable"; onClicked: page.bridge.manage("toggle",installed.owner) }
        Action { text: "Restart"; visible: !!installed.modelData.error; onClicked: page.bridge.manage("restart",installed.owner) }
        Action { text: "Move up"; enabled: installed.index > 0; onClicked: page.bridge.manage("move",installed.owner,{delta:-1}) }
        Action { text: "Move down"; enabled: installed.index+1 < page.bridge.rows.length; onClicked: page.bridge.manage("move",installed.owner,{delta:1}) }
        Action { text: "Remove…"; onClicked: page.confirmRemove = installed.owner }
      }
      Check { text: "Automatic approval access"; checked: installed.modelData.approval; onClicked: page.bridge.manage("approval",installed.owner,{enabled:checked}) }
      Repeater {
        model: installed.modelData.manifest.settings
        delegate: Column {
          required property var modelData
          width: parent.width
          Copy { text: parent.modelData.label }
          Input { visible: parent.modelData.type === "text"; text: String(installed.modelData.values[parent.modelData.id]); onEditingFinished: page.bridge.manage("setting",installed.owner,{key:parent.modelData.id,value:text}) }
          Check { visible: parent.modelData.type === "toggle"; checked: installed.modelData.values[parent.modelData.id] === true; onClicked: page.bridge.manage("setting",installed.owner,{key:parent.modelData.id,value:checked}) }
        }
      }
      Column {
        visible: page.confirmRemove === installed.owner; width: parent.width
        Copy { text: "Remove this plugin, its settings and its data? Direct file edits and other changes made outside WatchOut may remain." }
        Row {
          Action { text: "Remove plugin"; onClicked: { page.bridge.manage("remove",installed.owner); page.confirmRemove = "" } }
          Action { text: "Keep plugin"; onClicked: page.confirmRemove = "" }
        }
      }
    }
  }
  PluginViews { width: parent.width; bridge: page.bridge; ink: page.ink; settings: true }
}
