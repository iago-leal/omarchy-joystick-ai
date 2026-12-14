import Testing
@testable import JoystickCore

@Suite struct PaddleFilterTests {
    private func ms(_ value: Double) -> UInt64 { UInt64((1000 + value) * 1e6) }

    /// Tempos medidos no GameSir G8+.
    @Test(arguments: [(ButtonID.square, 126.4, 217.3), (.square, 124.6, 219.2), (.triangle, 240.3, 250.0), (.triangle, 250.4, 243.7)])
    func gravacaoSoltaOModificador(button: ButtonID, gap: Double, hold: Double) {
        var filter = PaddleFilter()
        #expect(filter.press(.l1, at: ms(0)) == .none)
        #expect(filter.press(button, at: ms(gap)) == .lift)
        #expect(filter.release(button, at: ms(gap + hold)) == .none)
        #expect(filter.hasPaddles)
        #expect(filter.release(.l1, at: ms(gap + hold + 600)) == .none)
    }

    @Test func aMaoContinuaNaCamada() {
        var filter = PaddleFilter()
        _ = filter.press(.l1, at: ms(0))
        #expect(filter.press(.triangle, at: ms(180)) == .none)
        #expect(filter.release(.triangle, at: ms(260)) == .none)
        // O segundo botão do mesmo L1 não é gravação, ainda que caia no ritmo.
        #expect(filter.press(.square, at: ms(125)) == .none)
        #expect(!filter.hasPaddles)
    }

    @Test func coincidenciaNoApertarSeDesfazNoSoltar() {
        var filter = PaddleFilter()
        _ = filter.press(.l1, at: ms(0))
        #expect(filter.press(.square, at: ms(125)) == .lift)
        #expect(filter.release(.square, at: ms(205)) == .restore)
        #expect(!filter.hasPaddles)
    }

    @Test func soAtrasaEmControleComTraseiros() {
        var filter = PaddleFilter()
        _ = filter.press(.l1, at: ms(0))
        #expect(filter.delayNs(for: .cross, at: ms(100)) == nil)
        _ = filter.press(.square, at: ms(125))
        _ = filter.release(.square, at: ms(343))
        _ = filter.release(.l1, at: ms(918))
        #expect(filter.delayNs(for: .cross, at: ms(950)) == nil)

        _ = filter.press(.l1, at: ms(2000))
        #expect(filter.delayNs(for: .cross, at: ms(2100)) == 162_000_000)
        #expect(filter.delayNs(for: .square, at: ms(2100)) == nil)
        #expect(filter.delayNs(for: .cross, at: ms(2300)) == nil)
        _ = filter.press(.square, at: ms(2125))
        #expect(filter.delayNs(for: .cross, at: ms(2130)) == nil)
    }
}
