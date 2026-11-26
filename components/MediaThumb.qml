import QtQuick 6.11
import QtQuick.Effects
import Quickshell
import qs.Commons
import "../lib/Policy.js" as Policy

Item {
  required property var entry
  required property var service
  signal activated()
  property var sources: [entry.mediaLive, Policy.localImageUrl(entry.mediaThumb), Policy.localImageUrl(entry.mediaFile)].filter(Boolean)
  property int failed: 0
  onSourcesChanged: failed = 0
  readonly property bool hasSource: !!sources[failed] && photo.status !== Image.Error
  Image {
    id: photo
    anchors.fill: parent
    source: parent.sources[parent.failed] || ""
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    cache: false
    smooth: true
    sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
    onStatusChanged: {
      if (status === Image.Error && parent.failed + 1 < parent.sources.length) parent.failed++
      if (status === Image.Ready && photo.Window.window && photo.Window.window.visible && !entry.mediaThumb && entry.mediaLive && String(source) === entry.mediaLive)
        service.cacheThumb(entry.key, photo)
    }
    layer.enabled: true
    layer.effect: MultiEffect { maskEnabled: true; maskSource: mask }
  }
  Rectangle { id: mask; anchors.fill: parent; radius: Style.space(8); visible: false; layer.enabled: true }
  MouseArea {
    anchors.fill: parent
    onClicked: {
      activated()
    }
  }
}
