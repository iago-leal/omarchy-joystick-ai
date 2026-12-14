import Foundation

/// Modo jogo: o controle fica para o jogo, e o app só escuta o botão PS segurado.
///
/// Segue a janela em foco. Segurar PS inverte o que estiver valendo, até a próxima vez em que um jogo ganhar ou perder
/// o foco.
public struct GameMode: Equatable, Sendable {
    /// Quanto segurar PS para inverter; um toque continua com a ação do botão.
    public static let holdMs = 1500

    public private(set) var gameFocused = false
    private var override: Bool?

    public init() {}

    public var isActive: Bool { override ?? gameFocused }
    /// Se o estado atual veio do botão, e não da janela.
    public var isManual: Bool { override != nil }

    public mutating func focusChanged(isGame: Bool) {
        guard isGame != gameFocused else { return }
        gameFocused = isGame
        override = nil
    }

    public mutating func toggle() { override = !isActive }
}

/// Janela em foco, como o `hyprctl -j activewindow` a descreve. Sem janela, ele responde um objeto vazio.
public struct FocusedWindow: Decodable, Equatable, Sendable {
    public var windowClass: String
    public var pid: Int32
    public var fullscreen: Int
    public var contentType: String

    private enum CodingKeys: String, CodingKey { case windowClass = "class", pid, fullscreen, contentType }

    public init(windowClass: String = "", pid: Int32 = 0, fullscreen: Int = 0, contentType: String = "none") {
        self.windowClass = windowClass
        self.pid = pid
        self.fullscreen = fullscreen
        self.contentType = contentType
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        windowClass = try values.decodeIfPresent(String.self, forKey: .windowClass) ?? ""
        pid = try values.decodeIfPresent(Int32.self, forKey: .pid) ?? 0
        fullscreen = try values.decodeIfPresent(Int.self, forKey: .fullscreen) ?? 0
        contentType = try values.decodeIfPresent(String.self, forKey: .contentType) ?? "none"
    }

    /// Tela cheia de verdade; 1 é só maximizada.
    public var isFullscreen: Bool { fullscreen & 2 != 0 }

    private static let prefixes = ["steam_app_", "gamescope", "retroarch", "com.libretro.retroarch", "dolphin-emu",
                                   "org.dolphinemu.", "pcsx2", "net.pcsx2.", "duckstation", "org.duckstation.", "ppsspp",
                                   "org.ppsspp.", "rpcs3", "net.rpcs3.", "ryujinx", "moonlight", "com.moonlight_stream."]
    private static let browsers = ["brave", "chrom", "google-chrome", "firefox", "org.mozilla.", "zen", "librewolf",
                                   "vivaldi", "microsoft-edge", "opera", "helium"]

    /// Reconhecida sem olhar o processo.
    public var isKnownGame: Bool {
        let name = windowClass.lowercased()
        if contentType == "game" || Self.prefixes.contains(where: name.hasPrefix) { return true }
        // O Big Picture; a janela comum do Steam continua no mouse.
        if name == "steam" { return isFullscreen }
        // Os joguinhos do Omarchy abrem como aplicativo da web.
        return name.contains("__game-vibes-")
    }

    /// Se vale olhar se o processo está lendo o controle: um jogo nativo em tela cheia. Navegadores ficam de fora, porque
    /// qualquer página pode abrir o controle, e um vídeo em tela cheia ficaria sem o mouse.
    public var mayBeGame: Bool {
        let name = windowClass.lowercased()
        return !isKnownGame && isFullscreen && pid > 0 && !Self.browsers.contains(where: name.hasPrefix)
    }
}
