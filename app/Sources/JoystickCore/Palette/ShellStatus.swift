import Foundation

/// Estado que o app publica para a barra do Omarchy: controle, carga, erro do arquivo e paleta. Os textos da interface
/// ficam no plugin, que segue o idioma do sistema.
public struct ShellStatus: Codable, Equatable, Sendable {
    /// Um rótulo maior que isso não cabe na tela, e o estado inteiro vai a cada passo da seleção.
    public static let labelLimit = 120

    public var controller = false
    /// `nil` quando não há controle ou ele não informa a carga.
    public var percent: Int?
    public var charging = false
    public var low = false
    public var invalidConfig = false
    /// Linha do erro no arquivo, quando conhecida.
    public var invalidLine: Int?
    /// Itens configurados; a entrada fixa "Editar atalhos" vem depois deles e é escrita pelo plugin.
    public var items: [String] = []
    public var paletteOpen = false
    public var selection = 0
    public var gameMode = false
    /// Ligado ou desligado pelo botão, e não pela janela em foco.
    public var gameModeManual = false

    public init() {}

    public mutating func set(charge: ChargeDisplay) {
        controller = charge != .noController
        (percent, charging, low) = (nil, false, false)
        if case .known(let percent, let charging, let low) = charge {
            (self.percent, self.charging, self.low) = (percent, charging, low)
        }
    }

    /// Rótulo, ou o texto; texto terminado em espaço espera complemento, e as reticências mostram isso.
    public static func label(_ item: PaletteItem) -> String {
        let text = item.label.isEmpty && item.text.hasSuffix(" ")
            ? item.text.trimmingCharacters(in: .whitespaces) + " …" : item.displayText
        return ActionSummary.truncated(text, limit: labelLimit)
    }
}
