import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "Plugin" as Plugin
ShellRoot {
  id: host
  TestCase { id: mouseDriver; when: false }
  property var fixtures: ({})
  property string position: "top"
  function face(cell) {
    var face = mouseDriver.findChild(cell, "gridcannon-face")
    var suit = mouseDriver.findChild(cell, "gridcannon-suit")
    return {mapped:cell.QsWindow.window.backingWindowVisible, width:cell.width, height:cell.height, text:cell.text,
            suit:cell.suit, gap:suit.visible ? face.gap : 0, padding:suit.leftPadding, font:suit.font.pixelSize}
  }
  FileView {
    path: Quickshell.shellDir + "/fixtures.json"
    onLoaded: host.fixtures = JSON.parse(text())
  }
  QtObject {
    id: bar
    property color barForeground: Commons.Color.foreground
    property color urgent: Commons.Color.urgent
    property string fontFamily: Style.font.family
    property bool foregroundAnimationEnabled: false
    property string position: host.position
    property bool vertical: position === "left" || position === "right"
    property int barSize: Style.bar.sizeHorizontal
    property var activePopout: null
    property var clickTargets: []
    function requestPopout(owner) { activePopout = owner }
    function releasePopout(owner) { if (activePopout === owner) activePopout = null }
    function hideTooltip(owner) {}
    function showTooltip(owner, text) {}
    function registerClickTarget(target) { clickTargets = clickTargets.concat([target]) }
    function unregisterClickTarget(target) { clickTargets = clickTargets.filter(x => x !== target) }
  }
  PanelWindow {
    id: barWindow
    anchors.top: host.position !== "bottom"
    anchors.bottom: host.position !== "top"
    anchors.left: host.position !== "right"
    anchors.right: host.position !== "left"
    implicitHeight: bar.barSize
    implicitWidth: bar.barSize
    color: Commons.Color.bar.background
    Plugin.BarWidget {
      id: game
      bar: bar
      anchors.centerIn: parent
      width: implicitWidth
      height: implicitHeight
    }
  }
  IpcHandler {
    target: "test"
    function snapshot(): string {
      return JSON.stringify({game:game.game, opened:game.opened, cursor:game.cursor, tool:game.tool, source:game.source, confirmation:game.confirmation, help:game.helpOpen, notice:game.notice, big:game.big, accent:Commons.Color.accent.toString(), foreground:Commons.Color.foreground.toString()})
    }
    function action(id: int): void { game.activate(id) }
    function findItem(name: string): var {
      var item = mouseDriver.findChild(game, name)
      // KeyboardPanel.contentItem is an alias to a list, not a QQuickItem.
      for (var i = 0; !item && i < game.resources.length; ++i) {
        var contents = game.resources[i].contentItem
        if (!contents) continue
        for (var j = 0; !item && j < contents.length; ++j)
          item = mouseDriver.findChild(contents[j], name)
      }
      if (!item) throw new Error("Missing native item " + name)
      return item
    }
    function inks(): string {
      var cells = []
      for (var id = 0; id < 21; id++) {
        var card = game.cardAt(id)
        if (card) cells.push({suit:card.suit, ink:findItem("gridcannon-cell-" + id).labelColor.toString()})
      }
      return JSON.stringify({cells:cells, hand:findItem("gridcannon-hand").color.toString(),
        pending:game.game.pending, neutral:Commons.Color.popups.text.toString()})
    }
    function popup(): string { return JSON.stringify(host.face(findItem("gridcannon-cell-0"))) }
    // Big mode builds its own view in a full-screen overlay window.
    function big(): string {
      for (var i = 0; i < game.resources.length; ++i) {
        var contents = game.resources[i].contentItem
        if (!contents || contents.length !== undefined) continue
        var loader = mouseDriver.findChild(contents, "gridcannon-big")
        if (!loader) continue
        if (!loader.item) return JSON.stringify({mapped:false})
        var card = mouseDriver.findChild(contents, "gridcannon-big-card")
        var result = host.face(mouseDriver.findChild(loader.item, "gridcannon-cell-0"))
        result.card = {width:card.width, height:card.height, screenWidth:contents.width, screenHeight:contents.height}
        return JSON.stringify(result)
      }
      throw new Error("Missing big view")
    }
    // Grabs each card face and the hand line of the view on show into dir, for
    // the smoke to measure the rendered ink. Returns what it grabbed; the PNGs
    // land asynchronously.
    function grabFaces(dir: string): string {
      var view = game.view, shots = []
      function grab(item, name, extra) {
        var shot = {name:name, file:dir + "/" + name + ".png", width:item.width, height:item.height,
                    dpr:item.QsWindow.window.devicePixelRatio}
        for (var key in extra) shot[key] = extra[key]
        item.grabToImage(function(result) { result.saveToFile(shot.file) })
        shots.push(shot)
      }
      function card(face, name) {
        var suit = mouseDriver.findChild(face, "gridcannon-suit")
        if (!suit.visible) return
        grab(face, name, {rank:face.rank, suit:face.suit, rankWidth:mouseDriver.findChild(face, "gridcannon-rank").width,
                          suitWidth:suit.width, optical:(face.opticalCentres || {})[face.suit] ?? .5,
                          shift:suit.y, rankCentre:face.rankCentre, suitCentre:face.suitCentre})
      }
      for (var id = 0; id < 21; id++) {
        var cell = mouseDriver.findChild(view, "gridcannon-cell-" + id)
        if (cell && cell.visible) card(mouseDriver.findChild(cell, "gridcannon-face"), "cell-" + id)
      }
      var hand = mouseDriver.findChild(view, "gridcannon-hand")
      card(hand, "hand")
      var status = mouseDriver.findChild(view, "gridcannon-status"), counts = []
      for (var i = 0; i < status.children.length; i++)
        if (status.children[i].objectName === "gridcannon-count") counts.push(status.children[i].x)
      grab(status, "status", {counts:counts})
      return JSON.stringify(shots)
    }
    // Where the bar widget sits in its window (the bar spans the output's top
    // edge), for the smoke to find its icon in a compositor screenshot.
    function barWidget(): string {
      var at = game.mapToItem(null, 0, 0), mark = mouseDriver.findChild(game, "gridcannon-mark")
      return JSON.stringify({x:at.x, y:at.y, width:game.width, height:game.height,
                             dpr:game.QsWindow.window.devicePixelRatio, span:mark ? mark.span : 0})
    }
    function text(value: string): void { game.shortcut(value) }
    function click(id: int): void {
      var item = findItem("gridcannon-cell-" + id)
      mouseDriver.mouseClick(item, item.width/2, item.height/2)
    }
    function fixture(name: string): void {
      game.game = JSON.parse(JSON.stringify(host.fixtures[name]))
      game.cancelSelection(); game.confirmation = ""; game.helpOpen = false; game.cursor = 21
    }
    function theme(name: string): void {
      Commons.Color.shellValues = ({})
      if (name === "light") {
        Commons.Color.background = "#fafafa"; Commons.Color.foreground = "#202020"; Commons.Color.accent = "#7a267e"; Commons.Color.muted = "#656565"
      } else {
        Commons.Color.background = "#12171d"; Commons.Color.foreground = "#e0e6eb"; Commons.Color.accent = name === "mono" ? "#e0e6eb" : "#5de4c7"; Commons.Color.muted = "#8a9ba8"
      }
    }
    function orientation(name: string): void { host.position = name }
    function scale(value: int): void { Style.fontBaseSize = value }
  }
}
