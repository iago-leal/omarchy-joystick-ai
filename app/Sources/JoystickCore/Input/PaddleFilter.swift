import Foundation

/// Reconhece os botões traseiros do GameSir G8+, que não têm código próprio: o controle reproduz uma gravação de
/// L1 + □ (L4) ou L1 + △ (R4) e segura o L1 por mais de meio segundo depois.
///
/// A gravação é distinguida da mão pelo ritmo, medido em 2026-12-14 (14 apertos, variação de até 10 ms): L1 até □,
/// 125 ms, com □ apertado por 218 ms; L1 até △, 250 ms, com △ apertado por 250 ms. Como L4 e R4 têm ação própria, e uma
/// ação errada não se desfaz, o botão só é entregue depois do soltar, quando os dois tempos são conhecidos. Aqui não há
/// relógio nem fila.
public struct PaddleFilter: Sendable {
    public enum Outcome: Equatable, Sendable {
        case none
        /// Era a gravação deste botão traseiro; o L1 é dela e deixa de valer como modificador.
        case paddle(ButtonID)
        /// Era mão: valem os botões como vieram.
        case hand
    }

    public static let modifier = ButtonID.l1
    static let recordings: [ButtonID: (paddle: ButtonID, gapMs: Double, holdMs: Double)] = [
        .square: (.l4, 125, 218), .triangle: (.r4, 250, 250),
    ]
    static let toleranceMs = 12.0
    /// Depois disso, nenhuma gravação ainda pode trazer o seu botão.
    static let windowNs: UInt64 = 262_000_000

    private var modifierAt: UInt64?
    /// Botão que veio no ritmo de uma gravação e ainda não foi solto.
    private var candidate: (button: ButtonID, at: UInt64)?
    /// Este L1 já foi decidido: ou a gravação terminou, ou outro botão gravado veio fora do ritmo.
    private var decided = false
    /// Se este controle já mostrou uma gravação inteira. Só nele vale atrasar os outros botões: um DualShock 4 não tem
    /// traseiros.
    public private(set) var hasPaddles = false

    public init() {}

    public var isUndecided: Bool { candidate != nil }

    /// Se o botão pode ser de uma gravação: quem chama o retém até `release` ou `expire` decidir, no máximo por
    /// `decisionNs(for:)`.
    public mutating func press(_ button: ButtonID, at t: UInt64) -> Bool {
        if button == Self.modifier {
            (modifierAt, candidate, decided) = (t, nil, false)
            return false
        }
        guard let start = modifierAt, candidate == nil, !decided, let recording = Self.recordings[button] else { return false }
        guard Self.matches(t, since: start, recording.gapMs) else { decided = true; return false }
        candidate = (button, t)
        return true
    }

    public mutating func release(_ button: ButtonID, at t: UInt64) -> Outcome {
        if button == Self.modifier {
            // A gravação solta o L1 por último.
            let wasUndecided = isUndecided
            (modifierAt, candidate, decided) = (nil, nil, false)
            return wasUndecided ? .hand : .none
        }
        guard let pressed = candidate, pressed.button == button, let recording = Self.recordings[button] else { return .none }
        (candidate, decided) = (nil, true)
        guard Self.matches(t, since: pressed.at, recording.holdMs) else { return .hand }
        hasPaddles = true
        return .paddle(recording.paddle)
    }

    /// O botão retido passou do tempo da gravação sem ser solto: era mão.
    public mutating func expire() {
        if isUndecided { (candidate, decided) = (nil, true) }
    }

    /// Esquece o L1 e o botão em curso.
    public mutating func reset() { (modifierAt, candidate, decided) = (nil, nil, false) }

    /// Espera máxima pelo soltar de um botão retido, com folga para o relógio de quem agenda.
    public static func decisionNs(for button: ButtonID) -> UInt64 {
        UInt64(((recordings[button]?.holdMs ?? 0) + toleranceMs + 8) * 1e6)
    }

    /// Quanto esperar antes de entregar um botão apertado logo depois do L1, quando ainda não dá para saber se o L1 é
    /// de uma gravação; `nil` para entregar já.
    public func delayNs(for button: ButtonID, at t: UInt64) -> UInt64? {
        guard hasPaddles, let start = modifierAt, !decided, button != Self.modifier,
              Self.recordings[button] == nil, t >= start, t - start < Self.windowNs else { return nil }
        return Self.windowNs - (t - start)
    }

    private static func matches(_ t: UInt64, since start: UInt64, _ expectedMs: Double) -> Bool {
        t >= start && abs(Double(t - start) / 1e6 - expectedMs) <= toleranceMs
    }
}
