import Foundation

/// Mensagem de erro devolvida a quem chamou a ferramenta, escrita para a IA corrigir o pedido.
struct ToolError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// Ferramentas com que uma IA lê e altera os atalhos do Omarchy. Cada chamada relê o arquivo e grava tudo ou nada, com
/// o rascunho e a validação do editor; o app e o editor aberto percebem a gravação pelo próprio arquivo.
public final class ShortcutTools {
    public struct Environment {
        public var load: () -> ConfigLoadResult
        /// `nil` quando gravou; senão, o motivo.
        public var save: (ShortcutsDocument) -> String?
        public var appIsRunning: () -> Bool
        public var openEditor: () -> Void

        public init(load: @escaping () -> ConfigLoadResult, save: @escaping (ShortcutsDocument) -> String?,
                    appIsRunning: @escaping () -> Bool, openEditor: @escaping () -> Void) {
            self.load = load
            self.save = save
            self.appIsRunning = appIsRunning
            self.openEditor = openEditor
        }
    }

    private let environment: Environment
    private let naming = KeyNaming.omarchy
    /// Gravações desta sessão, para `desfazer`.
    private var history: [(before: ShortcutsDocument, after: ShortcutsDocument)] = []

    public init(environment: Environment) {
        self.environment = environment
    }

    func call(_ name: String, _ arguments: JSONValue) throws -> String {
        switch name {
        case "ver_atalhos": return describe(try current())
        case "alterar_atalhos": return try change { try self.applyShortcuts(arguments, to: &$0) }
        case "definir_modificador": return try change { try self.applyModifier(arguments, to: &$0) }
        case "alterar_paleta": return try change { try self.applyPalette(arguments, to: &$0) }
        case "restaurar_padrao":
            return try write(OmarchyDefaults.document, over: try current(), lines: ["Atalhos e paleta voltaram ao padrão."])
        case "desfazer": return try undo()
        case "abrir_editor":
            environment.openEditor()
            return "Pedi para abrir a janela «Editar atalhos»." + (environment.appIsRunning() ? "" : " O Joystick AI está desligado; ela só mostra os atalhos com ele ligado.")
        default: throw ToolError("ferramenta desconhecida: \(name)")
        }
    }

    // MARK: gravação

    /// Arquivo com erro não é alterado: a leitura cai nos padrões, e gravar por cima apagaria o que a pessoa tinha.
    private func current() throws -> ShortcutsDocument {
        let loaded = environment.load()
        if let issue = loaded.shortcutIssues.first ?? (loaded.status == .invalidJSON ? ShortcutIssue(path: "", rule: .unreadable) : nil) {
            let place = [issue.path, issue.line.map { "linha \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
            throw ToolError("O arquivo \(ConfigLoader.defaultURL.path) tem erro" + (place.isEmpty ? "" : " (\(place))")
                + ": \(OmarchyEditor.message(issue.rule)). Nada foi alterado; corrija o arquivo primeiro.")
        }
        return loaded.shortcuts
    }

    private func change(_ body: (inout EditorDraft) throws -> [String]) throws -> String {
        let before = try current()
        var draft = EditorDraft(base: before)
        let lines: [String]
        do {
            lines = try body(&draft)
        } catch let error as EditorOperationError {
            throw ToolError("Nada foi alterado. \(error.message)")
        } catch let error as ToolError {
            throw ToolError("Nada foi alterado. \(error.message)")
        }
        let problems = draft.issues.map { "\(name(of: $0.target)): \(OmarchyEditor.message($0.rule))" }
        guard problems.isEmpty else { throw ToolError("Nada foi alterado. " + problems.joined(separator: "; ") + ".") }
        let warning = draft.warnings.contains(.noPaletteTrigger) ? ["Atenção: nenhum botão abre a paleta."] : []
        return try write(draft.document, over: before, lines: lines + warning)
    }

    private func write(_ document: ShortcutsDocument, over before: ShortcutsDocument, lines: [String], remember: Bool = true) throws -> String {
        guard document != before else { return "Nada mudou: já estava assim." }
        if let failure = environment.save(document) { throw ToolError("Não foi possível gravar. \(failure)") }
        if remember { history.append((before, document)) }
        let effect = environment.appIsRunning()
            ? "Gravado. Já vale no controle e aparece no editor aberto."
            : "Gravado. O Joystick AI está desligado; passa a valer quando ele ligar."
        return (lines + [effect]).joined(separator: "\n")
    }

    private func undo() throws -> String {
        guard let last = history.last else { throw ToolError("Não há alteração desta sessão para desfazer.") }
        guard try current() == last.after else {
            throw ToolError("Os atalhos mudaram depois da última alteração feita por aqui; desfazer apagaria essa mudança. Nada foi alterado.")
        }
        let result = try write(last.before, over: last.after, lines: ["Última alteração desfeita."], remember: false)
        history.removeLast()
        return result
    }

    // MARK: alterações

    private func applyShortcuts(_ arguments: JSONValue, to draft: inout EditorDraft) throws -> [String] {
        try list(arguments["mudancas"], "mudancas").map { change in
            let button = try self.button(change["botao"], "botao")
            let layer = try self.layer(change["camada"])
            if let layer, !draft.document.shortcuts.isModifier(layer) {
                throw ToolError("\(naming.label(of: layer)) não é modificador, então não tem camada. Camadas: \(layerIDs(draft.document.shortcuts)).")
            }
            let action = try self.action(change, button: button, layer: layer)
            let before = ActionSummary.text(for: button, layer: layer, in: draft.document.shortcuts, naming: naming)
            try draft.setAction(action, for: button, in: layer)
            let after = ActionSummary.text(for: button, layer: layer, in: draft.document.shortcuts, naming: naming)
            return "\(naming.label(of: button)) na camada \(name(of: layer)): \(before) → \(after)"
        }
    }

    private func action(_ change: JSONValue, button: ButtonID, layer: ButtonID?) throws -> TriggerAction? {
        switch try string(change["tipo"], "tipo") {
        case "teclas":
            let text = try string(change["teclas"], "teclas")
            guard let chord = ChordText.parse(text) else {
                throw ToolError("Não entendi o atalho «\(text)». Use modificadores e uma tecla, como Super+Shift+Tab.")
            }
            return .chord(chord, repeats: try bool(change["repetir"], "repetir") ?? false)
        case "acao":
            let name = try string(change["acao"], "acao")
            guard let shortcut = Self.actions.first(where: { naming.name(of: $0) == name }) else {
                throw ToolError("Ação desconhecida: «\(name)». Há: \(Self.actions.map(naming.name(of:)).joined(separator: ", ")).")
            }
            return .systemShortcut(shortcut)
        case "texto":
            return .text(try string(change["texto"], "texto"), pressEnter: try bool(change["enter"], "enter") ?? false)
        case "paleta": return .openPalette
        case "nenhuma": return TriggerAction.none
        case "herdar":
            guard layer != nil || button.isPaddle else { throw ToolError("«herdar» só vale numa camada de modificador; na base, use «nenhuma».") }
            return nil
        case let other: throw ToolError("Tipo desconhecido: «\(other)».")
        }
    }

    private func applyModifier(_ arguments: JSONValue, to draft: inout EditorDraft) throws -> [String] {
        let button = try self.button(arguments["botao"], "botao")
        let label = naming.label(of: button)
        guard let on = try bool(arguments["ativo"], "ativo") else { throw ToolError("Falta «ativo».") }
        guard on else {
            guard draft.document.shortcuts.isModifier(button) else { throw ToolError("\(label) não é modificador.") }
            draft.unsetModifier(button)
            return ["\(label) deixou de ser modificador, e a camada dele foi apagada."]
        }
        let names = arguments["segura"] == nil ? [] : try strings(arguments["segura"], "segura")
        let keys = try names.map { name in
            guard let key = ChordText.modifier(name) else { throw ToolError("Tecla modificadora desconhecida: «\(name)».") }
            return key
        }
        guard !button.isPaddle else { throw EditorOperationError.paddle }
        // O editor pede para remover à mão a ação do botão; aqui quem pediu o modificador já quer isso.
        for layer in draft.layers where draft.document.shortcuts.layers[layer]?[button] != nil {
            try draft.setAction(nil, for: button, in: layer)
        }
        try draft.setModifier(button, keys: Set(keys))
        let held = keys.isEmpty ? "" : ", segurando \(naming.symbols(Set(keys)))"
        return ["\(label) é modificador\(held)."]
    }

    private func applyPalette(_ arguments: JSONValue, to draft: inout EditorDraft) throws -> [String] {
        try list(arguments["mudancas"], "mudancas").map { change in
            let count = draft.document.palette.count
            switch try string(change["operacao"], "operacao") {
            case "incluir":
                let place = change["item"] == nil ? count : try position(change["item"], "item", upTo: count + 1)
                let item = PaletteItem(try string(change["texto"], "texto"), pressEnter: try bool(change["enter"], "enter") ?? false,
                                       label: change["rotulo"] == nil ? "" : try string(change["rotulo"], "rotulo"))
                try draft.insertPaletteItem(item, at: place)
                return "Incluído na paleta, posição \(place + 1): \(line(item))"
            case "alterar":
                let place = try position(change["item"], "item", upTo: count)
                let before = draft.document.palette[place]
                if change["texto"] != nil { try draft.setPaletteText(try string(change["texto"], "texto"), at: place) }
                if change["rotulo"] != nil { try draft.setPaletteLabel(try string(change["rotulo"], "rotulo"), at: place) }
                if let enter = try bool(change["enter"], "enter") { draft.setPalettePressEnter(enter, at: place) }
                return "Item \(place + 1) da paleta: \(line(before)) → \(line(draft.document.palette[place]))"
            case "remover":
                let place = try position(change["item"], "item", upTo: count)
                let item = draft.document.palette[place]
                try draft.removePaletteItem(at: place)
                return "Removido da paleta: \(line(item))"
            case "mover":
                let from = try position(change["item"], "item", upTo: count)
                let to = try position(change["para"], "para", upTo: count)
                let item = draft.document.palette[from]
                // `movePaletteItems` conta o destino antes de tirar o item.
                draft.movePaletteItems(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
                return "Movido para a posição \(to + 1): \(line(item))"
            case let other: throw ToolError("Operação desconhecida: «\(other)».")
            }
        }
    }

    // MARK: leitura

    private func describe(_ document: ShortcutsDocument) -> String {
        let config = document.shortcuts
        var lines = [environment.appIsRunning() ? "Joystick AI ligado." : "Joystick AI desligado; as mudanças valem quando ele ligar."]
        for layer in EditorDraft(base: document).layers {
            let held = layer.map { "com \(naming.label(of: $0)) segurado" } ?? "sem modificador"
            lines.append("\nCamada \(layer?.rawValue ?? ShortcutConfigValidation.baseLayerName) (\(held)):")
            for button in ButtonID.allCases where button != layer && button != .share {
                // Fixos e modificadores são iguais em todas as camadas; basta a base.
                if layer != nil, ShortcutConfig.pointerButtons.contains(button) || config.isModifier(button) { continue }
                let own = config.layers[layer]?[button]
                if layer != nil, own == nil { continue }
                lines.append("- \(button.rawValue) [\(naming.label(of: button))]: " + detail(button, layer, own, config))
            }
            if layer != nil { lines.append("- os outros botões: o mesmo que na base") }
        }
        lines.append("\nPaleta (\(document.palette.count) de \(ShortcutsDocument.paletteItemLimit.upperBound) itens):")
        lines += document.palette.enumerated().map { "\($0.offset + 1). \(line($0.element))" }
        return lines.joined(separator: "\n")
    }

    private func detail(_ button: ButtonID, _ layer: ButtonID?, _ own: TriggerAction?, _ config: ShortcutConfig) -> String {
        switch own {
        case .text(let text, let enter)?: "digita " + JSONValue.string(text).jsonString() + (enter ? " e Enter" : "")
        case .chord(_, repeats: true)?: ActionSummary.text(for: button, layer: layer, in: config, naming: naming) + ", repete enquanto segurado"
        default: ActionSummary.text(for: button, layer: layer, in: config, naming: naming)
        }
    }

    private func line(_ item: PaletteItem) -> String {
        (item.label.isEmpty ? "" : item.label + ": ") + JSONValue.string(item.text).jsonString() + (item.pressEnter ? " e Enter" : "")
    }

    private func name(of layer: ButtonID?) -> String { layer.map(naming.label(of:)) ?? "Base" }

    private func name(of target: EditorTarget) -> String {
        switch target {
        case .trigger(let layer, let button): "\(naming.label(of: button)) na camada \(name(of: layer))"
        case .modifier(let button): naming.label(of: button)
        case .paletteItem(let index): "item \(index + 1) da paleta"
        case .palette: "paleta"
        }
    }

    private func layerIDs(_ config: ShortcutConfig) -> String {
        ([ShortcutConfigValidation.baseLayerName] + config.modifiers.keys.sorted().map(\.rawValue)).joined(separator: ", ")
    }

    // MARK: argumentos

    /// Sem equivalente no Omarchy, a ação não faria nada.
    static let actions = SystemShortcut.allCases.filter { OmarchyDefaults.action(for: $0) != nil }

    private func button(_ value: JSONValue?, _ field: String) throws -> ButtonID {
        let name = try string(value, field)
        guard let button = ButtonID(rawValue: name) else { throw ToolError("Botão desconhecido: «\(name)».") }
        return button
    }

    private func layer(_ value: JSONValue?) throws -> ButtonID? {
        guard let value, value != .string(ShortcutConfigValidation.baseLayerName) else { return nil }
        return try button(value, "camada")
    }

    private func string(_ value: JSONValue?, _ field: String) throws -> String {
        guard let value else { throw ToolError("Falta «\(field)».") }
        guard let text = value.stringValue else { throw ToolError("«\(field)» deve ser um texto.") }
        return text
    }

    private func bool(_ value: JSONValue?, _ field: String) throws -> Bool? {
        guard let value else { return nil }
        guard let flag = value.boolValue else { throw ToolError("«\(field)» deve ser verdadeiro ou falso.") }
        return flag
    }

    /// Posição a partir de 1, como na tela; devolve o índice.
    private func position(_ value: JSONValue?, _ field: String, upTo limit: Int) throws -> Int {
        guard let value else { throw ToolError("Falta «\(field)».") }
        guard let number = value.intValue, (1...Int64(limit)).contains(number) else {
            throw ToolError("«\(field)» deve ser um número de 1 a \(limit).")
        }
        return Int(number) - 1
    }

    private func list(_ value: JSONValue?, _ field: String) throws -> [JSONValue] {
        guard case .array(let items)? = value, !items.isEmpty else { throw ToolError("«\(field)» deve ser uma lista com ao menos um item.") }
        return items
    }

    private func strings(_ value: JSONValue?, _ field: String) throws -> [String] {
        guard case .array(let items)? = value else { throw ToolError("«\(field)» deve ser uma lista.") }
        return try items.map { try string($0, field) }
    }
}
