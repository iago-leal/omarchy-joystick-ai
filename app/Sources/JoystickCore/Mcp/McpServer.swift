import Foundation

/// Servidor MCP por entrada e saída padrão: uma mensagem JSON-RPC por linha, uma resposta por pedido.
public final class McpServer {
    /// A mais nova primeiro; é a resposta a um cliente que peça outra.
    static let protocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    private let tools: ShortcutTools

    public init(tools: ShortcutTools) {
        self.tools = tools
    }

    /// Resposta à linha recebida; `nil` para notificações.
    public func respond(to line: String) -> String? {
        guard let message = try? JSONDecoder().decode(JSONValue.self, from: Data(line.utf8)) else {
            return error(id: .null, code: -32700, "JSON inválido")
        }
        guard case .object = message, let method = message["method"]?.stringValue else {
            return error(id: message["id"] ?? .null, code: -32600, "pedido inválido")
        }
        guard let id = message["id"] else { return nil }
        let params = message["params"] ?? .object([:])

        switch method {
        case "initialize":
            let asked = params["protocolVersion"]?.stringValue
            let version = Self.protocolVersions.first { $0 == asked } ?? Self.protocolVersions[0]
            return result(id: id, .object([
                "protocolVersion": .string(version),
                "capabilities": .object(["tools": .object([:])]),
                "serverInfo": .object(["name": "joystick-ai", "title": "Joystick AI", "version": "1.0.0"]),
                "instructions": .string(Self.instructions),
            ]))
        case "ping":
            return result(id: id, .object([:]))
        case "tools/list":
            return result(id: id, .object(["tools": .array(Self.catalog)]))
        case "tools/call":
            guard let name = params["name"]?.stringValue else { return error(id: id, code: -32602, "falta o nome da ferramenta") }
            do {
                return result(id: id, content(try tools.call(name, params["arguments"] ?? .object([:])), isError: false))
            } catch {
                return result(id: id, content((error as? ToolError)?.message ?? error.localizedDescription, isError: true))
            }
        default:
            return error(id: id, code: -32601, "método desconhecido: \(method)")
        }
    }

    private func content(_ text: String, isError: Bool) -> JSONValue {
        .object(["content": .array([.object(["type": "text", "text": .string(text)])]), "isError": .bool(isError)])
    }

    private func result(id: JSONValue, _ value: JSONValue) -> String {
        JSONValue.object(["jsonrpc": "2.0", "id": id, "result": value]).jsonString()
    }

    private func error(id: JSONValue, code: Int64, _ message: String) -> String {
        JSONValue.object(["jsonrpc": "2.0", "id": id, "error": .object(["code": .int(code), "message": .string(message)])]).jsonString()
    }

    // MARK: catálogo

    static let instructions = """
        Atalhos do controle de videogame (joystick) que comanda este computador com Omarchy. Use quando a pessoa pedir \
        para ver ou mudar o que um botão do controle faz, ou os itens da paleta de comandos do controle. Chame \
        ver_atalhos antes de alterar. Cada alteração vale na hora e aparece na janela «Editar atalhos», se estiver aberta.

        Botões: cross ✕, circle ○, square □, triangle △, dpadUp/Down/Left/Right as setas, l1, l2, l3 e r3 (apertar os \
        analógicos), create o − do GameSir, options o +, ps o botão central. r1, r2 e touchpadClick têm função fixa de mouse. \
        l4 e r4 são os botões traseiros do GameSir G8+: agem como um toque único, não podem ser modificadores e, sem ação \
        própria, fazem o mesmo que L1 + □ e L1 + △. \
        Um botão modificador (por padrão l1, l2 e create) não tem ação: segurado, ele ativa a camada com o nome dele. \
        «L2 com seta para baixo» é camada l2, botão dpadDown.
        """

    static let catalog: [JSONValue] = [
        tool("ver_atalhos", "Ver os atalhos do controle",
             "Mostra o que cada botão faz em cada camada, os modificadores e os itens da paleta, numerados.", readOnly: true),
        tool("alterar_atalhos", "Alterar atalhos do controle",
             "Define o que um ou mais botões fazem. Grava tudo ou nada.",
             properties: ["mudancas": array(object([
                "botao": choice(assignable, "Botão do controle."),
                "camada": choice(["base"] + holdable, "base, ou o modificador que fica segurado. Padrão: base."),
                "tipo": choice(["teclas", "acao", "texto", "paleta", "nenhuma", "herdar"],
                               "teclas: aperta um atalho de teclado; acao: ação do Omarchy; texto: digita um texto; paleta: abre a paleta; nenhuma: não faz nada; herdar: volta a fazer o mesmo que na base (l4 e r4, na base: o mesmo que L1 + □ e L1 + △)."),
                "teclas": text("Com tipo teclas. Modificadores Super, Ctrl, Alt e Shift mais uma tecla: Ctrl+C, Super+Shift+Tab, F5, ↑. Teclas: " + keyNames + "."),
                "repetir": flag("Com tipo teclas: repete enquanto o botão estiver segurado. Padrão: não."),
                "acao": choice(ShortcutTools.actions.map(KeyNaming.omarchy.name(of:)), "Com tipo acao."),
                "texto": text("Com tipo texto: uma linha, até \(ShortcutsDocument.maxTextLength) caracteres."),
                "enter": flag("Com tipo texto: aperta Enter no fim. Padrão: não."),
             ], required: ["botao", "tipo"]))], required: ["mudancas"]),
        tool("definir_modificador", "Definir modificador do controle",
             "Torna um botão modificador, o que apaga a ação dele e cria a camada com o nome dele, ou desfaz isso, o que apaga a camada inteira.",
             properties: [
                "botao": choice(holdable, "Botão do controle."),
                "ativo": flag("Verdadeiro para ser modificador; falso para deixar de ser."),
                "segura": array(choice(["Super", "Ctrl", "Alt", "Shift"], "Tecla."),
                                "Teclas que ficam seguradas junto com o botão. Padrão: nenhuma."),
             ], required: ["botao", "ativo"]),
        tool("alterar_paleta", "Alterar a paleta de comandos",
             "Inclui, altera, remove ou move itens da paleta, o menu de textos prontos que o controle abre. Aplica em ordem, e cada operação conta as posições já mudadas pela anterior. Grava tudo ou nada.",
             properties: ["mudancas": array(object([
                "operacao": choice(["incluir", "alterar", "remover", "mover"], "alterar muda só os campos informados."),
                "item": number("Posição do item, a partir de 1. Em incluir, onde ele entra; sem ela, no fim."),
                "para": number("Com operacao mover: a posição final."),
                "texto": text("Texto que o item digita, em uma linha."),
                "rotulo": text("Nome exibido na paleta, até \(ShortcutsDocument.maxLabelLength) caracteres; vazio exibe o texto."),
                "enter": flag("Aperta Enter depois do texto."),
             ], required: ["operacao"]))], required: ["mudancas"]),
        tool("restaurar_padrao", "Restaurar o padrão",
             "Troca todos os atalhos e a paleta pelos de fábrica. Só use se a pessoa pedir."),
        tool("desfazer", "Desfazer", "Desfaz a última alteração feita por estas ferramentas nesta sessão."),
        tool("abrir_editor", "Abrir o editor", "Abre na tela a janela «Editar atalhos», com a figura do controle.", readOnly: true),
    ]

    private static let assignable = ButtonID.allCases
        .filter { !ShortcutConfig.pointerButtons.contains($0) && $0 != .share }.map(\.rawValue)
    /// Botões que podem ficar segurados, como pede um modificador.
    private static let holdable = assignable.filter { ButtonID(rawValue: $0)?.isPaddle == false }
    private static let keyNames = "letras, números, F1 a F12, " + [KeyGroup.punctuation, .editing, .navigation]
        .flatMap(KeyCatalog.choices(in:)).map(KeyNaming.omarchy.display).joined(separator: " ")

    private static func tool(_ name: String, _ title: String, _ description: String, readOnly: Bool = false,
                             properties: [String: JSONValue] = [:], required: [String] = []) -> JSONValue {
        .object([
            "name": .string(name), "title": .string(title), "description": .string(description),
            "inputSchema": object(properties, required: required),
            "annotations": .object(["readOnlyHint": .bool(readOnly), "destructiveHint": .bool(!readOnly), "openWorldHint": false]),
        ])
    }

    private static func object(_ properties: [String: JSONValue], required: [String]) -> JSONValue {
        .object(["type": "object", "properties": .object(properties), "required": .array(required.map { .string($0) }),
                 "additionalProperties": false])
    }

    private static func array(_ items: JSONValue, _ description: String? = nil) -> JSONValue {
        var fields: [String: JSONValue] = ["type": "array", "items": items]
        if let description { fields["description"] = .string(description) }
        return .object(fields)
    }

    private static func choice(_ values: [String], _ description: String) -> JSONValue {
        .object(["type": "string", "enum": .array(values.map { .string($0) }), "description": .string(description)])
    }

    private static func text(_ description: String) -> JSONValue { .object(["type": "string", "description": .string(description)]) }
    private static func flag(_ description: String) -> JSONValue { .object(["type": "boolean", "description": .string(description)]) }
    private static func number(_ description: String) -> JSONValue { .object(["type": "integer", "description": .string(description)]) }
}
