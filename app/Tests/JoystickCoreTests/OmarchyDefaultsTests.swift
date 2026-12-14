import Foundation
import Testing
@testable import JoystickCore

@Suite struct OmarchyDefaultsTests {
    @Test func todaTeclaDoCatalogoTemCodigoUnicoNoLinux() {
        let codes = KeyCatalog.entries.map { LinuxKeyCodes.code(forMacKey: $0.keyCode) }
        #expect(codes.allSatisfy { $0 != nil })
        #expect(Set(LinuxKeyCodes.all).count == KeyCatalog.entries.count + KeyModifier.allCases.count)
        #expect(LinuxKeyCodes.all.count == KeyCatalog.entries.count + KeyModifier.allCases.count)
    }

    @Test func documentoValidoETodoAtalhoDeSistemaTemEquivalente() {
        #expect(ShortcutConfigValidation.validate(OmarchyDefaults.document).isEmpty)
        for action in OmarchyDefaults.config.layers.values.flatMap(\.values) {
            if case .systemShortcut(let shortcut) = action { #expect(OmarchyDefaults.action(for: shortcut) != nil) }
        }
    }

    @Test func mapaCombinado() {
        func action(_ button: ButtonID, _ layer: ButtonID? = nil) -> TriggerAction {
            OmarchyDefaults.config.resolvedAction(for: button, in: layer).action
        }
        #expect(action(.cross) == .chord(KeyChord(KeyChord.returnKey), repeats: false))
        #expect(action(.dpadUp) == .chord(KeyChord(KeyChord.upArrow), repeats: true))
        #expect(action(.triangle) == .chord(KeyChord(KeyChord.space), repeats: false))
        #expect(action(.triangle, .l1) == .chord(KeyChord(KeyChord.tab, [.shift]), repeats: false))
        #expect(action(.r3) == .chord(KeyChord(KeyChord.space, [.option]), repeats: false))
        #expect(action(.options) == .chord(KeyChord(KeyChord.space, [.command]), repeats: false))
        #expect(OmarchyDefaults.config.isModifier(.create) && !OmarchyDefaults.config.isModifier(.options))
        #expect(action(.ps) == .openPalette)
        #expect(action(.cross, .l1) == .text("CONTINUAR", pressEnter: true))
        #expect(action(.dpadRight, .l2) == .chord(KeyChord(KeyChord.tab, [.command]), repeats: false))
        #expect(action(.dpadDown, .l2) == .systemShortcut(.applicationWindows))
        #expect(action(.dpadUp, .l2) == .systemShortcut(.missionControl))
        #expect(OmarchyDefaults.action(for: .applicationWindows) == .openConsole)
        #expect(OmarchyDefaults.action(for: .missionControl) == .closeConsole)
        #expect(action(.dpadLeft, .create) == .chord(KeyChord(KeyChord.tab, [.option, .shift]), repeats: false))
        #expect(action(.cross, .create) == TriggerAction.none)
    }

    @Test func padroesDoSistemaValemSemArquivoSemSecaoEComErro() {
        let missing = ConfigLoader.load(from: URL(fileURLWithPath: "/nao/existe.json"), defaults: OmarchyDefaults.document)
        #expect(missing.shortcuts == OmarchyDefaults.document)
        for text in [#"{"pointer": {}}"#, "{", "[]", #"{"shortcuts": {"version": 9}}"#] {
            let result = ConfigLoader.parse(data: Data(text.utf8), defaults: OmarchyDefaults.document)
            #expect(result.shortcuts == OmarchyDefaults.document)
        }
    }
}
