import Foundation
import Testing
@testable import JoystickCore

@Suite struct GameModeTests {
    @Test func segueOFocoDoJogo() {
        var mode = GameMode()
        #expect(!mode.isActive)
        mode.focusChanged(isGame: true)
        #expect(mode.isActive && !mode.isManual)
        mode.focusChanged(isGame: false)
        #expect(!mode.isActive)
    }

    @Test func oBotaoInverteAteOFocoDeUmJogoMudar() {
        var mode = GameMode()
        mode.toggle()
        #expect(mode.isActive && mode.isManual)
        // Trocar entre janelas que não são jogos não desfaz a escolha.
        mode.focusChanged(isGame: false)
        #expect(mode.isActive)
        mode.toggle()
        #expect(!mode.isActive)

        mode.focusChanged(isGame: true)
        #expect(mode.isActive && !mode.isManual)
        // Mouse de volta com o jogo em foco.
        mode.toggle()
        #expect(!mode.isActive && mode.isManual)
        mode.focusChanged(isGame: false)
        #expect(!mode.isActive && !mode.isManual)
    }

    @Test(arguments: ["steam_app_1245620", "steam_app_default", "gamescope", "org.DolphinEmu.dolphin-emu", "RetroArch",
                      "chrome-127.0.0.1__game-vibes-Default"])
    func jogosPelaClasse(name: String) { #expect(FocusedWindow(windowClass: name).isKnownGame) }

    @Test(arguments: ["foot", "brave-origin", "steam", "org.omarchy.agent", ""])
    func naoSaoJogos(name: String) {
        let window = FocusedWindow(windowClass: name, pid: 1)
        #expect(!window.isKnownGame && !window.mayBeGame)
    }

    @Test func telaCheia() {
        #expect(FocusedWindow(windowClass: "steam", fullscreen: 2).isKnownGame)
        #expect(FocusedWindow(windowClass: "hollow_knight", pid: 1, fullscreen: 2).mayBeGame)
        #expect(!FocusedWindow(windowClass: "hollow_knight", pid: 1, fullscreen: 1).mayBeGame)
        #expect(!FocusedWindow(windowClass: "brave-origin", pid: 1, fullscreen: 2).mayBeGame)
        #expect(FocusedWindow(windowClass: "x", contentType: "game").isKnownGame)
    }

    @Test func leituraDoHyprctl() throws {
        let window = try JSONDecoder().decode(FocusedWindow.self, from: Data(#"{"class":"foot","pid":7,"fullscreen":2,"contentType":"none","at":[1,2]}"#.utf8))
        #expect(window == FocusedWindow(windowClass: "foot", pid: 7, fullscreen: 2))
        #expect(try JSONDecoder().decode(FocusedWindow.self, from: Data("{}".utf8)) == FocusedWindow())
    }
}
