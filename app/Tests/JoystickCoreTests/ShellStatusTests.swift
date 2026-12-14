import Testing
@testable import JoystickCore

@Suite struct ShellStatusTests {
    @Test func rotulos() {
        #expect(ShellStatus.label(PaletteItem("/clear", pressEnter: false)) == "/clear")
        #expect(ShellStatus.label(PaletteItem("/reversa-add ", pressEnter: false)) == "/reversa-add …")
        #expect(ShellStatus.label(PaletteItem("/reversa-add ", pressEnter: false, label: "Somar")) == "Somar")
        #expect(ShellStatus.label(PaletteItem(String(repeating: "a", count: 900), pressEnter: false)).count == 121)
    }

    @Test func carga() {
        var status = ShellStatus()
        status.set(charge: .known(percent: 12, charging: false, low: true))
        #expect(status.controller && status.percent == 12 && status.low)
        status.set(charge: .unavailable)
        #expect(status.controller && status.percent == nil && !status.low)
        status.set(charge: .noController)
        #expect(!status.controller)
    }
}
