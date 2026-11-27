import QtQuick 6.11
import QtQuick.Controls
import qs.Commons

Button {
  id: control
  required property color ink
  property var service: null
  property string variant: "neutral" // primary | neutral | ghost | dangerSoft | text
  readonly property color bgFill: {
    if (variant === "primary") return service ? service.accentInk : ink
    if (variant === "dangerSoft") return service ? service.dangerSoft : Util.alpha(ink, 0.12)
    if (variant === "text" || variant === "ghost") return "transparent"
    return service ? service.selectedSurface : Util.alpha(ink, 0.08)
  }
  readonly property color fgColor: {
    if (variant === "primary") return service ? service.onAccent : Commons.Color.background
    if (variant === "dangerSoft") return service ? service.dangerInk : ink
    if (variant === "text") return service ? service.ink2 : Util.alpha(ink, 0.72)
    return service ? service.ink : ink
  }
  activeFocusOnTab: true
  implicitHeight: Style.space(28)
  leftPadding: Style.space(12)
  rightPadding: Style.space(12)
  opacity: enabled ? 1 : 0.45
  Accessible.name: text
  contentItem: Text {
    textFormat: Text.PlainText
    text: control.text
    color: control.fgColor
    font.family: control.service ? control.service.uiFont : "Adwaita Sans"
    font.pixelSize: Style.font.bodySmall
    font.weight: control.variant === "primary" ? Font.DemiBold : Font.Medium
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
  }
  background: Rectangle {
    radius: Style.space(7)
    color: control.hovered ? Qt.tint(control.bgFill, Util.alpha(control.ink, 0.06)) : control.bgFill
    border.width: control.activeFocus ? 2 : (control.variant === "ghost" ? 1 : 0)
    border.color: control.activeFocus ? (control.service ? Util.alpha(control.service.accentInk, 0.65) : control.ink)
      : (control.service ? control.service.borderLine : Util.alpha(control.ink, 0.14))
  }
}
