import Foundation

/// Como teclas, atalhos de sistema e botões aparecem escritos: nos símbolos do macOS ou por extenso, como no Omarchy.
/// Só muda a exibição; o arquivo de configuração é o mesmo nos dois.
public enum KeyNaming: Sendable {
    case mac, omarchy

    public func symbols(_ modifiers: Set<KeyModifier>) -> String {
        guard self == .omarchy else { return KeyCatalog.symbols(modifiers) }
        return Self.omarchyOrder.filter(modifiers.contains).map(name(of:)).joined(separator: "+")
    }

    public func name(of modifier: KeyModifier) -> String {
        switch (self, modifier) {
        case (.mac, _): KeyCatalog.symbols([modifier])
        case (.omarchy, .command): "Super"
        case (.omarchy, .control): "Ctrl"
        case (.omarchy, .option): "Alt"
        case (.omarchy, .shift): "Shift"
        }
    }

    public func name(of shortcut: SystemShortcut) -> String {
        guard self == .omarchy else { return shortcut.displayName }
        return switch shortcut {
        case .nextWindow: "próxima janela"
        case .missionControl: "recolher o console"
        case .applicationWindows: "abrir o console"
        case .spaceLeft: "workspace à esquerda"
        case .spaceRight: "workspace à direita"
        case .accessibilityShortcut: "atalho de acessibilidade"
        }
    }

    /// No Omarchy, Create e Options levam também o sinal impresso no GameSir.
    public func label(of button: ButtonID) -> String {
        switch (self, button) {
        case (.omarchy, .create): "− Create"
        case (.omarchy, .options): "+ Options"
        default: button.displayName
        }
    }

    public func display(_ choice: KeyChoice) -> String {
        guard self == .omarchy, case .key(let entry) = choice else { return choice.display }
        return Self.omarchyKeys[entry.name] ?? entry.display
    }

    static let omarchyOrder: [KeyModifier] = [.command, .control, .option, .shift]
    /// `delete` é a tecla de apagar para trás, que os teclados de PC chamam de Backspace.
    private static let omarchyKeys = ["space": "Espaço", "delete": "Backspace", "forwardDelete": "Delete"]

    func display(_ chord: KeyChord) -> String {
        if let composed = KeyCatalog.composedKey(matching: chord) {
            return joined(chord.modifiers.subtracting([composed.modifier]), composed.display)
        }
        let key = KeyCatalog.entry(keyCode: chord.keyCode).map { display(.key($0)) } ?? "tecla \(chord.keyCode)"
        return joined(chord.modifiers, key)
    }

    private func joined(_ modifiers: Set<KeyModifier>, _ key: String) -> String {
        modifiers.isEmpty ? key : symbols(modifiers) + "+" + key
    }
}
