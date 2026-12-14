import Foundation

/// Atalho escrito por extenso, como o editor do Omarchy o mostra: `Super+Shift+Tab`, `Ctrl+C`, `Super++`.
public enum ChordText {
    private static let modifiers: [String: KeyModifier] = [
        "super": .command, "ctrl": .control, "control": .control, "alt": .option, "shift": .shift,
    ]

    /// O nome exibido vence o nome do arquivo: `Delete` é a tecla Delete, embora o arquivo chame assim o Backspace.
    private static let keys: [String: KeyChord] = {
        var keys: [String: KeyChord] = [:]
        for entry in KeyCatalog.entries where entry.name != "delete" {
            keys[entry.name.lowercased()] = KeyChord(entry.keyCode)
        }
        let aliases = ["up": "upArrow", "down": "downArrow", "left": "leftArrow", "right": "rightArrow", "espaco": "space"]
        for (alias, name) in aliases { keys[alias] = KeyCatalog.entry(named: name).map { KeyChord($0.keyCode) } }
        for choice in KeyGroup.allCases.flatMap(KeyCatalog.choices(in:)) {
            let chord: KeyChord = switch choice {
            case .key(let entry): KeyChord(entry.keyCode)
            case .composed(let composed): KeyChord(composed.keyCode, [composed.modifier])
            }
            keys[KeyNaming.omarchy.display(choice).lowercased()] = chord
        }
        return keys
    }()

    /// `nil` quando falta a tecla ou algum nome não existe.
    public static func parse(_ text: String) -> KeyChord? {
        var rest = Substring(text.trimmingCharacters(in: .whitespaces).lowercased())
        var held: Set<KeyModifier> = []
        while let plus = rest.firstIndex(of: "+"), plus != rest.startIndex,
              let modifier = modifiers[rest[..<plus].trimmingCharacters(in: .whitespaces)] {
            held.insert(modifier)
            rest = rest[rest.index(after: plus)...]
        }
        guard let key = keys[rest.trimmingCharacters(in: .whitespaces)] else { return nil }
        return KeyChord(key.keyCode, key.modifiers.union(held))
    }

    public static func modifier(_ text: String) -> KeyModifier? {
        modifiers[text.trimmingCharacters(in: .whitespaces).lowercased()]
    }
}
