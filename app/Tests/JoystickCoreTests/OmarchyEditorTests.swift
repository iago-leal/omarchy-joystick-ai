import Foundation
import Testing
@testable import JoystickCore

@Suite struct OmarchyEditorTests {
    final class Disk {
        var saved: [ShortcutsDocument] = []
        var outcome = OmarchyEditor.SaveOutcome.saved
    }

    static func make(_ disk: Disk = Disk()) -> OmarchyEditor {
        OmarchyEditor(current: OmarchyDefaults.document) { document, confirmed in
            if disk.outcome == .saved || confirmed { disk.saved.append(document); return .saved }
            return disk.outcome
        }
    }

    @Test func nomesDoOmarchyNaFigura() {
        let figure = Self.make().page.figure
        func item(_ id: ButtonID) -> FigureButton { figure.buttons.first { $0.id == id.rawValue }! }
        #expect(item(.options).summary == "Super+Espaço")
        #expect(item(.options).label == "+ Options")
        #expect(item(.create).kind == .modifier)
        #expect(item(.square).summary == "Backspace")
        #expect(item(.r3).summary == "Alt+Espaço")
        #expect(KeyCatalog.display(KeyChord(KeyChord.tab, [.shift, .command]), naming: .omarchy) == "Super+Shift+Tab")
        #expect(KeyCatalog.display(KeyChord(KeyChord.equal, [.shift, .command]), naming: .omarchy) == "Super++")
    }

    @Test func trocaTeclaESalva() {
        let disk = Disk()
        let editor = Self.make(disk)
        editor.handle(.init(.selectButton, id: "l3"))
        #expect(editor.page.panel.kinds.first { $0.selected }?.id == "none")
        editor.handle(.init(.setKind, id: "chord"))
        editor.handle(.init(.pickKey, id: "tab"))
        editor.handle(.init(.toggleChordModifier, id: "command"))
        #expect(editor.page.panel.chord?.display == "Super+Tab")
        #expect(editor.page.canSave)
        editor.handle(.init(.save))
        #expect(disk.saved.first?.shortcuts.layers[nil]?[.l3] == .chord(KeyChord(KeyChord.tab, [.command]), repeats: false))
        #expect(!editor.page.dirty)
    }

    @Test func gravadoPeloTecladoMantemRepeticao() {
        let editor = Self.make()
        editor.handle(.init(.selectButton, id: "square"))
        editor.handle(.init(.recordChord, id: "z", modifiers: ["control", "shift"]))
        #expect(editor.draft.document.shortcuts.layers[nil]?[.square] == .chord(KeyChord(0x06, [.control, .shift]), repeats: true))
        editor.handle(.init(.recordChord, id: "inexistente"))
        #expect(editor.page.panel.chord?.display == "Ctrl+Shift+Z")
    }

    @Test func textoVazioImpedeSalvarETextoLongoERecusado() {
        let disk = Disk()
        let editor = Self.make(disk)
        editor.handle(.init(.selectLayer, id: "l1"))
        editor.handle(.init(.selectButton, id: "circle"))
        #expect(editor.page.panel.inherited == "Faz o mesmo que na base: Esc.")
        editor.handle(.init(.setKind, id: "text"))
        #expect(editor.page.problemCount == 1 && !editor.page.canSave)
        editor.handle(.init(.save))
        #expect(disk.saved.isEmpty)
        editor.handle(.init(.setText, text: "sim"))
        #expect(editor.page.canSave)
        editor.handle(.init(.setText, text: String(repeating: "a", count: 1_001)))
        #expect(editor.page.panel.text?.text == "sim")
        #expect(editor.page.notices.first?.isError == true)
    }

    @Test func modificadorCriadoEDesfeito() {
        let editor = Self.make()
        editor.handle(.init(.selectButton, id: "l3"))
        editor.handle(.init(.setModifier, on: true))
        editor.handle(.init(.toggleHeldKey, id: "command"))
        #expect(editor.draft.document.shortcuts.modifiers[.l3] == [.command])
        editor.handle(.init(.selectLayer, id: "l3"))
        #expect(editor.layer == .l3)
        editor.handle(.init(.setModifier, on: false))
        #expect(editor.layer == nil)
        #expect(!editor.page.dirty)
    }

    @Test func botaoDeApontamentoNaoMuda() {
        let editor = Self.make()
        editor.handle(.init(.selectButton, id: "r2"))
        #expect(editor.page.panel.fixed != nil && editor.page.panel.kinds.isEmpty)
        editor.handle(.init(.setKind, id: "chord"))
        #expect(!editor.page.dirty)
    }

    @Test func identificacaoSoComOModoLigado() {
        let editor = Self.make()
        editor.identified(.ps)
        #expect(editor.button == .cross)
        editor.handle(.init(.identify, on: true))
        editor.identified(.ps)
        #expect(editor.button == .ps)
    }

    @Test func conflitoComOArquivo() {
        let editor = Self.make()
        var other = OmarchyDefaults.document
        other.shortcuts.layers[nil]?[.l3] = .chord(KeyChord(KeyChord.tab), repeats: false)
        editor.configChanged(current: other, invalid: nil)
        #expect(editor.draft.document == other && editor.page.notices.isEmpty)

        editor.handle(.init(.selectButton, id: "ps"))
        editor.handle(.init(.setKind, id: "none"))
        let mine = editor.draft.document
        editor.configChanged(current: OmarchyDefaults.document, invalid: nil)
        #expect(editor.page.notices.first?.actions.map(\.op) == [.reloadFromFile, .keepChanges])
        editor.handle(.init(.keepChanges))
        #expect(editor.draft.document == mine && editor.page.dirty)
        #expect(editor.page.notices.map(\.text) == ["Nenhum botão abre a paleta."])
        editor.handle(.init(.discard))
        #expect(editor.draft.document == OmarchyDefaults.document)
    }

    @Test func paletaIncluiMoveEditaERemove() {
        let editor = Self.make()
        let original = OmarchyDefaults.document.palette
        editor.handle(.init(.insertPaletteItem, index: 0))
        #expect(editor.page.palette.items[0].problems.count == 1 && !editor.page.canSave)
        editor.handle(.init(.setPaletteText, text: "/novo", index: 0))
        editor.handle(.init(.setPaletteLabel, text: "Novo", index: 0))
        editor.handle(.init(.setPaletteEnter, on: true, index: 0))
        editor.handle(.init(.movePaletteItem, index: 0, to: 2))
        #expect(editor.draft.document.palette[2] == PaletteItem("/novo", pressEnter: true, label: "Novo"))
        editor.handle(.init(.movePaletteItem, index: 2, to: 1))
        #expect(editor.draft.document.palette[1].text == "/novo" && editor.page.canSave)
        editor.handle(.init(.removePaletteItem, index: 1))
        #expect(editor.draft.document.palette == original)
    }

    @Test func todasAsOpcoesDoMacAparecem() {
        let editor = Self.make()
        editor.handle(.init(.selectLayer, id: "l1"))
        #expect(editor.page.panel.kinds.map(\.id) == ["chord", "systemShortcut", "text", "openPalette", "none", "inherit"])
        editor.handle(.init(.setKind, id: "systemShortcut"))
        #expect(editor.page.panel.system?.map(\.id) == SystemShortcut.allCases.map(\.name))
        editor.handle(.init(.setKind, id: "chord"))
        #expect(editor.page.panel.chord?.groups.flatMap(\.keys).count == KeyCatalog.entries.count + KeyCatalog.composedKeys.count)
        #expect(editor.page.panel.chord?.modifiers.count == KeyModifier.allCases.count)
    }

    @Test func restaurarComArquivoQuebradoPedeACopia() {
        let disk = Disk()
        disk.outcome = .needsBackupConfirmation(line: 3)
        let editor = Self.make(disk)
        editor.handle(.init(.restoreDefaults))
        #expect(disk.saved.isEmpty)
        #expect(editor.page.notices.first?.actions.last?.op == .confirmBackup)
        editor.handle(.init(.confirmBackup))
        #expect(disk.saved == [OmarchyDefaults.document])
        #expect(editor.page.notices.isEmpty)
    }

    @Test func gravacaoNoArquivoPreservaOResto() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        let writer = ConfigWriter(url: url)
        guard case .written(_, created: true, backup: false) = writer.write(OmarchyDefaults.document, confirmBackup: false) else {
            Issue.record("não criou o arquivo"); return
        }
        #expect(ConfigLoader.load(from: url, defaults: ShortcutDefaults.document).shortcuts == OmarchyDefaults.document)

        try Data(#"{"pointer": {"deadzone": 0.2}}"#.utf8).write(to: url)
        _ = writer.write(OmarchyDefaults.document, confirmBackup: false)
        #expect(ConfigLoader.load(from: url).settings.deadzone == 0.2)

        try Data("{".utf8).write(to: url)
        guard case .needsBackupConfirmation = writer.write(OmarchyDefaults.document, confirmBackup: false) else {
            Issue.record("gravou por cima do arquivo quebrado"); return
        }
        _ = writer.write(OmarchyDefaults.document, confirmBackup: true)
        #expect(try Data(contentsOf: folder.appendingPathComponent("config.json.bak")) == Data("{".utf8))
    }
}
