pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "Logic.js" as Logic

Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string appId: "abhip05.mission-control"
  readonly property string scriptPath: decodeURIComponent(String(Qt.resolvedUrl("query-state.sh")).replace(/^file:\/\//, ""))

  property bool opened: false
  property bool requested: false
  property bool querying: false
  property bool queued: false
  property bool retried: false
  property var snapshot: null
  property string wallpaperSize: ""
  property bool wallpaperDirty: true
  property var view: null
  // Address -> live window, for the previews. Kept out of the list models: they
  // hold a bare pointer, and reading one after its window closes crashes the shell.
  property var sources: ({})
  property var targetScreen: null
  property string wallpaper: ""
  property string pendingRequest: ""
  property bool entering: false
  property real reveal: entering ? 1 : 0
  readonly property bool settled: opened && reveal === 1

  // The window being dragged, the workspace id under it (0 for none), and the
  // window just dropped, hidden until the refresh shows it in its new workspace.
  property string dragging: ""
  property point pointer
  property string dropped: ""
  readonly property int dropId: dragging ? dropIdAt(pointer) : 0

  readonly property var windows: Logic.activeWindows(view)
  readonly property real density: view ? view.box.scale : 1
  ListModel { id: spaces; dynamicRoles: true }
  ListModel { id: cards; dynamicRoles: true }

  Behavior on reveal {
    NumberAnimation {
      duration: Style.duration(root.opened ? 260 : 160)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }

  function focusedScreen() {
    var name = Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name || "") : ""
    var screens = Quickshell.screens || []
    for (var i = 0; i < screens.length; i++) {
      if (String(screens[i].name || "") === name) return screens[i]
    }
    return screens.length > 0 ? screens[0] : null
  }

  function handles() {
    var map = {}
    var toplevels = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
    for (var i = 0; i < toplevels.length; i++) {
      var address = Logic.normalizeAddress(toplevels[i].address)
      if (address) map[address] = toplevels[i].wayland || null
    }
    return map
  }

  function query() {
    if (querying || stateQuery.running) {
      queued = true
      return
    }
    queued = false
    querying = true
    stateQuery.running = true
  }

  function present() {
    if (!requested || !snapshot || !targetScreen) return
    const next = Logic.buildState(snapshot, targetScreen.name)
    if (!next) return
    sources = handles()
    if (!view || view.activeId !== next.activeId || view.freeId !== next.freeId ||
        view.box.w !== next.box.w || view.box.h !== next.box.h || view.box.scale !== next.box.scale ||
        view.spaces.length !== next.spaces.length ||
        !view.spaces.every((space, i) => Logic.sameSpace(space, next.spaces[i]))) {
      view = next
      Logic.reconcile(spaces, next.spaces, "id", Logic.sameSpace)
      Logic.reconcile(cards, windows, "address", Logic.sameWindow)
    }
    opened = true
  }

  function prepareWallpaper() {
    if (!wallpaperSize || !wallpaperDirty || wallpaperQuery.running) return
    wallpaperDirty = false
    wallpaperQuery.command = [scriptPath, "wallpaper", wallpaperSize]
    wallpaperQuery.running = true
  }

  function finishQuery(text) {
    querying = false
    if (queued) Qt.callLater(root.query)
    try {
      const data = JSON.parse(text)
      if (!data.monitors.length) throw new Error("No monitors")
      const size = Math.max(...data.monitors.map(m => m.width)) + "x" +
                   Math.max(...data.monitors.map(m => m.height))
      if (size !== wallpaperSize) wallpaperDirty = true
      wallpaperSize = size
      prepareWallpaper()
      snapshot = data
      if (requested && !data.monitors.some(m => targetScreen && m.name === targetScreen.name))
        targetScreen = focusedScreen()
      present()
      retried = false
    } catch (error) {
      console.warn(appId, "State refresh failed", error)
      if (requested && !retried) {
        retried = true
        refreshTimer.restart()
      } else if (!opened) requested = false
    }
  }

  Component.onCompleted: {
    targetScreen = focusedScreen()
    query()
  }

  function open() {
    if (requested) return
    runPending()
    requested = true
    retried = false
    targetScreen = focusedScreen()
    present()
    wallpaperDirty = true
    prepareWallpaper()
    query()
  }

  function dropIdAt(point) {
    const at = shelf.mapFromItem(stage, point.x, point.y)
    const target = shelf.childAt(at.x, at.y)
    return target && target.dropId || 0
  }

  function drop() {
    // The row can shift under a still pointer. Only the highlighted target counts.
    const request = dropIdAt(pointer) === dropId ? Logic.moveWindowRequest(dragging, dropId) : ""
    if (request) {
      dropped = dragging
      dropTimer.restart()
      Hyprland.dispatch(request)
    }
    dragging = ""
  }

  function close() {
    dragging = ""
    dropped = ""
    requested = false
    queued = false
    refreshTimer.stop()
    opened = false
    entering = false
  }

  function toggle() {
    if (requested) close()
    else open()
  }

  function runPending() {
    if (!pendingRequest) return
    var request = pendingRequest
    pendingRequest = ""
    Hyprland.dispatch(request)
  }

  function dispatch(request) {
    if (!request) return
    pendingRequest = request
    close()
    if (!panel.visible) runPending()
  }

  FrameAnimation {
    running: root.opened && !root.entering
    onTriggered: if (currentFrame >= 2) root.entering = true
  }

  Process {
    id: stateQuery
    command: [root.scriptPath, "state"]
    running: false
    onExited: if (root.queued && !root.querying) Qt.callLater(root.query)
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.finishQuery(text)
    }
  }

  Process {
    id: wallpaperQuery
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.wallpaper = Logic.fileUrl(text)
    }
    onExited: if (root.wallpaperDirty) Qt.callLater(root.prepareWallpaper)
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event) return
      if (/^(openwindow|closewindow|movewindow|workspace|createworkspace|destroyworkspace|moveworkspace|renameworkspace|monitoradded|monitorremoved|configreloaded|fullscreen|changefloatingmode|activespecial)(v2)?$/.test(event.name)) {
        root.snapshot = null
      } else if (!/^(windowtitle|activewindow|focusedmon)(v2)?$/.test(event.name)) return
      if (root.requested && !refreshTimer.running) refreshTimer.start()
    }
  }

  Timer {
    id: refreshTimer
    interval: 80
    onTriggered: if (root.requested) root.query()
  }

  // A window still here by now wasn't moved, so show it again. One that was can
  // have been resized to fit in, which Hyprland doesn't announce, so look again.
  Timer {
    id: dropTimer
    interval: 800
    onTriggered: {
      root.dropped = ""
      if (root.requested) root.query()
    }
  }

  GlobalShortcut {
    appid: root.appId
    name: "toggle"
    description: "Open or close Mission Control"
    onPressed: root.toggle()
  }

  GlobalShortcut {
    appid: root.appId
    name: "close"
    description: "Close Mission Control"
    onPressed: root.close()
  }

  component CardMotion: NumberAnimation {
    duration: Style.duration(180)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
  }

  PanelWindow {
    id: panel
    visible: root.opened || root.reveal > 0
    screen: root.targetScreen
    anchors { top: true; bottom: true; left: true; right: true }
    // Cover the desktop even before the first wallpaper frame or on decode failure.
    color: "#181818"
    WlrLayershell.namespace: "abhip05-mission-control"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    onVisibleChanged: {
      if (visible) keys.forceActiveFocus()
      else root.runPending()
    }

    Image {
      id: backdrop
      anchors.fill: parent
      source: root.wallpaper
      asynchronous: true
      retainWhileLoading: true
      fillMode: Image.PreserveAspectCrop
      cache: false
    }

    Rectangle {
      anchors.fill: parent
      color: "black"
      opacity: 0.4 * root.reveal
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          if (root.dragging) root.dragging = ""
          else root.close()
          event.accepted = true
        } else if (/^[1-9]$/.test(event.text || "")) {
          root.dispatch(Logic.focusWorkspaceRequest(Logic.slotWorkspaceId(root.view ? root.view.activeId : 0, Number(event.text))))
          event.accepted = true
        }
      }
    }

    Item {
      id: bar
      readonly property real aspect: panel.width / Math.max(1, panel.height)
      readonly property real gap: Style.space(16)
      readonly property real addW: Style.space(44)
      readonly property real maxThumbW: (panel.width - Style.space(48) * 2 - addW - gap * (spaces.count + 1)) / Math.max(1, spaces.count)
      readonly property real thumbW: Math.min(panel.height * 0.13 * aspect, maxThumbW)
      readonly property real thumbH: thumbW / aspect
      readonly property real labelH: Style.space(24)
      x: 0
      y: Style.space(16) - (1 - root.reveal) * (height + Style.space(16))
      width: panel.width
      height: thumbH + labelH + Style.space(8)
      opacity: root.reveal

      Row {
        id: shelf
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: bar.gap

        Repeater {
          model: spaces
          delegate: Item {
            id: thumb
            required property var entry
            readonly property var modelData: entry
            readonly property int dropId: entry.active ? 0 : entry.id
            readonly property bool highlighted: thumbHover.containsMouse || (dropId > 0 && root.dropId === dropId)
            ListModel { id: miniatures; dynamicRoles: true }
            onEntryChanged: if (entry) Logic.reconcile(miniatures, entry.windows, "address", Logic.sameWindow)
            width: bar.thumbW
            height: bar.thumbH + bar.labelH + Style.space(8)

            Rectangle {
              id: desktop
              width: bar.thumbW
              height: bar.thumbH
              radius: Style.cornerRadius
              color: Commons.Color.background
              clip: true

              ShaderEffectSource {
                anchors.fill: parent
                anchors.margins: 1
                sourceItem: backdrop
                mipmap: true
                smooth: true
              }

              Repeater {
                model: miniatures
                delegate: ScreencopyView {
                  id: miniature
                  required property var entry
                  readonly property var modelData: entry
                  onEntryChanged: if (hasContent) captureFrame()
                  // Slow apps redraw well after they are resized.
                  Connections {
                    target: dropTimer
                    function onTriggered() { if (miniature.hasContent) miniature.captureFrame() }
                  }
                  readonly property real ratio: bar.thumbW / Math.max(1, root.view ? root.view.box.w : 1)
                  x: modelData.x * ratio
                  y: modelData.y * ratio
                  width: modelData.w * ratio
                  height: modelData.h * ratio
                  captureSource: root.settled ? root.sources[modelData.address] || null : null
                  paintCursor: false
                  live: false
                  constraintSize: Qt.size(Math.max(1, width * root.density), Math.max(1, height * root.density))
                }
              }

              Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "transparent"
                border.width: thumb.modelData.active || thumb.highlighted ? 3 : 1
                border.color: thumb.modelData.active ? "white" : (thumb.highlighted ? Commons.Color.accent : Qt.alpha("white", 0.3))
              }

              MouseArea {
                id: thumbHover
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.dispatch(Logic.focusWorkspaceRequest(thumb.modelData.id))
              }
            }

            Text {
              textFormat: Text.PlainText
              anchors { top: desktop.bottom; topMargin: Style.space(6); horizontalCenter: desktop.horizontalCenter }
              width: desktop.width
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              text: thumb.modelData.name
              color: "white"
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
              font.bold: thumb.modelData.active
            }
          }
        }

        Rectangle {
          readonly property int freeId: root.view ? root.view.freeId : 0
          // Until a drop shows up, its new workspace still counts as free.
          readonly property int dropId: root.dropped ? 0 : freeId
          readonly property bool targeted: dropId > 0 && root.dropId === dropId
          width: bar.addW
          height: bar.thumbH
          radius: Style.cornerRadius
          color: addHover.containsMouse || targeted ? Qt.alpha("white", 0.25) : Qt.alpha("white", 0.1)
          opacity: freeId > 0 ? 1 : 0.3
          border.width: targeted ? 3 : 0
          border.color: Commons.Color.accent

          Text {
            anchors.centerIn: parent
            text: "+"
            color: "white"
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.title
          }

          MouseArea {
            id: addHover
            anchors.fill: parent
            hoverEnabled: parent.freeId > 0
            onClicked: root.dispatch(Logic.focusWorkspaceRequest(parent.freeId))
          }
        }
      }
    }

    Item {
      id: stage
      readonly property real edge: Style.space(40)
      readonly property real stageTop: bar.thumbH + bar.labelH + Style.space(40)
      readonly property var placed: Logic.spread(root.windows, panel.width - edge * 2, panel.height - stageTop - edge, Style.space(28), 0.8)
      anchors.fill: parent

      Repeater {
        model: cards
        delegate: Item {
          id: card
          required property var entry
          readonly property var modelData: entry
          readonly property var spot: stage.placed[modelData.address] || { x: 0, y: 0, w: modelData.w, h: modelData.h }
          property real spotX: spot.x + stage.edge
          property real spotY: spot.y + stage.stageTop
          readonly property real restX: modelData.x + (spotX - modelData.x) * root.reveal
          readonly property real restY: modelData.y + (spotY - modelData.y) * root.reveal
          readonly property real restScale: modelData.w / Math.max(1, width) * (1 - root.reveal) + root.reveal

          // Lifted, the card shrinks around the point it is held by, small enough to see the target.
          readonly property bool dragged: root.dragging === modelData.address
          readonly property bool gone: root.dropped === modelData.address
          property real lift: dragged || gone ? 1 : 0
          property point grab
          property point held
          readonly property real liftScale: Math.min(1, bar.thumbW * 0.6 / Math.max(1, width))

          x: restX + (held.x - grab.x * scale - restX) * lift
          y: restY + (held.y - grab.y * scale - restY) * lift
          z: lift > 0 ? 1 : 0
          width: spot.w
          height: spot.h
          transformOrigin: Item.TopLeft
          scale: restScale + (liftScale - restScale) * lift
          opacity: gone ? 0 : 1

          Behavior on spotX { enabled: root.settled; CardMotion {} }
          Behavior on spotY { enabled: root.settled; CardMotion {} }
          Behavior on width { enabled: root.settled; CardMotion {} }
          Behavior on height { enabled: root.settled; CardMotion {} }
          Behavior on lift { CardMotion {} }
          Behavior on opacity { enabled: card.gone; NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
          Component.onDestruction: {
            if (dragged) root.dragging = ""
            if (gone) root.dropped = ""
          }

          Rectangle {
            id: frame
            anchors.fill: parent
            radius: Style.cornerRadius
            color: Commons.Color.menu.background
            clip: true

            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              width: parent.width - Style.space(16)
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              visible: !preview.hasContent
              text: card.modelData.app
              color: Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.body
            }

            ScreencopyView {
              id: preview
              anchors.fill: parent
              captureSource: panel.visible ? root.sources[card.modelData.address] || null : null
              paintCursor: false
              live: root.settled
              constraintSize: Qt.size(Math.max(1, card.spot.w * root.density), Math.max(1, card.spot.h * root.density))
            }
          }

          Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: Style.cornerRadius + 3
            color: "transparent"
            border.width: 3
            border.color: Commons.Color.accent
            visible: cardHover.containsMouse || card.dragged
          }

          Rectangle {
            visible: cardHover.containsMouse && root.opened && !root.dragging
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Style.space(10) }
            width: Math.min(parent.width - Style.space(16), caption.implicitWidth + Style.space(20))
            height: caption.implicitHeight + Style.space(10)
            radius: height / 2
            color: Qt.alpha("black", 0.75)

            Text {
              id: caption
              textFormat: Text.PlainText
              anchors.centerIn: parent
              width: Math.min(implicitWidth, parent.width - Style.space(20))
              elide: Text.ElideRight
              text: card.modelData.title || card.modelData.app
              color: "white"
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
            }
          }

          MouseArea {
            id: cardHover
            anchors.fill: parent
            hoverEnabled: true

            // Stays set after Escape, so the rest of that press neither drags nor clicks.
            property bool moved: false
            property point pressedAt
            onPressed: function(mouse) {
              moved = false
              card.grab = Qt.point(mouse.x, mouse.y)
              pressedAt = mapToItem(stage, mouse.x, mouse.y)
            }
            onPositionChanged: function(mouse) {
              if (!pressed || !root.settled) return
              const at = mapToItem(stage, mouse.x, mouse.y)
              if (!moved) {
                if (Math.hypot(at.x - pressedAt.x, at.y - pressedAt.y) < Qt.styleHints.startDragDistance) return
                moved = true
                root.pointer = card.held = at
                root.dragging = card.modelData.address
              } else if (card.dragged) {
                root.pointer = card.held = at
              }
            }
            onReleased: if (card.dragged) root.drop()
            onCanceled: if (card.dragged) root.dragging = ""
            onClicked: if (!moved) root.dispatch(Logic.focusWindowRequest(card.modelData.address))
          }
        }
      }
    }
  }
}
