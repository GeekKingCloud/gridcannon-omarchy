import QtQuick
import Quickshell
import qs.Commons

// A card's rank and suit with a small gap between them that grows with the
// type, so a "9" and its "♥" stay close but never touch at any size or
// monitor scale. Suit glyphs differ in side bearing and some draw wider than
// their advance (♥ in JetBrains Mono), so the gap is measured to the inked
// glyph and the suit's box covers all of it.
//
// The suit is centred on the rank by eye, not by baseline: most monospace
// fonts lack ♠ ♣ ♦, and their fallback glyphs sit low and hang below the
// baseline. The suit's optical centre goes on the middle of a lining figure,
// so every rank (6, 10, Q) carries its suit at the same height.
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

  // Where the eye puts a suit's centre, as a fraction of its inked height from
  // the top: halfway between the ink box's middle and the shape's centre of
  // mass, which is alike across fonts (a spade's weight sits low in its broad
  // lobes, a heart's high in its bowls). Other marks use the box's middle.
  readonly property var opticalCentres: ({"♠": 0.525, "♥": 0.44, "♣": 0.51, "♦": 0.5})
  // Middle of a lining figure's ink, from the rank's top.
  readonly property real rankCentre: rankText.baselineOffset + (figureInk.tightBoundingRect.y
                                     + figureInk.tightBoundingRect.height / 2) / inkScale
  // The suit's optical centre, from its own top.
  readonly property real suitCentre: suitText.baselineOffset + (suitInk.tightBoundingRect.y
                                     + suitInk.tightBoundingRect.height * (opticalCentres[suit] ?? 0.5)) / inkScale
  // Snap to whole device pixels so glyphs stay crisp on fractional scales.
  readonly property real devicePixelRatio: QsWindow.window ? QsWindow.window.devicePixelRatio : 1
  readonly property real suitShift: Math.round((rankCentre - suitCentre) * devicePixelRatio) / devicePixelRatio

  // Ink boxes at the type's own size are whole hinted pixels, up to a pixel
  // off; measure the outlines unhinted at a large size and scale down.
  readonly property int inkScale: 16
  TextMetrics {
    id: figureInk
    font.family: rankText.font.family
    font.pixelSize: root.pixelSize * root.inkScale
    font.hintingPreference: Font.PreferNoHinting
    text: "0"
  }
  TextMetrics {
    id: suitInk
    font.family: suitText.font.family
    font.pixelSize: root.pixelSize * root.inkScale
    font.hintingPreference: Font.PreferNoHinting
    text: root.suit
  }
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
    // A Row places x only; y is free to centre the suit.
    y: visible ? root.suitShift : 0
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
