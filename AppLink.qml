import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// State published by the Joystick AI app (ShellStatus), one JSON object per line.
Item {
  id: root

  property bool running: false
  property bool controller: false
  property int percent: -1
  property bool charging: false
  property bool low: false
  property bool invalidConfig: false
  property int invalidLine: 0
  property var items: []
  property bool paletteOpen: false
  property int selection: 0
  property bool gameMode: false
  property bool gameModeManual: false
  // Only a change made with the button is announced; a focused game speaks for itself.
  signal gameModeToggled(string message)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property string editLabel: strings.t("palette.edit")
  readonly property string batteryText: {
    if (!controller) return strings.t("controller.none")
    if (percent < 0) return strings.t("controller.unknown")
    var key = low ? "battery.low" : (charging ? "battery.charging" : "battery")
    return strings.t(key).arg(Commons.I18n.formatNumber(percent))
  }
  readonly property string statusText: {
    if (!running) return strings.t("app.off")
    if (!invalidConfig) return gameMode ? strings.t("game.on") : batteryText
    return invalidLine > 0 ? strings.t("config.invalidLine").arg(Commons.I18n.formatNumber(invalidLine)) : strings.t("config.invalid")
  }

  function receive(line) {
    var s
    try { s = JSON.parse(line) } catch (e) { return }
    if (!s || typeof s !== "object") return
    controller = s.controller === true
    percent = typeof s.percent === "number" ? Math.max(0, Math.min(100, Math.round(s.percent))) : -1
    charging = s.charging === true
    low = s.low === true
    invalidConfig = s.invalidConfig === true
    invalidLine = Number(s.invalidLine) || 0
    var next = Array.isArray(s.items) ? s.items.slice(0, 50).map(function(i) { return String(i).slice(0, 130) }) : []
    // A fresh array would rebuild the list on every step of the selection.
    if (JSON.stringify(next) !== JSON.stringify(items)) items = next
    selection = Math.max(0, Math.min(items.length, Number(s.selection) || 0))
    paletteOpen = s.paletteOpen === true
    var toggled = running && (s.gameMode === true) !== gameMode && s.gameModeManual === true
    gameMode = s.gameMode === true
    gameModeManual = s.gameModeManual === true
    if (toggled) gameModeToggled(strings.t(gameMode ? "game.on" : "game.off"))
    running = true
  }

  Socket {
    id: socket
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/joystick-ai-barra.sock"
    parser: SplitParser { onRead: function(line) { root.receive(line) } }
    onConnectionStateChanged: if (!connected) { root.running = false; root.controller = false; root.paletteOpen = false; root.gameMode = false }
  }

  // The app leaves this file while it runs. Watching for it keeps the plugin idle, with no connection
  // attempts, when the app is off.
  FolderListModel {
    id: marker
    folder: "file://" + Quickshell.env("XDG_RUNTIME_DIR")
    nameFilters: ["joystick-ai.ativo"]
    showDirs: false
  }

  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: marker.count > 0 && !socket.connected
    onTriggered: { socket.connected = false; socket.connected = true }
  }
}
