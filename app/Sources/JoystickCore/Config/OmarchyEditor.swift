import Foundation

/// Pedido da página do editor, uma linha JSON por vez.
public struct EditorRequest: Codable, Equatable, Sendable {
    public enum Operation: String, Codable, Sendable {
        case selectLayer, selectButton, identify
        case setKind, pickKey, toggleChordModifier, recordChord, setRepeat, setSystem, setText, setPressEnter
        case setModifier, toggleHeldKey, removeAction
        case insertPaletteItem, removePaletteItem, movePaletteItem, setPaletteLabel, setPaletteText, setPaletteEnter
        case save, discard, restoreDefaults, confirmBackup, cancelBackup, reloadFromFile, keepChanges, dismissError, hideInvalid
    }

    public var op: Operation
    /// Botão, camada, tecla, modificador, tipo ou atalho de sistema, conforme a operação.
    public var id: String?
    public var on: Bool?
    public var text: String?
    public var modifiers: [String]?
    /// Item da paleta e, ao mover, a posição final dele.
    public var index: Int?
    public var to: Int?

    public init(_ op: Operation, id: String? = nil, on: Bool? = nil, text: String? = nil, modifiers: [String]? = nil,
                index: Int? = nil, to: Int? = nil) {
        self.op = op
        self.id = id
        self.on = on
        self.text = text
        self.modifiers = modifiers
        self.index = index
        self.to = to
    }
}

/// Tudo o que a página do editor desenha. Ela não decide nada: cada clique vira um `EditorRequest` e volta um estado.
public struct EditorPage: Codable, Equatable, Sendable {
    public struct Option: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var selected: Bool
    }

    public struct KeyGroupOption: Codable, Equatable, Sendable {
        public var name: String
        public var keys: [Option]
    }

    public struct Chord: Codable, Equatable, Sendable {
        public var display: String
        public var modifiers: [Option]
        public var groups: [KeyGroupOption]
        public var repeats: Bool
    }

    public struct Text: Codable, Equatable, Sendable {
        public var text: String
        public var pressEnter: Bool
    }

    /// Painel do botão selecionado na camada escolhida.
    public struct Panel: Codable, Equatable, Sendable {
        public var button: String
        public var title: String
        public var problems: [String] = []
        /// Explicação de um botão de apontamento, que não aceita atalho.
        public var fixed: String?
        public var isModifier = false
        public var heldKeys: [Option] = []
        /// Modificador com ação própria nesta camada: precisa ser removida para salvar.
        public var hasForbiddenAction = false
        public var kinds: [Option] = []
        public var inherited: String?
        public var chord: Chord?
        public var system: [Option]?
        public var text: Text?
        public var note: String?
        /// Botão que o controle solta sozinho: não repete nem pode ser modificador.
        public var momentary = false
    }

    public struct PaletteRow: Codable, Equatable, Sendable {
        public var label: String
        public var text: String
        public var pressEnter: Bool
        public var problems: [String]
    }

    public struct Palette: Codable, Equatable, Sendable {
        public var items: [PaletteRow]
        public var limit: Int
        public var note: String
    }

    public struct Notice: Codable, Equatable, Sendable {
        public struct Action: Codable, Equatable, Sendable {
            public var title: String
            public var op: EditorRequest.Operation
            public var primary: Bool
        }

        public var text: String
        public var isError: Bool
        public var actions: [Action]
    }

    public struct Charge: Codable, Equatable, Sendable {
        public var text: String
        public var low: Bool
        public var charging: Bool
    }

    public var layers: [Option]
    public var figure: FigureState
    public var panel: Panel
    public var palette: Palette
    public var notices: [Notice]
    public var charge: Charge
    public var identifying: Bool
    public var dirty: Bool
    public var canSave: Bool
    public var problemCount: Int
}

/// Editor de atalhos do Omarchy: o mesmo rascunho do macOS (`EditorDraft`), com a seleção e as mensagens da tela.
public final class OmarchyEditor {
    public enum SaveOutcome: Equatable, Sendable {
        case saved
        case needsBackupConfirmation(line: Int?)
        case failed(message: String)
    }

    enum Kind: String, CaseIterable {
        case chord, systemShortcut, text, openPalette, none, inherit

        var title: String {
            switch self {
            case .chord: "Teclas"
            case .systemShortcut: "Ação do Omarchy"
            case .text: "Texto"
            case .openPalette: "Abrir paleta"
            case .none: "Nenhuma"
            case .inherit: "Herdar da base"
            }
        }
    }

    private enum Conflict {
        case externalChange
    }

    public private(set) var draft: EditorDraft
    public private(set) var layer: ButtonID?
    public private(set) var button: ButtonID = .cross
    public private(set) var identifying = false
    /// Controle ativo, para a figura e a carga.
    public var model: ControllerModel?
    public var charge: ChargeDisplay = .noController

    private let defaults: ShortcutsDocument
    private let save: (ShortcutsDocument, _ confirmBackup: Bool) -> SaveOutcome
    private var current: ShortcutsDocument
    private var invalid: ShortcutIssue?
    private var invalidHidden = false
    private var conflict: Conflict?
    private var operationError: String?
    private var saveError: String?
    /// Documento que espera a confirmação da cópia do arquivo com erro de sintaxe.
    private var pendingBackup: (document: ShortcutsDocument, line: Int?)?
    private let naming = KeyNaming.omarchy

    public init(current: ShortcutsDocument, invalid: ShortcutIssue? = nil, defaults: ShortcutsDocument = OmarchyDefaults.document,
                save: @escaping (ShortcutsDocument, _ confirmBackup: Bool) -> SaveOutcome) {
        self.current = current
        self.invalid = invalid
        self.defaults = defaults
        self.save = save
        draft = EditorDraft(base: current)
    }

    /// Botão apertado no controle com a identificação ligada.
    public func identified(_ button: ButtonID) {
        if identifying { self.button = button }
    }

    /// O arquivo mudou por fora do editor.
    public func configChanged(current: ShortcutsDocument, invalid: ShortcutIssue?) {
        self.invalid = invalid
        invalidHidden = false
        guard invalid == nil, current != self.current else { return }
        let before = self.current.shortcuts
        self.current = current
        if draft.isDirty {
            conflict = .externalChange
        } else {
            rebase(keepChanges: false)
            selectChange(from: before)
        }
    }

    /// Mostra o primeiro botão que mudou por fora, para quem pediu a mudança à IA a ver na figura.
    private func selectChange(from before: ShortcutConfig) {
        let now = current.shortcuts
        if let changed = ButtonID.allCases.first(where: { before.modifiers[$0] != now.modifiers[$0] }) {
            layer = nil
            button = changed
            return
        }
        for candidate in draft.layers {
            let (old, new) = (before.layers[candidate] ?? [:], now.layers[candidate] ?? [:])
            if let changed = ButtonID.allCases.first(where: { old[$0] != new[$0] }) {
                layer = candidate
                button = changed
                return
            }
        }
    }

    // MARK: pedidos

    public func handle(_ request: EditorRequest) {
        let config = draft.document.shortcuts
        let target = request.id.flatMap(ButtonID.init(rawValue:))
        let own = config.layers[layer]?[button]
        let on = request.on ?? false

        switch request.op {
        case .selectLayer:
            layer = target.flatMap { config.isModifier($0) ? $0 : nil }
        case .selectButton:
            if let target { button = target }
        case .identify:
            identifying = on
        case .setKind:
            guard let kind = request.id.flatMap(Kind.init(rawValue:)), kind != self.kind(own) else { return }
            setAction(defaultAction(kind, current: config.resolvedAction(for: button, in: layer).action))
        case .pickKey:
            guard case .chord(let chord, let repeats)? = own,
                  let choice = KeyGroup.allCases.flatMap(KeyCatalog.choices(in:)).first(where: { $0.id == request.id }) else { return }
            setAction(.chord(choice.applied(to: chord), repeats: repeats))
        case .toggleChordModifier:
            guard case .chord(var chord, let repeats)? = own, let key = modifier(request.id) else { return }
            chord.modifiers.formSymmetricDifference([key])
            setAction(.chord(chord, repeats: repeats))
        case .recordChord:
            guard case .chord(_, let repeats)? = own, let entry = request.id.flatMap(KeyCatalog.entry(named:)) else { return }
            let keys = Set((request.modifiers ?? []).compactMap(KeyModifier.init(rawValue:)))
            setAction(.chord(KeyChord(entry.keyCode, keys), repeats: repeats))
        case .setRepeat:
            guard case .chord(let chord, _)? = own else { return }
            setAction(.chord(chord, repeats: on))
        case .setSystem:
            guard let shortcut = request.id.flatMap(SystemShortcut.init(name:)) else { return }
            setAction(.systemShortcut(shortcut))
        case .setText:
            guard case .text(_, let pressEnter)? = own else { return }
            setAction(.text(request.text ?? "", pressEnter: pressEnter))
        case .setPressEnter:
            guard case .text(let text, _)? = own else { return }
            setAction(.text(text, pressEnter: on))
        case .setModifier:
            let button = button
            if on {
                perform { try $0.setModifier(button, keys: []) }
            } else {
                perform { $0.unsetModifier(button) }
                if layer == button { layer = nil }
            }
        case .toggleHeldKey:
            let button = button
            guard let held = config.modifiers[button], let key = modifier(request.id) else { return }
            perform { try $0.setModifier(button, keys: held.symmetricDifference([key])) }
        case .removeAction:
            setAction(nil)
        case .insertPaletteItem:
            let index = request.index ?? draft.document.palette.count
            perform { try $0.insertPaletteItem(PaletteItem("", pressEnter: false), at: index) }
        case .removePaletteItem:
            if let index = request.index { perform { try $0.removePaletteItem(at: index) } }
        case .movePaletteItem:
            guard let from = request.index, let to = request.to, from != to else { return }
            // `movePaletteItems` conta o destino antes de tirar o item.
            perform { $0.movePaletteItems(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to) }
        case .setPaletteLabel:
            if let index = request.index { perform { try $0.setPaletteLabel(request.text ?? "", at: index) } }
        case .setPaletteText:
            if let index = request.index { perform { try $0.setPaletteText(request.text ?? "", at: index) } }
        case .setPaletteEnter:
            if let index = request.index { perform { $0.setPalettePressEnter(on, at: index) } }
        case .save:
            if draft.isDirty, draft.issues.isEmpty { write(draft.document, confirmBackup: false) }
        case .restoreDefaults:
            write(defaults, confirmBackup: false)
        case .confirmBackup:
            if let pendingBackup { write(pendingBackup.document, confirmBackup: true) }
        case .cancelBackup:
            pendingBackup = nil
        case .discard, .reloadFromFile:
            rebase(keepChanges: false)
        case .keepChanges:
            rebase(keepChanges: true)
        case .dismissError:
            operationError = nil
            saveError = nil
        case .hideInvalid:
            invalidHidden = true
        }
    }

    private func modifier(_ id: String?) -> KeyModifier? { id.flatMap(KeyModifier.init(rawValue:)) }

    private func setAction(_ action: TriggerAction?) {
        let (button, layer) = (button, layer)
        perform { try $0.setAction(action, for: button, in: layer) }
    }

    private func perform(_ operation: (inout EditorDraft) throws -> Void) {
        var copy = draft
        do {
            try operation(&copy)
            draft = copy
            operationError = nil
        } catch {
            operationError = (error as? EditorOperationError)?.message ?? error.localizedDescription
        }
    }

    private func write(_ document: ShortcutsDocument, confirmBackup: Bool) {
        pendingBackup = nil
        saveError = nil
        switch save(document, confirmBackup) {
        case .saved:
            current = document
            invalid = nil
            rebase(keepChanges: false)
        case .needsBackupConfirmation(let line):
            pendingBackup = (document, line)
        case .failed(let message):
            saveError = "Não foi possível gravar. \(message)"
        }
    }

    private func rebase(keepChanges: Bool) {
        draft.rebase(to: current, keepChanges: keepChanges)
        conflict = nil
        operationError = nil
        saveError = nil
        pendingBackup = nil
        if let layer, !draft.document.shortcuts.isModifier(layer) { self.layer = nil }
    }

    private func kind(_ own: TriggerAction?) -> Kind {
        switch own {
        case .chord?: .chord
        case .systemShortcut?: .systemShortcut
        case .text?: .text
        case .openPalette?: .openPalette
        case .some(.none): .none
        case nil: layer == nil && !button.isPaddle ? .none : .inherit
        }
    }

    /// Aproveita a ação vigente quando ela já é do tipo escolhido; o acorde aproveitado começa sem repetição.
    private func defaultAction(_ kind: Kind, current: TriggerAction) -> TriggerAction? {
        switch kind {
        case .chord:
            if case .chord(let chord, _) = current { return .chord(chord, repeats: false) }
            return .chord(KeyChord(KeyChord.returnKey), repeats: false)
        case .systemShortcut:
            if case .systemShortcut = current { return current }
            return .systemShortcut(.applicationWindows)
        case .text:
            if case .text = current { return current }
            return .text("", pressEnter: false)
        case .openPalette: return .openPalette
        case .none: return TriggerAction.none
        case .inherit: return nil
        }
    }

    // MARK: estado da página

    public var page: EditorPage {
        let config = draft.document.shortcuts
        let issues = draft.issues
        return EditorPage(
            layers: draft.layers.map { .init(id: $0?.rawValue ?? "base", name: layerName($0), selected: $0 == layer) },
            figure: FigureState(config: config, layer: layer, selected: button, issues: issues, model: model, naming: naming),
            panel: panel(config, issues: issues), palette: palette(issues), notices: notices, charge: chargeState, identifying: identifying,
            dirty: draft.isDirty, canSave: draft.isDirty && issues.isEmpty, problemCount: issues.count)
    }

    private func layerName(_ layer: ButtonID?) -> String { layer.map(naming.label(of:)) ?? "Base" }

    private func panel(_ config: ShortcutConfig, issues: [EditorIssue]) -> EditorPage.Panel {
        let label = naming.label(of: button)
        var panel = EditorPage.Panel(button: button.rawValue, title: "\(label) na camada \(layerName(layer))")
        if ShortcutConfig.pointerButtons.contains(button) {
            panel.title = label
            panel.fixed = button == .r2
                ? "Um toque curto é o clique direito. Segurado com as setas, age na janela: ↑ deixa em tela cheia, ↓ volta ao normal, ← e → levam ao workspace ao lado. Estas funções são fixas."
                : "É o clique esquerdo. Esta função é fixa."
            return panel
        }
        let targets: [EditorTarget] = [.trigger(layer: layer, button: button), .modifier(button)]
        panel.problems = issues.filter { targets.contains($0.target) }.map { Self.message($0.rule) }
        let own = config.layers[layer]?[button]

        if let held = config.modifiers[button] {
            panel.title = label
            panel.isModifier = true
            panel.heldKeys = options(held)
            panel.hasForbiddenAction = own != nil
            panel.note = "Escolha a camada \(label), no alto, para definir o que os outros botões fazem com ele segurado."
            return panel
        }

        let selected = kind(own)
        panel.momentary = button.isPaddle
        let recording = layer == nil ? button.recordedButton.map { "L1 + \($0.displayName)" } : nil
        panel.kinds = Kind.allCases.filter { $0 != .inherit || layer != nil || recording != nil }.map { kind in
            .init(id: kind.rawValue, name: kind == .inherit ? recording.map { "Igual a \($0)" } ?? kind.title : kind.title,
                  selected: kind == selected)
        }
        switch own {
        case .chord(let chord, let repeats)?:
            panel.chord = .init(
                display: KeyCatalog.display(chord, naming: naming), modifiers: options(chord.modifiers),
                groups: KeyGroup.allCases.map { group in
                    .init(name: Self.name(of: group), keys: KeyCatalog.choices(in: group).map {
                        .init(id: $0.id, name: naming.display($0), selected: $0.isSelected(in: chord))
                    })
                }, repeats: repeats)
        case .systemShortcut(let shortcut)?:
            panel.system = SystemShortcut.allCases
                .map { .init(id: $0.name, name: naming.name(of: $0), selected: $0 == shortcut) }
            if OmarchyDefaults.action(for: shortcut) == nil {
                panel.note = "Esta ação ainda não tem equivalente no Omarchy; por enquanto o botão não faz nada."
            }
        case .text(let text, let pressEnter)?:
            panel.text = .init(text: text, pressEnter: pressEnter)
        case .openPalette?, .some(.none): break
        case nil:
            let action = config.resolvedAction(for: button, in: layer).action
            if let recorded = button.recordedButton, config.followsRecording(button, in: layer) {
                panel.inherited = "Faz o mesmo que L1 + \(recorded.displayName): \(ActionSummary.text(for: action, naming: naming))."
            } else if layer != nil {
                panel.inherited = "Faz o mesmo que na base: \(ActionSummary.text(for: action, naming: naming))."
            }
        }
        return panel
    }

    private func palette(_ issues: [EditorIssue]) -> EditorPage.Palette {
        .init(items: draft.document.palette.enumerated().map { index, item in
            .init(label: item.label, text: item.text, pressEnter: item.pressEnter,
                  problems: issues.filter { $0.target == .paletteItem(index) }.map { Self.message($0.rule) })
        }, limit: ShortcutsDocument.paletteItemLimit.upperBound,
        note: "“\(PaletteMachine.editorEntryTitle)” fica sempre no fim da lista.")
    }

    private func options(_ selected: Set<KeyModifier>) -> [EditorPage.Option] {
        KeyNaming.omarchyOrder.map { .init(id: $0.rawValue, name: naming.name(of: $0), selected: selected.contains($0)) }
    }

    private var notices: [EditorPage.Notice] {
        var notices: [EditorPage.Notice] = []
        if conflict != nil {
            notices.append(.init(text: "O arquivo de configuração mudou por fora enquanto você editava.", isError: false, actions: [
                .init(title: "Usar o do arquivo", op: .reloadFromFile, primary: false),
                .init(title: "Manter minhas alterações", op: .keepChanges, primary: true),
            ]))
        }
        if let pendingBackup {
            let line = pendingBackup.line.map { " na linha \($0)" } ?? ""
            notices.append(.init(
                text: "O arquivo atual tem erro de sintaxe\(line). Antes de gravar, ele será copiado para config.json.bak.", isError: false,
                actions: [.init(title: "Cancelar", op: .cancelBackup, primary: false),
                          .init(title: "Copiar e gravar", op: .confirmBackup, primary: true)]))
        } else if let invalid, !invalidHidden {
            let line = invalid.line.map { " na linha \($0)" } ?? ""
            notices.append(.init(text: "O arquivo de configuração tem erro\(line): \(Self.message(invalid.rule)). Continuam valendo os atalhos anteriores.",
                                 isError: true, actions: [.init(title: "Ocultar", op: .hideInvalid, primary: false)]))
        }
        for error in [saveError, operationError].compactMap({ $0 }) {
            notices.append(.init(text: error, isError: true, actions: [.init(title: "Ok", op: .dismissError, primary: false)]))
        }
        if draft.warnings.contains(.noPaletteTrigger) {
            notices.append(.init(text: "Nenhum botão abre a paleta.", isError: false, actions: []))
        }
        return notices
    }

    private var chargeState: EditorPage.Charge {
        switch charge {
        case .noController: .init(text: "Nenhum controle conectado", low: false, charging: false)
        case .unavailable: .init(text: "Carga indisponível", low: false, charging: false)
        case .known(let percent, let charging, let low):
            .init(text: "Controle \(percent)%" + (charging ? ", carregando" : low ? ", bateria baixa" : ""), low: low, charging: charging)
        }
    }

    private static func name(of group: KeyGroup) -> String {
        switch group {
        case .letters: "Letras"
        case .digits: "Números"
        case .punctuation: "Sinais"
        case .editing: "Edição"
        case .navigation: "Navegação"
        case .function: "F1 a F12"
        }
    }

    /// Motivo de um problema, sem o valor recusado.
    static func message(_ rule: ShortcutIssue.Rule) -> String {
        switch rule {
        case .unsupportedVersion: "versão não suportada"
        case .pointerButtonNotAllowed: "R1, R2 e o touchpad têm função fixa"
        case .layerWithoutModifier: "camada de um botão que não é modificador"
        case .modifierHasAction: "botão modificador não pode ter ação própria"
        case .paddleAsModifier: "L4 e R4 não podem ser modificadores"
        case .unknownKey: "tecla desconhecida"
        case .unknownModifier: "tecla modificadora desconhecida"
        case .unknownSystemShortcut: "ação desconhecida"
        case .unknownActionType: "tipo de ação desconhecido"
        case .textEmpty: "escreva o texto que o botão vai digitar"
        case .textTooLong: "texto acima de \(ShortcutsDocument.maxTextLength) caracteres"
        case .multiline: "texto com quebra de linha"
        case .labelTooLong: "rótulo acima de \(ShortcutsDocument.maxLabelLength) caracteres"
        case .paletteEmpty: "a paleta precisa de ao menos um item"
        case .paletteTooLong: "a paleta aceita no máximo \(ShortcutsDocument.paletteItemLimit.upperBound) itens"
        case .wrongType: "valor com tipo errado"
        case .syntax: "erro de sintaxe"
        case .unreadable: "arquivo ilegível ou acima de 1 MiB"
        }
    }
}
