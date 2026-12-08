import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "engine.mjs" as Engine

Panel {
  id: root
  moduleName: "geekkingcloud.gridcannon"
  ipcTarget: "geekkingcloud.gridcannon"
  manageIpc: false
  function quitGame() { close(); quitProcess.running = true }
  IpcHandler {
    target: "geekkingcloud.gridcannon"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function quit(): void { root.quitGame() }
    function isOpen(): string { return root.opened ? "true" : "false" }
    function toggleBig(): void { root.toggleBig() }
    function isBig(): string { return root.big ? "true" : "false" }
  }
  Process {
    id: quitProcess
    command: ["omarchy", "plugin", "disable", "geekkingcloud.gridcannon"]
  }
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  // The session outlives the popup, but not shell reload/plugin removal.
  property var game: Engine.createGame("revised")
  property string tool: ""
  property int source: -1
  property int cursor: 21
  property string notice: ""
  property string confirmation: ""
  property bool helpOpen: false
  property bool confirmYes: false
  // Big mode: the same game in a large centred panel instead of the bar popup.
  // It survives closing, so the game reopens the size it was left at.
  property bool big: false
  // The game view on show, compact or big; each window builds its own.
  readonly property Item view: big ? bigLoader.item : compactLoader.item
  function toggleBig() { big = !big; Qt.callLater(revealCursor) }
  function scrollTop() { if (view) view.flick.contentY = 0 }
  onConfirmationChanged: { confirmYes = false; scrollTop() }
  onHelpOpenChanged: scrollTop()
  onCursorChanged: Qt.callLater(revealCursor)
  readonly property var board: [-1,9,10,11,-1,20,0,1,2,12,19,3,4,5,13,18,6,7,8,14,-1,17,16,15,-1]
  readonly property var actions: ["Draw", "Keep deal", "Extract", "Reassign", "Hard reset", "Recycle", "New", "Mode", "Rules", "Cancel"]
  readonly property bool playing: game.status === "playing"

  function send(action) {
    try {
      game = Engine.act(game, action)
      tool = ""; source = -1; notice = ""
      return true
    } catch(e) { notice = e.message; return false }
  }
  function available(id) {
    if (id >= 27 && id <= 29) return true
    if (id === 30) return tool !== ""
    if (!playing) return false
    if (id < 9) {
      if (game.stage === "mulligan") return true
      if (tool === "extract" || tool === "reset" || tool === "refill") return game.grid[id].length > 0
      if (tool === "move") return source < 0 ? game.grid[id].length > 0 : id !== source && Engine.placements(game, Engine.top(game.grid[source])).includes(id)
      return Engine.placements(game).includes(id) && game.stage === "play"
    }
    if (id < 21) return Engine.royal(game.pending) ? Engine.royalSlots(game).includes(id - 9) : Engine.armourSlots(game).includes(id - 9)
    if (id === 21) return game.stage === "play" && !game.pending && game.deck.length > 0
    if (id === 22) return game.stage === "mulligan"
    if (id === 23 || id === 24) return game.mode === "revised" && game.stage === "play" && game.ploys.some(c => c.rank === (id === 23 ? 1 : 0))
    if (id === 25) return game.mode === "classic" && game.stage === "play" && !!game.pending && !Engine.royal(game.pending) && !Engine.placements(game).length
    if (id === 26) return game.mode === "classic" && game.stage === "play" && !game.pending && !game.deck.length
    return false
  }
  function activate(id) {
    if (confirmation || helpOpen || !available(id)) return
    cursor = id
    if (id < 9) {
      if (game.stage === "mulligan") send({type:"replace", index:id})
      else if (tool === "move" && source < 0) { source = id; notice = "Reassign: choose a different legal destination." }
      else send({type:tool || "place", index:id, from:source})
    } else if (id < 21) send({type:Engine.royal(game.pending) ? "royal" : "armour", index:id-9})
    else if (id === 21) send({type:"draw"})
    else if (id === 22) send({type:"keep"})
    else if (id < 27) {
      tool = ["extract","move","reset","refill"][id-23]; source = -1
      notice = tool === "move" ? "Reassign: choose the source stack." : "Choose a stack. Escape cancels."
    } else if (id === 27) confirmation = game.mode
    else if (id === 28) confirmation = game.mode === "revised" ? "classic" : "revised"
    else if (id === 29) helpOpen = true
    else cancelSelection()
  }
  function cancelSelection() { tool = ""; source = -1; notice = "" }
  function confirmNew() {
    game = Engine.createGame(confirmation)
    confirmation = ""; cancelSelection(); cursor = 21
  }
  function dismissLayer() {
    if (confirmation) confirmation = ""
    else if (helpOpen) helpOpen = false
    else if (tool) cancelSelection()
    else close()
  }
  function tab(delta) {
    if (confirmation) { confirmYes = !confirmYes; return }
    if (helpOpen) return
    for (var i = 0; i < 31; i++) {
      cursor = (cursor + delta + 31) % 31
      if (available(cursor)) break
    }
  }
  function move(dx, dy) {
    if (confirmation) { confirmYes = !confirmYes; return }
    if (helpOpen) {
      if (view) view.flick.contentY = Math.max(0, Math.min(view.flick.contentHeight - view.flick.height, view.flick.contentY + (dy || dx) * Style.space(40) * view.zoom))
      return
    }
    if (cursor >= 21) { tab(dx || dy); return }
    var pos = board.indexOf(cursor), next = pos + dx + dy * 5
    if (next >= 0 && next < 25 && board[next] >= 0 && (!dx || Math.floor(pos/5) === Math.floor(next/5))) cursor = board[next]
  }
  function shortcut(text) {
    if (text === "f" || text === "F") { toggleBig(); return }
    if (confirmation) { if (text.toLowerCase() === "y") confirmNew(); return }
    if (helpOpen) return
    if (/^[1-9]$/.test(text)) activate(Number(text)-1)
    else if (text === "d" || text === "D") activate(21)
    else if (text === "n" || text === "N") activate(27)
    else if (text === "?") activate(29)
  }
  function revealCursor() {
    if (!view) return
    var item = cursor < 21 ? view.cells.itemAt(board.indexOf(cursor)) : view.buttons.itemAt(cursor-21)
    if (!item || !item.visible || confirmation || helpOpen) return
    var flick = view.flick
    var y = item.mapToItem(flick.contentItem, 0, 0).y
    if (y < flick.contentY) flick.contentY = y
    else if (y + item.height > flick.contentY + flick.height) flick.contentY = y + item.height - flick.height
  }
  function cardText(id) {
    if (id < 9) return Engine.rankLabel(Engine.top(game.grid[id]))
    var royal = game.royals[id-9]
    return royal ? Engine.rankLabel(royal.card) : "·"
  }
  function cardSuit(id) {
    return id >= 0 ? Engine.suitLabel(cardAt(id)) : ""
  }
  function cardSuffix(id) {
    var royal = id >= 9 ? game.royals[id-9] : null
    return royal && royal.dead ? " ×" : ""
  }
  function cardAt(id) {
    if (id < 0) return null
    if (id < 9) return Engine.top(game.grid[id])
    var royal = game.royals[id-9]
    return royal ? royal.card : null
  }
  function cardInk(card) {
    // Theme red, not the selection accent; black suits use readable theme ink.
    if (!card || Engine.color(card) !== "red") return Commons.Color.popups.text
    var dark = Commons.Color.popups.background.hslLightness < 0.5
    return Qt.hsla(Commons.Color.urgent.hslHue, Math.max(0.55, Commons.Color.urgent.hslSaturation),
                   dark ? Math.max(0.68, Commons.Color.urgent.hslLightness) : Math.min(0.42, Commons.Color.urgent.hslLightness), 1)
  }
  function cardDetail(id) {
    if (id < 9) return (id+1) + " · " + game.grid[id].length + (game.grid[id].length === 1 ? " card" : " cards")
    var r = game.royals[id-9]
    return r ? (r.dead ? "defeated" : Engine.damage(game,id-9) + " / " + (r.card.rank+r.armour) + (r.armour ? " +armour" : "")) : Engine.slotNames[id-9]
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: "Grid Cannon · left click play · right click quit"
    onPressed: function(code) {
      if (code === Qt.LeftButton) root.toggle()
      else if (code === Qt.RightButton) root.quitGame()
    }
    iconComponent: Component {
      Grid {
        columns: 3
        spacing: 2
        Repeater {
          model: 9
          Rectangle {
            required property int index
            width: (button.opticalSize-4)/3
            height: width
            color: "transparent"
            border.width: 1
            border.color: index === 4 ? Commons.Color.accent : root.barForeground
          }
        }
      }
    }
  }
  KeyboardPanel {
    id: popup
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened && !root.big
    focusTarget: compactLoader.item
    contentWidth: fittedContentWidth(Style.space(570))
    contentHeight: fittedContentHeight(compactLoader.item ? compactLoader.item.implicitHeight : 0, Style.space(760))
    Loader {
      id: compactLoader
      objectName: "gridcannon-compact"
      anchors.fill: parent
      sourceComponent: gameView
    }
  }

  // Big mode follows Omarchy's own large panels (the app grid): a full-screen
  // overlay with the menu scrim and the card centred on it, kept clear of the
  // screen edge. Everything in it scales by one factor so the cards grow with
  // the type. A click on the scrim or Escape closes it, like the app grid.
  readonly property int bigMargin: Style.space(40)
  readonly property int bigBorder: Math.max(1, Style.space(2))
  readonly property int bigInset: Style.spacing.panelPadding + bigBorder
  // The compact layout at zoom 1: its content width, and the height of a game
  // in play (board, hand, message and actions), for fitting the zoom.
  readonly property int baseWidth: Style.space(540)
  readonly property int baseHeight: Style.space(500)
  readonly property real bigZoom: Math.max(1, Math.min((bigPanel.width - bigMargin * 2 - bigInset * 2) / baseWidth,
                                                       (bigPanel.height - bigMargin * 2 - bigInset * 2) / baseHeight))
  PanelWindow {
    id: bigPanel
    // The bar's own output, so the game grows on the screen it was opened from.
    screen: button.QsWindow.window ? button.QsWindow.window.screen : null
    visible: root.opened && root.big
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.namespace: "geekkingcloud-gridcannon"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    onVisibleChanged: if (visible) Qt.callLater(function() { if (bigLoader.item) bigLoader.item.forceActiveFocus() })

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      onClicked: root.close()
    }
    BorderSurface {
      id: bigCard
      objectName: "gridcannon-big-card"
      anchors.centerIn: parent
      width: Math.round(root.baseWidth * root.bigZoom) + root.bigInset * 2
      height: Math.min(bigPanel.height - root.bigMargin * 2,
                       (bigLoader.item ? bigLoader.item.implicitHeight : 0) + root.bigInset * 2)
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, root.bigBorder)
      // Fades in so the first frame on a freshly mapped surface never shows.
      opacity: bigPanel.visible ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
      }
      Loader {
        id: bigLoader
        objectName: "gridcannon-big"
        anchors.fill: parent
        anchors.margins: root.bigInset
        active: bigPanel.visible
        sourceComponent: gameView
        onLoaded: { item.zoom = Qt.binding(function() { return root.bigZoom }); item.forceActiveFocus() }
      }
    }
  }

  Component {
    id: gameView
    PanelKeyCatcher {
      id: keys
      property real zoom: 1
      readonly property Flickable flick: viewport
      readonly property Repeater cells: boardRepeater
      readonly property Repeater buttons: actionRepeater
      function px(n) { return Math.round(n * zoom) }
      implicitHeight: content.implicitHeight
      Shortcut {
        sequence: "Ctrl+Q"
        context: Qt.WindowShortcut
        enabled: root.opened
        onActivated: root.quitGame()
      }
      onCloseRequested: root.dismissLayer()
      onTabRequested: function(direction) { root.tab(direction) }
      onMoveRequested: function(dx,dy) { root.move(dx,dy) }
      onActivateRequested: {
        if (root.confirmation) { if (root.confirmYes) root.confirmNew(); else root.confirmation = "" }
        else if (root.helpOpen) root.helpOpen = false
        else root.activate(root.cursor)
      }
      onTextKey: function(text) { root.shortcut(text) }
      Flickable {
        id: viewport
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
          id: content
          width: viewport.width
          spacing: keys.px(Style.spacing.lg)
          Item {
            width: parent.width
            height: Math.max(title.implicitHeight, sizeButton.height)
            Text {
              id: title
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - sizeButton.width - keys.px(Style.spacing.lg)
              text: "Grid Cannon  ·  " + (root.game.mode === "revised" ? "Revised v2" : "Classic v1") + "  ·  " + Engine.kills(root.game) + "/12"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: keys.px(Style.font.title)
              wrapMode: Text.WordWrap
            }
            CannonButton {
              id: sizeButton
              objectName: "gridcannon-size"
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              zoom: keys.zoom
              text: root.big ? "Compact (F)" : "Big (F)"
              detail: ""
              onActivated: root.toggleBig()
            }
          }
          Column {
            width: parent.width
            visible: root.confirmation !== ""
            spacing: keys.px(Style.spacing.lg)
            Text {
              width: parent.width
              text: "Discard this game and start " + root.confirmation + "?"
              wrapMode: Text.WordWrap
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: keys.px(Style.font.body)
            }
            Row {
              spacing: keys.px(Style.spacing.lg)
              CannonButton { zoom: keys.zoom; text: "Yes (Y)"; selected: root.confirmYes; onActivated: root.confirmNew() }
              CannonButton { zoom: keys.zoom; text: "Cancel (Esc)"; selected: !root.confirmYes; onActivated: root.confirmation = "" }
            }
          }
          Text {
            visible: root.helpOpen
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Defeat all twelve royals. Play numbers on equal or lower cards, or empty spaces. A play fires the TWO intervening cards toward the royal at the opposite edge; the new card is the trigger, not payload.\n\nJack: any suit totals 11. Queen: same colour totals 12. King: same suit totals 13. The payload / health appears below each royal. Failed shots do nothing. Royal placement follows suit, colour, then highest neighbour; highlighted ties are your choice.\n\nRevised v2: optionally replace one opening card. Bank aces to extract an entire stack and jokers to reassign its top card (source, then destination). Blocked cards become armour only after all ploys are spent. Armour of 20 health (19 for a king), or exhausting cards and ploys, loses.\n\nClassic v1: aces/jokers reset stacks. A blocked card can become armour or Hard reset a stack, sending the drawn card to shame. Recycle after the deck empties: sacrifice the stack top to shame. Minimize shame.\n\nWhen no living royal remains, cycle to the next. A blocked hand is suspended while deploying that royal, then restored. A twelfth kill wins immediately.\n\nD draws · 1–9 plays grid · arrows/hjkl move cursor · Tab cycles available targets · Enter/Space activates · F switches between the compact popup and big mode · N new game · ? rules · Escape cancels, then closes.\n\nGridcannon by Tom Francis; armour idea by Chris Thursten. Full source and digital conventions in README."
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: keys.px(Style.font.body)
          }
          CannonButton { zoom: keys.zoom; visible: root.helpOpen; text: "Back (Esc)"; onActivated: root.helpOpen = false }
          Grid {
            id: boardGrid
            visible: !root.helpOpen && !root.confirmation
            width: parent.width
            columns: 5
            spacing: keys.px(Style.spacing.sm)
            Repeater {
              id: boardRepeater
              model: root.board
              Item {
                required property int modelData
                width: Math.floor((boardGrid.width - boardGrid.spacing * 4) / 5)
                height: keys.px(Style.space(65))
                CannonButton {
                  anchors.fill: parent
                  objectName: "gridcannon-cell-" + modelData
                  visible: modelData >= 0
                  zoom: keys.zoom
                  text: modelData >= 0 ? root.cardText(modelData) : ""
                  suit: root.cardSuit(modelData)
                  suffix: modelData >= 0 ? root.cardSuffix(modelData) : ""
                  labelColor: root.cardInk(root.cardAt(modelData))
                  detail: modelData >= 0 ? root.cardDetail(modelData) : ""
                  legal: modelData >= 0 && root.available(modelData)
                  selected: root.cursor === modelData
                  marked: root.source === modelData
                  quiet: modelData >= 9 && !!root.game.royals[modelData-9] && root.game.royals[modelData-9].dead
                  onActivated: root.activate(modelData)
                }
              }
            }
          }
          // Hand and counts, a word space after each label and three between
          // fields, so a broad suit glyph keeps clear of "Deck" like any word.
          Flow {
            objectName: "gridcannon-status"
            visible: !root.helpOpen && !root.confirmation
            width: parent.width
            spacing: 3 * spaceMetrics.advanceWidth
            TextMetrics {
              id: spaceMetrics
              font.family: Style.font.family
              font.pixelSize: keys.px(Style.font.body)
              text: " "
            }
            Row {
              spacing: spaceMetrics.advanceWidth
              Text {
                text: "Hand:"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: keys.px(Style.font.body)
              }
              CardFace {
                objectName: "gridcannon-hand"
                rank: root.game.pending ? Engine.rankLabel(root.game.pending) : "—"
                suit: Engine.suitLabel(root.game.pending)
                color: root.cardInk(root.game.pending)
                pixelSize: keys.px(Style.font.body)
              }
            }
            Repeater {
              model: ["Deck: " + root.game.deck.length].concat(root.game.mode === "revised"
                ? ["Aces: " + root.game.ploys.filter(c => c.rank === 1).length, "Jokers: " + root.game.ploys.filter(c => c.rank === 0).length]
                : ["Shame: " + root.game.shame.length])
              Text {
                required property string modelData
                objectName: "gridcannon-count"
                text: modelData
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: keys.px(Style.font.body)
              }
            }
          }
          Text {
            visible: !root.helpOpen && !root.confirmation
            width: parent.width
            text: root.notice || root.game.message
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: keys.px(Style.font.body)
            wrapMode: Text.WordWrap
          }
          Flow {
            visible: !root.helpOpen && !root.confirmation
            width: parent.width
            spacing: keys.px(Style.spacing.sm)
            Repeater {
              id: actionRepeater
              model: root.actions
              CannonButton {
                required property int index
                required property string modelData
                zoom: keys.zoom
                text: modelData
                visible: root.available(index + 21) || index === 0
                legal: root.available(index + 21)
                selected: root.cursor === index + 21
                onActivated: root.activate(index + 21)
              }
            }
          }
          Text {
            visible: !root.helpOpen && !root.confirmation
            width: parent.width
            text: "D draw · 1–9 grid · Tab/Enter select · F " + (root.big ? "compact" : "big") + " · ? rules · Esc close · Ctrl+Q quit"
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: keys.px(Style.font.caption)
            wrapMode: Text.WordWrap
          }
        }
      }
    }
  }
}
