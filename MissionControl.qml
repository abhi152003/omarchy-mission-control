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
  property bool queryWanted: false
  property var view: null
  property var targetScreen: null
  property string wallpaper: ""
  property string pendingRequest: ""
  property bool preloading: true
  property bool entering: false
  property real reveal: entering ? 1 : 0
  readonly property bool settled: opened && reveal === 1

  readonly property var spaces: view ? view.spaces : []
  readonly property var windows: Logic.activeWindows(view)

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
    queryWanted = true
    if (!stateQuery.running) stateQuery.running = true
  }

  function finishQuery(text) {
    var wanted = queryWanted
    var preload = preloading
    queryWanted = false
    preloading = false
    if (!wanted) return
    var payload
    try {
      payload = JSON.parse(String(text || ""))
    } catch (error) {
      console.warn("abhip05.mission-control: failed to parse hyprctl output", error)
      return
    }
    wallpaper = Logic.fileUrl(payload.background)
    if (preload) return
    view = Logic.buildState(payload, handles(), targetScreen ? String(targetScreen.name || "") : "")
    if (view) opened = true
  }

  Component.onCompleted: {
    targetScreen = focusedScreen()
    query()
  }

  function open() {
    if (opened) return
    preloading = false
    targetScreen = focusedScreen()
    query()
  }

  function close() {
    opened = false
    entering = false
    queryWanted = false
  }

  function toggle() {
    if (opened) close()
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
    command: [root.scriptPath]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.finishQuery(text)
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!root.opened || !event) return
      if (event.name === "openwindow" || event.name === "closewindow" || event.name === "movewindow")
        refreshTimer.restart()
    }
  }

  Timer {
    id: refreshTimer
    interval: 150
    onTriggered: if (root.opened) root.query()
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

  PanelWindow {
    id: panel
    visible: root.opened || root.reveal > 0
    screen: root.targetScreen
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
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
          root.close()
          event.accepted = true
        } else if (/^[1-9]$/.test(event.text || "")) {
          root.dispatch(Logic.focusWorkspaceRequest(Number(event.text)))
          event.accepted = true
        }
      }
    }

    Item {
      id: bar
      readonly property real aspect: panel.width / Math.max(1, panel.height)
      readonly property real gap: Style.space(16)
      readonly property real addW: Style.space(44)
      readonly property real maxThumbW: (panel.width - Style.space(48) * 2 - addW - gap * (root.spaces.length + 1)) / Math.max(1, root.spaces.length)
      readonly property real thumbW: Math.min(panel.height * 0.13 * aspect, maxThumbW)
      readonly property real thumbH: thumbW / aspect
      readonly property real labelH: Style.space(24)
      x: 0
      y: Style.space(16) - (1 - root.reveal) * (height + Style.space(16))
      width: panel.width
      height: thumbH + labelH + Style.space(8)
      opacity: root.reveal

      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: bar.gap

        Repeater {
          model: root.spaces
          delegate: Item {
            id: thumb
            required property var modelData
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
                model: thumb.modelData.windows
                delegate: ScreencopyView {
                  required property var modelData
                  readonly property real ratio: bar.thumbW / Math.max(1, root.view ? root.view.box.w : 1)
                  x: modelData.x * ratio
                  y: modelData.y * ratio
                  width: modelData.w * ratio
                  height: modelData.h * ratio
                  captureSource: root.settled ? modelData.wayland : null
                  paintCursor: false
                  live: false
                  constraintSize: Qt.size(Math.max(1, width * 2), Math.max(1, height * 2))
                }
              }

              Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "transparent"
                border.width: thumb.modelData.active || thumbHover.containsMouse ? 3 : 1
                border.color: thumb.modelData.active ? "white" : (thumbHover.containsMouse ? Commons.Color.accent : Qt.alpha("white", 0.3))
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
          width: bar.addW
          height: bar.thumbH
          radius: Style.cornerRadius
          color: addHover.containsMouse ? Qt.alpha("white", 0.25) : Qt.alpha("white", 0.1)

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
            hoverEnabled: true
            onClicked: root.dispatch(Logic.newWorkspaceRequest())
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
        model: root.windows
        delegate: Item {
          id: card
          required property var modelData
          readonly property var spot: stage.placed[modelData.address] || { x: 0, y: 0, w: modelData.w, h: modelData.h }
          readonly property real spotX: spot.x + stage.edge
          readonly property real spotY: spot.y + stage.stageTop
          x: modelData.x + (spotX - modelData.x) * root.reveal
          y: modelData.y + (spotY - modelData.y) * root.reveal
          width: spot.w
          height: spot.h
          transformOrigin: Item.TopLeft
          scale: (modelData.w / Math.max(1, spot.w)) + (1 - modelData.w / Math.max(1, spot.w)) * root.reveal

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
              captureSource: panel.visible ? card.modelData.wayland : null
              paintCursor: false
              live: root.settled
              constraintSize: Qt.size(Math.max(1, card.spot.w * 2), Math.max(1, card.spot.h * 2))
            }
          }

          Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: Style.cornerRadius + 3
            color: "transparent"
            border.width: 3
            border.color: Commons.Color.accent
            visible: cardHover.containsMouse
          }

          Rectangle {
            visible: cardHover.containsMouse && root.opened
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
            onClicked: root.dispatch(Logic.focusWindowRequest(card.modelData.address))
          }
        }
      }
    }
  }
}
