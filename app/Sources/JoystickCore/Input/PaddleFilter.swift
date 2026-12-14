import Foundation

/// Reconhece os botões traseiros do GameSir G8+, que não têm código próprio: o controle reproduz uma gravação de
/// L1 + □ (L4) ou L1 + △ (R4) e segura o L1 por mais de meio segundo depois. Um botão apertado nesse intervalo cairia
/// na camada L1 sem que ninguém estivesse segurando L1.
///
/// A gravação é distinguida da mão pelo ritmo, medido em 2026-12-14 (14 apertos, variação de até 10 ms): L1 até □,
/// 125 ms, com □ apertado por 218 ms; L1 até △, 250 ms, com △ apertado por 250 ms. Aqui não há relógio nem fila.
public struct PaddleFilter: Sendable {
    public enum Effect: Equatable, Sendable {
        case none
        /// O L1 é da gravação: deixa de valer como modificador depois deste botão.
        case lift
        /// Era mão: o L1 volta a valer.
        case restore
    }

    public static let modifier = ButtonID.l1
    static let recordings: [ButtonID: (gapMs: Double, holdMs: Double)] = [.square: (125, 218), .triangle: (250, 250)]
    static let toleranceMs = 12.0
    /// Depois disso, nenhuma gravação ainda pode trazer o seu botão.
    static let windowNs: UInt64 = 262_000_000

    private var modifierAt: UInt64?
    private var paddle: (button: ButtonID, at: UInt64)?
    /// Outro botão gravado já veio com este L1, fora do ritmo.
    private var byHand = false
    /// Se este controle já mostrou uma gravação inteira. Só nele vale atrasar botões: um DualShock 4 não tem traseiros.
    public private(set) var hasPaddles = false

    public init() {}

    public mutating func press(_ button: ButtonID, at t: UInt64) -> Effect {
        if button == Self.modifier {
            (modifierAt, paddle, byHand) = (t, nil, false)
            return .none
        }
        guard let start = modifierAt, paddle == nil, !byHand, let recording = Self.recordings[button] else { return .none }
        guard Self.matches(t, since: start, recording.gapMs) else { byHand = true; return .none }
        paddle = (button, t)
        return .lift
    }

    public mutating func release(_ button: ButtonID, at t: UInt64) -> Effect {
        if button == Self.modifier {
            (modifierAt, paddle, byHand) = (nil, nil, false)
            return .none
        }
        guard let pressed = paddle, pressed.button == button, let recording = Self.recordings[button] else { return .none }
        if Self.matches(t, since: pressed.at, recording.holdMs) { hasPaddles = true; return .none }
        (paddle, byHand) = (nil, true)
        return .restore
    }

    /// Quanto esperar antes de entregar um botão apertado logo depois do L1, quando ainda não dá para saber se o L1 é
    /// de uma gravação; `nil` para entregar já.
    public func delayNs(for button: ButtonID, at t: UInt64) -> UInt64? {
        guard hasPaddles, let start = modifierAt, paddle == nil, !byHand, button != Self.modifier,
              Self.recordings[button] == nil, t >= start, t - start < Self.windowNs else { return nil }
        return Self.windowNs - (t - start)
    }

    private static func matches(_ t: UInt64, since start: UInt64, _ expectedMs: Double) -> Bool {
        t >= start && abs(Double(t - start) / 1e6 - expectedMs) <= toleranceMs
    }
}
