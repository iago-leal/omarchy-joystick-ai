import Foundation

/// Tecla virtual do macOS (`kVK_*`) → código do `evdev` (`KEY_*`). As duas descrevem a posição física, e por isso o
/// arquivo de configuração serve aos dois sistemas.
public enum LinuxKeyCodes {
    private static let byName: [String: UInt16] = [
        "a": 30, "b": 48, "c": 46, "d": 32, "e": 18, "f": 33, "g": 34, "h": 35, "i": 23, "j": 36, "k": 37, "l": 38,
        "m": 50, "n": 49, "o": 24, "p": 25, "q": 16, "r": 19, "s": 31, "t": 20, "u": 22, "v": 47, "w": 17, "x": 45,
        "y": 21, "z": 44,
        "1": 2, "2": 3, "3": 4, "4": 5, "5": 6, "6": 7, "7": 8, "8": 9, "9": 10, "0": 11,
        "minus": 12, "equal": 13, "leftBracket": 26, "rightBracket": 27, "backslash": 43, "semicolon": 39, "quote": 40,
        "comma": 51, "period": 52, "slash": 53, "grave": 41,
        "return": 28, "tab": 15, "space": 57, "delete": 14, "forwardDelete": 111, "escape": 1,
        "upArrow": 103, "downArrow": 108, "leftArrow": 105, "rightArrow": 106,
        "home": 102, "end": 107, "pageUp": 104, "pageDown": 109,
        "f1": 59, "f2": 60, "f3": 61, "f4": 62, "f5": 63, "f6": 64, "f7": 65, "f8": 66, "f9": 67, "f10": 68,
        "f11": 87, "f12": 88,
    ]

    /// `nil` para tecla fora do `KeyCatalog`, que a configuração não aceita.
    public static func code(forMacKey keyCode: UInt16) -> UInt16? {
        KeyCatalog.entry(keyCode: keyCode).flatMap { byName[$0.name] }
    }

    /// Sempre a tecla da esquerda: a Alt da direita é AltGr.
    public static func code(for modifier: KeyModifier) -> UInt16 {
        switch modifier {
        case .control: 29
        case .shift: 42
        case .option: 56
        case .command: 125
        }
    }

    public static let all: [UInt16] = (Array(byName.values) + KeyModifier.allCases.map(code(for:))).sorted()
}
