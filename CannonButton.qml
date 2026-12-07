import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BorderSurface {
  id: root
  property string text: ""
  // Card faces set the suit (and a defeated royal's mark) apart: CardFace.
  property string suit: ""
  property string suffix: ""
  property color labelColor: Commons.Color.popups.text
  property string detail: ""
  property bool legal: true
  property bool selected: false
  property bool marked: false
  property bool quiet: false
  // Big mode scales the whole button, type included.
  property real zoom: 1
  readonly property int bodySize: Math.round(Style.font.body * zoom)
  signal activated()
  implicitWidth: Math.ceil(face.naturalWidth) + Math.round(Style.space(18) * zoom)
  implicitHeight: Math.round(Style.space(30) * zoom)
  color: selected || mouse.containsMouse ? Style.hoverFill : "transparent"
  borderSpec: Border.flat(selected || legal ? Commons.Color.accent : Commons.Color.muted, Style.spacing.hairline)
  opacity: quiet ? 0.55 : 1
  radius: Style.cornerRadius
  Accessible.role: Accessible.Button
  Accessible.name: text + suit + suffix + ". " + detail
  Accessible.description: legal ? "Available" : "Unavailable"
  Accessible.onPressAction: if (root.legal) root.activated()
  Column {
    anchors.centerIn: parent
    width: parent.width - Math.round(Style.space(6) * root.zoom)
    spacing: Math.round(Style.space(2) * root.zoom)
    CardFace {
      id: face
      objectName: "gridcannon-face"
      anchors.horizontalCenter: parent.horizontalCenter
      maxWidth: parent.width
      rank: (root.selected ? "› " : root.marked ? "• " : "") + root.text
      suit: root.suit
      suffix: root.suffix
      color: root.labelColor
      pixelSize: root.bodySize
    }
    Text {
      width: parent.width
      visible: text !== ""
      text: root.detail
      color: Commons.Color.muted
      font.family: Style.font.family
      font.pixelSize: Math.round(Style.font.caption * root.zoom)
      horizontalAlignment: Text.AlignHCenter
      elide: Text.ElideRight
    }
  }
  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: root.legal ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: if (root.legal) root.activated()
  }
}
