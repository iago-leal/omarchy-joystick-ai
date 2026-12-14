import Testing
@testable import JoystickCore

@Suite struct PaddleFilterTests {
    private func ms(_ value: Double) -> UInt64 { UInt64((1000 + value) * 1e6) }

    /// Tempos medidos no GameSir G8+.
    @Test(arguments: [(ButtonID.square, ButtonID.l4, 126.4, 217.3), (.square, .l4, 124.6, 219.2),
                      (.triangle, .r4, 240.3, 250.0), (.triangle, .r4, 250.4, 243.7)])
    func gravacaoViraOBotaoTraseiro(button: ButtonID, paddle: ButtonID, gap: Double, hold: Double) {
        var filter = PaddleFilter()
        #expect(filter.press(.l1, at: ms(0)) == false)
        #expect(filter.press(button, at: ms(gap)) == true)
        #expect(filter.isUndecided)
        #expect(UInt64(hold * 1e6) < PaddleFilter.decisionNs(for: button))
        #expect(filter.release(button, at: ms(gap + hold)) == .paddle(paddle))
        #expect(filter.hasPaddles && !filter.isUndecided)
        #expect(filter.release(.l1, at: ms(gap + hold + 600)) == .none)
    }

    @Test func aMaoForaDoRitmoNaoEspera() {
        var filter = PaddleFilter()
        _ = filter.press(.l1, at: ms(0))
        #expect(filter.press(.triangle, at: ms(180)) == false)
        #expect(filter.release(.triangle, at: ms(260)) == .none)
        // O segundo botão do mesmo L1 não é gravação, ainda que caia no ritmo.
        #expect(filter.press(.square, at: ms(125)) == false)
        #expect(!filter.hasPaddles)
    }

    @Test func coincidenciaNoApertarSeDesfaz() {
        var filter = PaddleFilter()
        _ = filter.press(.l1, at: ms(0))
        #expect(filter.press(.triangle, at: ms(250)) == true)
        #expect(filter.release(.triangle, at: ms(340)) == .hand)

        // O L1 solto antes do botão.
        _ = filter.press(.l1, at: ms(1000))
        #expect(filter.press(.square, at: ms(1125)) == true)
        #expect(filter.release(.l1, at: ms(1200)) == .hand)
        #expect(filter.release(.square, at: ms(1343)) == .none)

        // Segurado além da gravação.
        _ = filter.press(.l1, at: ms(2000))
        #expect(filter.press(.square, at: ms(2125)) == true)
        filter.expire()
        #expect(!filter.isUndecided)
        #expect(filter.release(.square, at: ms(2343)) == .none)
        #expect(!filter.hasPaddles)
    }

    @Test func soAtrasaEmControleComTraseiros() {
        var filter = PaddleFilter()
        _ = filter.press(.l1, at: ms(0))
        #expect(filter.delayNs(for: .cross, at: ms(100)) == nil)
        _ = filter.press(.square, at: ms(125))
        _ = filter.release(.square, at: ms(343))
        #expect(filter.delayNs(for: .cross, at: ms(400)) == nil)
        _ = filter.release(.l1, at: ms(918))
        #expect(filter.delayNs(for: .cross, at: ms(950)) == nil)

        _ = filter.press(.l1, at: ms(2000))
        #expect(filter.delayNs(for: .cross, at: ms(2100)) == 162_000_000)
        #expect(filter.delayNs(for: .square, at: ms(2100)) == nil)
        #expect(filter.delayNs(for: .cross, at: ms(2300)) == nil)
    }

    // MARK: configuração

    private let copy = TriggerAction.chord(KeyChord(8, [.command]), repeats: false)
    private let newTab = TriggerAction.chord(KeyChord(17, [.control]), repeats: false)

    @Test func semAcaoPropriaFazOMesmoQueAGravacao() {
        var config = ShortcutConfig(modifiers: [.l1: [], .l2: []], layers: [.l1: [.square: copy]])
        #expect(config.resolvedAction(for: .l4, in: nil) == .init(action: copy, inherited: true))
        #expect(config.resolvedAction(for: .l4, in: .l2).action == copy)
        #expect(ActionSummary.text(for: .l4, layer: nil, in: config, naming: .omarchy) == "Super+C (como L1 + □)")

        config.layers[nil] = [.l4: newTab]
        #expect(config.resolvedAction(for: .l4, in: nil) == .init(action: newTab, inherited: false))
        #expect(config.resolvedAction(for: .square, in: .l1).action == copy)
        config.layers[nil] = [.l4: TriggerAction.none]
        #expect(config.resolvedAction(for: .l4, in: nil).action == TriggerAction.none)
    }

    @Test func traseiroNaoEModificador() {
        var draft = EditorDraft(base: OmarchyDefaults.document)
        #expect(throws: EditorOperationError.paddle) { try draft.setModifier(.l4, keys: []) }
        let config = ShortcutConfig(modifiers: [.r4: []])
        #expect(ShortcutConfigValidation.validate(config) == [ShortcutIssue(path: "shortcuts.modifiers.r4", rule: .paddleAsModifier)])
    }

    @Test func painelDoEditor() {
        let editor = OmarchyEditor(current: OmarchyDefaults.document) { _, _ in .saved }
        editor.handle(.init(.selectButton, id: "r4"))
        #expect(editor.page.panel.momentary)
        #expect(editor.page.panel.kinds.first { $0.selected } == .init(id: "inherit", name: "Igual a L1 + △", selected: true))
        #expect(editor.page.panel.inherited == "Faz o mesmo que L1 + △: Shift+Tab.")
        editor.handle(.init(.setKind, id: "none"))
        #expect(editor.draft.document.shortcuts.layers[nil]?[.r4] == TriggerAction.none)
        editor.handle(.init(.setKind, id: "inherit"))
        #expect(!editor.draft.isDirty)
    }

    @Test func ferramentasDaIA() throws {
        let bench = McpServerTests.Bench()
        try bench.call("alterar_atalhos", #"{"mudancas":[{"botao":"l4","tipo":"teclas","teclas":"Super+C"}]}"#)
        #expect(bench.config.layers[nil]?[.l4] == copy)
        #expect(try bench.call("ver_atalhos").contains("- l4 [L4]: Super+C"))
        try bench.call("alterar_atalhos", #"{"mudancas":[{"botao":"l4","tipo":"herdar"}]}"#)
        #expect(bench.config.layers[nil]?[.l4] == nil)
        try bench.call("definir_modificador", #"{"botao":"l4","ativo":true}"#, fails: true)
    }
}
