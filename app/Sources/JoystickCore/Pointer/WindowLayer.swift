import Foundation

/// R2 com o direcional age sobre a janela ativa no Omarchy, como os gestos de quatro dedos do trackpad.
///
/// R2 também é o clique direito. Por isso o clique espera o soltar, e só sai num toque curto em que o direcional não
/// foi usado. Fica fora da configuração de atalhos, que não aceita os botões de apontamento como modificadores (RN-05).
///
/// Com L2 já segurado, R2 é o botão direito de verdade, que desce e sobe com ele: L2 pode manter Super, e Super com o
/// botão direito arrastado redimensiona a janela.
///
/// Options e L2 juntos, em qualquer ordem, com as setas verticais levam a janela ao scratchpad e a trazem de volta.
/// Também fica fora da configuração, que só aceita um modificador por camada (RN-03).
public struct WindowLayer: Sendable {
    /// Segurar R2 além disso e soltar sem usar o direcional é desistência, e não clique.
    public static let tapNs: UInt64 = 500_000_000

    public enum Action: Equatable, Sendable {
        case fullscreen, restore, moveToLeftWorkspace, moveToRightWorkspace
        case sendToScratchpad, returnFromScratchpad
    }

    public enum Output: Equatable, Sendable {
        /// O botão segue o caminho normal.
        case pass
        /// O botão pertence à camada e não faz mais nada.
        case consumed
        case window(Action)
        case rightClick
    }

    /// Só valem enquanto os dois forem modificadores na configuração.
    private static let scratchpadModifiers: Set<ButtonID> = [.options, .l2]

    private var pressedAt: UInt64?
    private var used = false
    /// R2 desceu como botão direito e deve subir do mesmo jeito, mesmo que L2 seja solto antes.
    private var dragging = false
    private var consumed: Set<ButtonID> = []

    public init() {}

    /// `modifiers` são os modificadores da configuração segurados neste instante.
    public mutating func handle(_ button: ButtonID, pressed: Bool, timeNs: UInt64,
                                modifiers: Set<ButtonID> = []) -> Output {
        if button == .r2 {
            if pressed {
                dragging = modifiers.contains(.l2)
                if dragging { return .pass }
                pressedAt = timeNs
                used = false
                return .consumed
            }
            if dragging {
                dragging = false
                return .pass
            }
            defer { pressedAt = nil }
            guard let pressedAt, !used, timeNs >= pressedAt, timeNs - pressedAt <= Self.tapNs else { return .consumed }
            return .rightClick
        }
        guard pressed else { return consumed.remove(button) == nil ? .pass : .consumed }
        let action: Action?
        if pressedAt != nil {
            action = Self.action(for: button)
        } else if modifiers.isSuperset(of: Self.scratchpadModifiers) {
            action = Self.scratchpadAction(for: button)
        } else {
            action = nil
        }
        guard let action else { return .pass }
        used = true
        consumed.insert(button)
        return .window(action)
    }

    private static func scratchpadAction(for button: ButtonID) -> Action? {
        switch button {
        case .dpadUp: .sendToScratchpad
        case .dpadDown: .returnFromScratchpad
        default: nil
        }
    }

    private static func action(for button: ButtonID) -> Action? {
        switch button {
        case .dpadUp: .fullscreen
        case .dpadDown: .restore
        case .dpadLeft: .moveToLeftWorkspace
        case .dpadRight: .moveToRightWorkspace
        default: nil
        }
    }
}
