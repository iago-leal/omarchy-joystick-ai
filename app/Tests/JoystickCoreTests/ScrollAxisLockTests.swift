import Testing
@testable import JoystickCore

@Suite struct ScrollAxisLockTests {
    @Test func descerComSobraLateralSoRolaNaVertical() {
        var lock = ScrollAxisLock()
        #expect(lock.filter(x: 0.3, y: -0.9) == (0, -0.9))
        #expect(lock.filter(x: 0.6, y: -0.7) == (0, -0.7))
    }

    @Test func diagonalNoComecoPrefereAVertical() {
        var lock = ScrollAxisLock()
        #expect(lock.filter(x: 0.7, y: 0.5) == (0, 0.5))
    }

    @Test func horizontalClaraRolaDeLadoESeMantemPertoDaDiagonal() {
        var lock = ScrollAxisLock()
        #expect(lock.filter(x: 0.9, y: 0.2) == (0.9, 0))
        #expect(lock.filter(x: 0.6, y: 0.7) == (0.6, 0))
        #expect(lock.filter(x: 0.3, y: 0.8) == (0, 0.8))
    }

    @Test func voltarAoCentroEsqueceOEixo() {
        var lock = ScrollAxisLock()
        _ = lock.filter(x: 1, y: 0)
        #expect(lock.filter(x: 0, y: 0) == (0, 0))
        #expect(lock.filter(x: 0.6, y: 0.6) == (0, 0.6))
    }
}
