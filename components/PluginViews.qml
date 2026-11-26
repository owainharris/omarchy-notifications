import QtQuick 6.11
import QtQuick.Controls
import Quickshell

Column {
  id: root
  required property var bridge
  required property color ink
  property bool settings: false
  Repeater {
    model: root.bridge ? root.bridge.rows.filter(r => root.bridge.active(r)) : []
    delegate: Column {
      id: plugin
      required property var modelData
      width: parent.width
      Repeater {
        model: plugin.modelData.manifest.views.filter(v => (v.type === "settings") === root.settings)
        delegate: Column {
          required property var modelData
          width: parent.width
          Image {
            visible: !!parent.modelData.asset
            width: 36; height: visible ? 36 : 0
            source: visible ? "file://" + plugin.modelData.directory + "/" + parent.modelData.asset : ""
            fillMode: Image.PreserveAspectFit
          }
          Text {
            visible: !parent.modelData.command || parent.modelData.type !== "button"
            color: root.ink; textFormat: Text.PlainText; text: parent.modelData.label
          }
          Text {
            width: parent.width; color: root.ink; wrapMode: Text.Wrap; textFormat: Text.PlainText
            text: ((root.bridge.viewModels[plugin.modelData.session] || {})[parent.modelData.id] || {}).text || ""
            visible: !!text
          }
          PluginButton {
            ink: root.ink
            visible: !!parent.modelData.command
            text: (plugin.modelData.manifest.commands.find(c => c.id === parent.modelData.command) || {}).label || ""
            onClicked: root.bridge.manage("command",plugin.modelData.manifest.id,{command:parent.modelData.command})
          }
        }
      }
    }
  }
}
