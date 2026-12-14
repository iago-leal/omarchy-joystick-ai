import Foundation
import Testing
@testable import JoystickCore

@Suite struct McpServerTests {
    /// Arquivo de atalhos em memória, com o servidor em cima.
    final class Bench {
        var loaded = ConfigLoadResult(settings: PointerSettings(), status: .defaults, reason: nil, issues: [], shortcuts: OmarchyDefaults.document)
        var saves = 0
        var opened = 0
        lazy var server = McpServer(tools: ShortcutTools(environment: .init(
            load: { self.loaded },
            save: { self.loaded.shortcuts = $0; self.saves += 1; return nil },
            appIsRunning: { true }, openEditor: { self.opened += 1 })))
        var config: ShortcutConfig { loaded.shortcuts.shortcuts }

        func request(_ json: String) throws -> JSONValue {
            try JSONDecoder().decode(JSONValue.self, from: Data(#require(server.respond(to: json)).utf8))
        }

        @discardableResult func call(_ tool: String, _ arguments: String = "{}", fails: Bool = false) throws -> String {
            let response = try request(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"\#(tool)","arguments":\#(arguments)}}"#)
            #expect(response["id"] == 7 && response["result"]?["isError"] == .bool(fails))
            guard case .array(let content)? = response["result"]?["content"] else { return "" }
            return content.first?["text"]?.stringValue ?? ""
        }
    }

    @Test func conversaInicial() throws {
        let bench = Bench()
        let hello = try bench.request(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#)
        #expect(hello["result"]?["protocolVersion"] == "2025-03-26")
        let newer = try bench.request(#"{"jsonrpc":"2.0","id":"a","method":"initialize","params":{"protocolVersion":"2099-01-01"}}"#)
        #expect(newer["id"] == "a" && newer["result"]?["protocolVersion"] == "2025-06-18")
        #expect(bench.server.respond(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(try bench.request("{")["error"]?["code"] == -32700)
        #expect(try bench.request(#"{"id":1,"method":"resources/list"}"#)["error"]?["code"] == -32601)
        guard case .array(let tools)? = try bench.request(#"{"id":1,"method":"tools/list"}"#)["result"]?["tools"] else {
            Issue.record("sem ferramentas"); return
        }
        #expect(tools.count == 7)
        // Toda ferramenta anunciada existe.
        for tool in tools {
            let reply = try bench.request(#"{"id":1,"method":"tools/call","params":{"name":"\#(tool["name"]!.stringValue!)"}}"#)
            #expect(!reply.jsonString().contains("ferramenta desconhecida"))
        }
    }

    @Test func atalhoEscritoVoltaIgual() {
        for choice in KeyGroup.allCases.flatMap(KeyCatalog.choices(in:)) {
            for modifiers: Set<KeyModifier> in [[], [.command], [.control, .shift], [.command, .control, .option, .shift]] {
                let chord = choice.applied(to: KeyChord(0, modifiers))
                #expect(ChordText.parse(KeyCatalog.display(chord, naming: .omarchy)) == chord)
            }
        }
        #expect(ChordText.parse("ctrl + c") == KeyChord(0x08, [.control]))
        #expect(ChordText.parse("Backspace") == KeyChord(KeyChord.delete))
        #expect(ChordText.parse("Delete") == KeyChord(0x75))
        #expect(ChordText.parse("Super+up") == KeyChord(KeyChord.upArrow, [.command]))
        for wrong in ["", "Super", "Super+", "Foo+A", "Ctrl+Foo"] { #expect(ChordText.parse(wrong) == nil) }
    }

    @Test func alteraEDesfaz() throws {
        let bench = Bench()
        let text = try bench.call("alterar_atalhos", """
            {"mudancas":[{"botao":"circle","camada":"l2","tipo":"teclas","teclas":"Ctrl+W","repetir":true},
            {"botao":"l3","tipo":"texto","texto":"oi","enter":true},{"botao":"square","tipo":"acao","acao":"abrir o console"}]}
            """)
        #expect(text.contains("○ na camada L2") && text.contains("→ Ctrl+W"))
        #expect(bench.config.layers[.l2]?[.circle] == .chord(KeyChord(0x0D, [.control]), repeats: true))
        #expect(bench.config.layers[nil]?[.l3] == .text("oi", pressEnter: true))
        #expect(bench.config.layers[nil]?[.square] == .systemShortcut(.applicationWindows))
        #expect(bench.saves == 1)
        try bench.call("desfazer")
        #expect(bench.loaded.shortcuts == OmarchyDefaults.document)
        try bench.call("desfazer", fails: true)

        try bench.call("alterar_atalhos", #"{"mudancas":[{"botao":"l3","tipo":"paleta"}]}"#)
        bench.loaded.shortcuts.palette.removeLast()
        try bench.call("desfazer", fails: true)
        #expect(bench.config.layers[nil]?[.l3] == .openPalette)
    }

    @Test func gravaTudoOuNada() throws {
        let bench = Bench()
        let good = #"{"botao":"l3","tipo":"texto","texto":"oi"}"#
        for bad in [#"{"botao":"r2","tipo":"nenhuma"}"#, #"{"botao":"l1","tipo":"paleta"}"#, #"{"botao":"ps","camada":"l3","tipo":"nenhuma"}"#,
                    #"{"botao":"ps","tipo":"texto","texto":""}"#, #"{"botao":"ps","tipo":"texto","texto":"a\nb"}"#, #"{"botao":"ps","tipo":"herdar"}"#,
                    #"{"botao":"ps","tipo":"teclas","teclas":"Super+Foo"}"#, #"{"botao":"ps","tipo":"acao","acao":"voar"}"#, #"{"botao":"x"}"#] {
            #expect(try bench.call("alterar_atalhos", "{\"mudancas\":[\(good),\(bad)]}", fails: true).hasPrefix("Nada foi alterado."))
        }
        try bench.call("alterar_atalhos", #"{"mudancas":[]}"#, fails: true)
        #expect(bench.saves == 0)
    }

    @Test func arquivoComErroNaoEApagado() throws {
        let bench = Bench()
        bench.loaded.shortcutIssues = [ShortcutIssue(path: "shortcuts.layers.l2", rule: .layerWithoutModifier, line: 9)]
        for tool in ["ver_atalhos", "restaurar_padrao", "desfazer"] {
            _ = try bench.call(tool, fails: true)
        }
        #expect(try bench.call("alterar_paleta", #"{"mudancas":[{"operacao":"remover","item":1}]}"#, fails: true).contains("linha 9"))
        #expect(bench.saves == 0)
    }

    @Test func modificadorPerdeAAcaoEACamadaSaiComEle() throws {
        let bench = Bench()
        try bench.call("definir_modificador", #"{"botao":"options","ativo":true,"segura":["Super"]}"#)
        #expect(bench.config.modifiers[.options] == [.command])
        #expect(bench.config.layers.values.allSatisfy { $0[.options] == nil })
        try bench.call("definir_modificador", #"{"botao":"l2","ativo":false}"#)
        #expect(bench.config.modifiers[.l2] == nil && bench.config.layers[.l2] == nil)
    }

    @Test func paletaAplicaEmOrdem() throws {
        let bench = Bench()
        let original = bench.loaded.shortcuts.palette
        try bench.call("alterar_paleta", """
            {"mudancas":[{"operacao":"incluir","item":1,"texto":"/novo","rotulo":"Novo","enter":true},
            {"operacao":"mover","item":1,"para":3},{"operacao":"alterar","item":3,"enter":false},{"operacao":"remover","item":1}]}
            """)
        #expect(Array(bench.loaded.shortcuts.palette.prefix(3)) == [original[1], PaletteItem("/novo", pressEnter: false, label: "Novo"), original[2]])
        try bench.call("alterar_paleta", #"{"mudancas":[{"operacao":"remover","item":99}]}"#, fails: true)
    }

    @Test func mostraTudoEAbreOEditor() throws {
        let bench = Bench()
        let text = try bench.call("ver_atalhos")
        #expect(text.contains("Camada l2 (com L2 segurado)") && text.contains("- triangle [△]: Espaço"))
        #expect(text.contains("1. ") && text.contains("- l1 [L1]: modificador"))
        try bench.call("abrir_editor")
        #expect(bench.opened == 1)
    }

    @Test func editorAbertoMostraOBotaoMudado() {
        let editor = OmarchyEditor(current: OmarchyDefaults.document) { _, _ in .saved }
        var changed = OmarchyDefaults.document
        changed.shortcuts.layers[.l2]?[.circle] = .openPalette
        editor.configChanged(current: changed, invalid: nil)
        #expect(editor.layer == .l2 && editor.button == .circle)
    }
}
