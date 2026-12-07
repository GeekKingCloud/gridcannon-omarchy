import QtQuick
import qs.Commons

// A card's rank and suit with a small gap between them that grows with the
// type, so a "9" and its "♥" stay close but never touch at any size or
// monitor scale. Suit glyphs differ in side bearing and some draw wider than
// their advance (♥ in JetBrains Mono), so the gap is measured to the inked
// glyph and the suit's box covers all of it.
Row {
  id: root
  property string rank: ""
  property string suit: ""
  property string suffix: ""
  property color color
  property int pixelSize: Style.font.body
  // Leave room for the suit and suffix; only the rank elides.
  property real maxWidth: Infinity
  readonly property real naturalWidth: rankText.implicitWidth + suitText.width + suffixText.width
  readonly property int gap: Math.max(1, Math.round(pixelSize * 0.2))

  TextMetrics {
    id: suitMetrics
    font: suitText.font
    text: suitText.text
  }
  Text {
    id: rankText
    objectName: "gridcannon-rank"
    width: Math.max(0, Math.min(implicitWidth, root.maxWidth - suitText.width - suffixText.width))
    text: root.rank
    color: root.color
    font.family: Style.font.family
    font.pixelSize: root.pixelSize
    elide: Text.ElideRight
  }
  Text {
    id: suitText
    objectName: "gridcannon-suit"
    visible: text !== ""
    leftPadding: visible ? Math.max(1, root.gap - Math.round(suitMetrics.tightBoundingRect.x)) : 0
    width: visible ? leftPadding + Math.ceil(Math.max(suitMetrics.advanceWidth,
                                                      suitMetrics.tightBoundingRect.x + suitMetrics.tightBoundingRect.width)) : 0
    text: root.suit
    color: root.color
    font.family: Style.font.family
    font.pixelSize: root.pixelSize
  }
  Text {
    id: suffixText
    visible: text !== ""
    width: visible ? implicitWidth : 0
    text: root.suffix
    color: root.color
    font.family: Style.font.family
    font.pixelSize: root.pixelSize
  }
}
