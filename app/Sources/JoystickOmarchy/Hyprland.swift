import Foundation
import JoystickCore

enum Hyprland {
    /// Ajusta só os dispositivos virtuais, e só até o Hyprland recarregar a configuração, que não é alterada.
    ///
    /// Mouse: a curva de velocidade já vem do núcleo, e a aceleração do sistema por cima dela deixaria o cursor
    /// imprevisível. Teclado: a repetição é a do `KeyRepeat`, mais lenta que a do teclado físico.
    static func configureDevices() {
        eval("hl.device({ name = \"\(VirtualPointer.name)\", accel_profile = \"flat\", sensitivity = 0 })")
        eval("hl.device({ name = \"\(VirtualKeyboard.name)\", repeat_delay = \(KeyRepeat.delayMs), "
            + "repeat_rate = \(1000 / KeyRepeat.intervalMs) })")
    }

    private static let queue = DispatchQueue(label: "hyprland")

    /// Abre ou recolhe o console do Omarchy, só se ele ainda não estiver assim. Não bloqueia a fila `input`.
    static func setConsole(open: Bool) {
        queue.async {
            eval("local ws = hl.get_active_special_workspace() "
                + "if (ws ~= nil and ws.name == \"special:qconsole\") ~= \(open) then "
                + "hl.dispatch(hl.dsp.workspace.toggle_special(\"qconsole\")) end")
        }
    }

    /// Leva a janela ativa, sem abrir o scratchpad. As de outro workspace especial, como o console, ficam onde estão.
    private static let sendToScratchpad = "local w = hl.get_active_window() "
        + "if w ~= nil and w.workspace ~= nil and w.workspace.name:sub(1, 8) ~= \"special:\" then "
        + "hl.dispatch(hl.dsp.window.move({ workspace = \"special:scratchpad\", follow = false })) end"

    /// Traz ao workspace atual a última janela usada no scratchpad, que é a ativa quando ele está aberto.
    private static let returnFromScratchpad = "local ws, last = hl.get_active_workspace(), nil "
        + "if ws ~= nil and hl.get_workspace(\"special:scratchpad\") ~= nil then "
        + "for _, w in ipairs(hl.get_workspace_windows(\"special:scratchpad\")) do "
        + "if last == nil or w.focus_history_id < last.focus_history_id then last = w end end "
        + "if last ~= nil then hl.dispatch(hl.dsp.window.move({ workspace = tostring(ws.id), "
        + "window = \"address:\" .. last.address })) end end"

    /// Os comandos da tela cheia e do workspace são os dos gestos de quatro dedos; ao mudar de workspace, a tela
    /// acompanha a janela.
    static func perform(_ action: WindowLayer.Action) {
        let code = switch action {
        case .fullscreen: "hl.dispatch(hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"set\" }))"
        case .restore: "hl.dispatch(hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"unset\" }))"
        case .moveToLeftWorkspace: "hl.dispatch(hl.dsp.window.move({ workspace = \"r-1\" }))"
        case .moveToRightWorkspace: "hl.dispatch(hl.dsp.window.move({ workspace = \"r+1\" }))"
        case .sendToScratchpad: sendToScratchpad
        case .returnFromScratchpad: returnFromScratchpad
        }
        queue.async { eval(code) }
    }

    /// Abre o editor fora do serviço, para ele continuar aberto se o app for desligado.
    static func openEditor() {
        queue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["systemd-run", "--user", "--collect", "--quiet",
                                 FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin/joystick-ai-editor"]
            // No servidor MCP, a entrada e a saída são a conversa com a IA.
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            do { try process.run(); process.waitUntilExit() } catch { warn("não foi possível abrir o editor de atalhos") }
        }
    }

    /// Janela em foco; `nil` se o Hyprland não respondeu. Bloqueia, e por isso não pode ir na fila `input`.
    static func focusedWindow() -> FocusedWindow? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["hyprctl", "-j", "activewindow"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return try? JSONDecoder().decode(FocusedWindow.self, from: data)
    }

    private static func eval(_ code: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["hyprctl", "eval", code]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 { warn("o Hyprland recusou um comando do joystick-AI") }
        } catch {
            warn("hyprctl indisponível; o cursor fica com a aceleração do sistema e as teclas com a repetição dele")
        }
    }
}
