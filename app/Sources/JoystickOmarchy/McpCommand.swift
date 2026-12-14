import Foundation
import JoystickCore

/// `joystick-ai mcp`: atende uma IA pela entrada e saída padrão, sem tocar no controle. É um processo à parte do app;
/// os dois se encontram no arquivo de atalhos.
enum McpCommand {
    static func run() -> Never {
        let url = ConfigLoader.defaultURL
        let tools = ShortcutTools(environment: .init(
            load: { ConfigLoader.load(from: url, defaults: OmarchyDefaults.document) },
            save: { document in
                switch ConfigWriter(url: url).write(document, confirmBackup: false) {
                case .written: nil
                case .needsBackupConfirmation: "O arquivo atual tem erro de sintaxe."
                case .failed(let message): message
                }
            },
            appIsRunning: { LineSocket.isServed(name: ShellServer.socketName) },
            openEditor: Hyprland.openEditor))
        let server = McpServer(tools: tools)
        while let line = readLine() {
            guard !line.isEmpty, let response = server.respond(to: line) else { continue }
            say(response)
        }
        exit(0)
    }
}
