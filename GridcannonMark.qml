import QtQuick
import Quickshell
import qs.Commons as Commons

// The Grid Cannon mark: the 3x3 board as outlined squares, the centre one in
// the accent colour, in a 12-unit box (a bar icon's size).
//
// Every line, cell and gap is a whole number of device pixels at the screen's
// own scale, and the mark's origin snaps to the pixel grid, so all nine
// squares close on a scale-1 monitor as on a 1.5x laptop panel. A fixed design
// scaled to fit (the old 16-unit grid drawn at 12) put 0.75 px lines on half
// pixels, and the renderer dropped some squares' sides.
Item {
  id: root
  objectName: "gridcannon-mark"

  property color color: Commons.Color.foreground
  property color centreColor: Commons.Color.accent

  // Device pixels per logical pixel: the window's real (possibly fractional)
  // ratio. Qt's Screen ratio is a whole number at fractional scales.
  readonly property real dpr: {
    var w = root.QsWindow ? root.QsWindow.window : null
    var r = w && w.devicePixelRatio > 0 ? w.devicePixelRatio : Screen.devicePixelRatio
    return r > 0 ? r : 1
  }

  // The box's origin in device pixels, and device pixels per unit. Reading
  // every ancestor's geometry makes this re-run whenever the bar moves the
  // icon, so the squares stay on the pixel grid.
  readonly property var placement: {
    for (var it = box; it; it = it.parent) {
      it.x; it.y; it.width; it.height; it.scale
    }
    var a = box.mapToItem(null, 0, 0)
    var b = box.mapToItem(null, 12, 0)
    var s = (b.x - a.x) / 12 * root.dpr
    return { x: a.x * root.dpr, y: a.y * root.dpr, scale: s > 0 ? s : root.dpr }
  }

  // Applied one event-loop turn later, outside the bar's own bounds pass: the
  // bar sizes the icon from its bounds, so reading position while it measures
  // would be a binding loop. Before layout the box is near zero size; leave
  // the mark unshifted until it is real.
  property real devScale: dpr
  property real snapX: 0
  property real snapY: 0

  onPlacementChanged: Qt.callLater(root.remeasure)
  Component.onCompleted: Qt.callLater(root.remeasure)

  function remeasure() {
    var p = placement
    if (!(p.scale > 0.25)) {
      snapX = 0
      snapY = 0
      return
    }
    devScale = p.scale
    snapX = (Math.round(p.x) - p.x) / p.scale
    snapY = (Math.round(p.y) - p.y) / p.scale
  }

  // The layout in device pixels. The ink stays a pixel short of the box, so
  // it always fits: 1x 3 px cells, 1 px gaps (11 of 12); 1.5x 4 px cells,
  // 2 px gaps (16 of 18); 2x 6 px cells, 2 px gaps, 2 px lines (22 of 24).
  readonly property int span: Math.max(3, Math.round(12 * devScale))
  readonly property int line: Math.max(1, Math.floor(devScale + 0.01))
  readonly property int gap: Math.max(line, Math.floor((span - 1) / 8))
  readonly property int cell: Math.max(2 * line + 1, Math.floor((span - 1 - 2 * gap) / 3))
  readonly property int inset: Math.max(0, Math.floor((span - 3 * cell - 2 * gap) / 2))

  Item {
    id: box

    width: 12
    height: 12
    // Never 0, even before layout: the bar measures icon bounds through this
    // scale, and a zero-scale start leaves those bounds empty.
    scale: Math.max(0.01, Math.min(root.width, root.height) / 12)
    transformOrigin: Item.TopLeft
    x: (root.width - 12 * scale) / 2
    y: (root.height - 12 * scale) / 2

    Item {
      // Shifts the whole mark by under a device pixel so its origin lands on
      // the pixel grid. The transparent box gives the bar a fixed 12x12 ink
      // box to size and centre from, whatever the shift.
      width: 12
      height: 12
      transform: Translate {
        x: root.snapX
        y: root.snapY
      }

      Rectangle {
        width: 12
        height: 12
        color: "transparent"
      }

      Repeater {
        model: 9

        Item {
          id: square
          required property int index
          readonly property color ink: index === 4 ? root.centreColor : root.color
          readonly property real stroke: root.line / root.devScale
          x: (root.inset + index % 3 * (root.cell + root.gap)) / root.devScale
          y: (root.inset + Math.floor(index / 3) * (root.cell + root.gap)) / root.devScale
          width: root.cell / root.devScale
          height: width

          // Four filled sides, not a bordered Rectangle: on Qt 6.11 (the
          // v4.0.4 smoke at 1.5x) a bordered one here drew as a solid square.
          Rectangle { width: parent.width; height: square.stroke; color: square.ink }
          Rectangle { y: parent.height - square.stroke; width: parent.width; height: square.stroke; color: square.ink }
          Rectangle { y: square.stroke; width: square.stroke; height: parent.height - 2 * square.stroke; color: square.ink }
          Rectangle {
            x: parent.width - square.stroke
            y: square.stroke
            width: square.stroke
            height: parent.height - 2 * square.stroke
            color: square.ink
          }
        }
      }
    }
  }
}
