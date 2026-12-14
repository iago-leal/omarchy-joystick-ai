import Foundation

/// Resumo da ação de um botão numa camada, como aparece na figura do controle (`003-editor-atalhos` D-21, RF-08).
public enum ActionSummary {
    /// Caracteres de texto exibidos antes das reticências.
    public static let textLimit = 24

    public static func text(for button: ButtonID, layer: ButtonID?, in config: ShortcutConfig, naming: KeyNaming = .mac) -> String {
        switch button {
        case .r1, .touchpadClick: return "clique esquerdo, fixo"
        case .r2: return "clique direito, fixo"
        default: break
        }
        if let keys = config.modifiers[button] {
            let held = keys.isEmpty ? "" : " " + naming.symbols(keys)
            return "modificador\(held)"
        }
        let resolution = config.resolvedAction(for: button, in: layer)
        let summary = text(for: resolution.action, naming: naming)
        if let recorded = button.recordedButton, config.followsRecording(button, in: layer) {
            return "\(summary) (como L1 + \(recorded.displayName))"
        }
        return resolution.inherited ? "\(summary) (herdado)" : summary
    }

    public static func text(for action: TriggerAction, naming: KeyNaming = .mac) -> String {
        switch action {
        case .chord(let chord, _):
            return KeyCatalog.display(chord, naming: naming)
        case .systemShortcut(let shortcut):
            return naming.name(of: shortcut)
        case .text(let text, let pressEnter):
            return "“\(truncated(text))”" + (pressEnter ? " + Enter" : "")
        case .openPalette:
            return "abrir paleta"
        case .none:
            return "nenhuma"
        }
    }

    public static func truncated(_ text: String, limit: Int = textLimit) -> String {
        text.count > limit ? String(text.prefix(limit)) + "…" : text
    }
}
