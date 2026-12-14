import Foundation
import Glibc
import JoystickCore

func say(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }
func warn(_ text: String) { FileHandle.standardError.write(Data(("aviso: " + text + "\n").utf8)) }

if CommandLine.arguments.dropFirst().first == "mcp" { McpCommand.run() }

let config = ConfigLoader.load(from: ConfigLoader.defaultURL, defaults: OmarchyDefaults.document)
if config.status == .invalidJSON { warn("config.json inválido; valem os padrões") }
for issue in config.shortcutIssues where issue.rule != .syntax {
    warn("atalhos recusados, valem os padrões: \(issue.path) (\(issue.rule.rawValue))" + (issue.line.map { ", linha \($0)" } ?? ""))
}

let queue = DispatchQueue(label: "input", qos: .userInteractive)
let pointer: VirtualPointer
let keyboard: VirtualKeyboard
do {
    pointer = try VirtualPointer(queue: queue)
    keyboard = try VirtualKeyboard()
} catch {
    warn("sem acesso a /dev/uinput (\(error.localizedDescription)); rode o setup.sh do plugin")
    exit(1)
}
Hyprland.configureDevices()

let shortcuts = ShortcutRunner(queue: queue, keyboard: keyboard, config: config.shortcuts.shortcuts)
let palette = PaletteRunner(queue: queue, keyboard: keyboard, items: config.shortcuts.palette)
shortcuts.onOpenPalette = palette.open
palette.onOpenEditor = Hyprland.openEditor
let controller = ControllerRouter(queue: queue, pointer: pointer, shortcuts: shortcuts, palette: palette, settings: config.settings)
let monitor = GamepadMonitor(queue: queue)
monitor.onFound = { gamepad in
    let path = gamepad.path
    controller.attach(gamepad) { monitor.forget(path) }
}

let editorQueue = DispatchQueue(label: "editor")
let store = ConfigStore(url: ConfigLoader.defaultURL, loaded: config, queue: editorQueue)
store.onApply = { document in
    queue.async {
        palette.apply(items: document.palette)
        shortcuts.apply(document.shortcuts)
    }
}
let editorServer = EditorServer(queue: editorQueue, input: queue, store: store, controller: controller)
let shellServer = ShellServer(queue: editorQueue, input: queue, store: store, controller: controller)
palette.onRender = { snapshot in editorQueue.async { shellServer.show(snapshot) } }
controller.onGameModeChange = { mode in editorQueue.async { shellServer.show(mode) } }
let games = GameWatcher()
games.onChange = { isGame in queue.async { controller.gameFocusChanged(isGame) } }
controller.onControllersChange = { editorQueue.async { shellServer.refreshController() } }

let signals = [SIGTERM, SIGINT, SIGHUP].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
    source.setEventHandler {
        controller.releaseAll()
        pointer.close()
        keyboard.close()
        editorServer.socket.remove()
        shellServer.remove()
        exit(0)
    }
    source.resume()
    return source
}

queue.async { monitor.start() }
games.start()
editorQueue.async {
    store.watch()
    editorServer.start()
    shellServer.start()
}
say("joystick-ai pronto; aguardando o controle")
dispatchMain()
