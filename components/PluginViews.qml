import QtQuick 6.11
import QtQuick.Controls
import Quickshell
import qs.Commons

Column {
  id: root
  required property var bridge
  required property color ink
  property var service: bridge ? bridge.service : null
  property bool settings: false
  readonly property string uiFont: service ? service.uiFont : "Adwaita Sans"
  readonly property color ink2: service ? service.ink2 : Util.alpha(ink, 0.72)
  readonly property color cardBg: service ? service.cardSurface : Util.alpha(ink, 0.04)
  readonly property color hairline: service ? service.hairline : Util.alpha(ink, 0.08)
  spacing: Style.space(8)

  Repeater {
    model: root.bridge ? root.bridge.rows.filter(r => root.bridge.active(r)) : []
    delegate: Column {
      id: plugin
      required property var modelData
      width: parent.width
      spacing: Style.space(8)
      Repeater {
        model: plugin.modelData.manifest.views.filter(v => (v.type === "settings") === root.settings)
        delegate: Rectangle {
          id: viewCard
          required property var modelData
          readonly property var cmdObj: modelData.command
            ? plugin.modelData.manifest.commands.find(c => c.id === modelData.command) : null
          readonly property string bodyText: ((root.bridge.viewModels[plugin.modelData.session] || {})[modelData.id] || {}).text || ""
          width: parent.width
          height: viewCol.implicitHeight + Style.space(20)
          radius: Style.space(10)
          color: root.cardBg
          border.width: 1
          border.color: root.hairline
          Column {
            id: viewCol
            x: Style.space(14)
            y: Style.space(10)
            width: parent.width - Style.space(28)
            spacing: Style.space(6)
            Row {
              width: parent.width
              spacing: Style.space(8)
              Image {
                visible: !!viewCard.modelData.asset
                width: Style.space(28)
                height: visible ? width : 0
                sourceSize.width: width
                sourceSize.height: height
                asynchronous: true
                source: visible ? "file://" + plugin.modelData.directory + "/" + viewCard.modelData.asset : ""
                fillMode: Image.PreserveAspectFit
                Accessible.ignored: true
              }
              Text {
                visible: !viewCard.modelData.command || viewCard.modelData.type !== "button"
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - (viewCard.modelData.asset ? Style.space(36) : 0)
                elide: Text.ElideRight
                color: root.ink
                textFormat: Text.PlainText
                font.family: root.uiFont
                font.pixelSize: Style.font.body
                font.weight: Font.Medium
                text: String(viewCard.modelData.label || "")
              }
            }
            Text {
              width: parent.width
              color: root.ink2
              wrapMode: Text.Wrap
              textFormat: Text.PlainText
              font.family: root.uiFont
              font.pixelSize: Style.font.bodySmall
              text: viewCard.bodyText
              visible: text.length > 0
            }
            PluginButton {
              ink: root.ink
              service: root.service
              visible: !!viewCard.cmdObj && String(viewCard.cmdObj.label || "").length > 0
              text: viewCard.cmdObj ? String(viewCard.cmdObj.label || "") : ""
              onClicked: root.bridge.manage("command", plugin.modelData.manifest.id, { command: viewCard.modelData.command })
            }
          }
        }
      }
    }
  }
}
