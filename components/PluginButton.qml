import QtQuick 6.11
import QtQuick.Controls
import qs.Commons

Button {
  id: control
  required property color ink
  leftPadding: Style.space(10)
  rightPadding: Style.space(10)
  topPadding: Style.space(6)
  bottomPadding: Style.space(6)
  opacity: enabled ? 1 : 0.42
  contentItem: Text {
    text: control.text
    textFormat: Text.PlainText
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    color: control.ink
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }
  background: Rectangle {
    radius: Style.space(5)
    color: Util.alpha(control.ink,control.down ? .17 : control.hovered ? .11 : .05)
    border.width: control.visualFocus ? 2 : 1
    border.color: Util.alpha(control.ink,control.visualFocus ? .75 : .24)
  }
}
