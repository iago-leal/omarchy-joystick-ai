import Foundation
import JoystickCore

/// Atende a janela do editor: chegam `EditorRequest`, saem `EditorPage`. Só uma janela por vez; a nova toma o lugar da
/// anterior. Todo acesso ocorre na fila `editor`.
final class EditorServer {
    let socket: LineSocket

    private let queue: DispatchQueue
    private let input: DispatchQueue
    private let store: ConfigStore
    private let controller: ControllerRouter
    private var client: Client?

    private final class Client {
        let connection: LineSocket.Connection
        let editor: OmarchyEditor
        var lastPage: EditorPage?
        var timer: DispatchSourceTimer?

        init(connection: LineSocket.Connection, editor: OmarchyEditor) {
            self.connection = connection
            self.editor = editor
        }
    }

    private static let statusInterval = 5

    init(queue: DispatchQueue, input: DispatchQueue, store: ConfigStore, controller: ControllerRouter) {
        self.queue = queue
        self.input = input
        self.store = store
        self.controller = controller
        socket = LineSocket(name: "joystick-ai.sock", queue: queue)
    }

    func start() {
        if !socket.start(onConnection: { [weak self] in self?.accept($0) }) {
            warn("o editor de atalhos não poderá se conectar (\(String(cString: strerror(errno))))")
        }
        store.onExternalChange = { [weak self] in
            guard let self, let client = self.client else { return }
            client.editor.configChanged(current: self.store.current, invalid: self.store.invalid)
            self.send(to: client)
        }
    }

    private func accept(_ connection: LineSocket.Connection) {
        client?.connection.close()
        let editor = OmarchyEditor(current: store.current, invalid: store.invalid) { [store] in store.save($0, confirmBackup: $1) }
        let client = Client(connection: connection, editor: editor)
        self.client = client
        connection.onLine = { [weak self, weak client] line in
            if let client { self?.receive(line, from: client) }
        }
        connection.onClose = { [weak self, weak client] in
            if let client { self?.closed(client) }
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(Self.statusInterval), leeway: .seconds(1))
        timer.setEventHandler { [weak self, weak client] in
            if let client { self?.refreshStatus(client) }
        }
        timer.resume()
        client.timer = timer
    }

    private func closed(_ client: Client) {
        setIdentifying(false, client)
        client.timer?.cancel()
        if self.client === client { self.client = nil }
    }

    private func receive(_ line: Data, from client: Client) {
        guard let request = try? JSONDecoder().decode(EditorRequest.self, from: line) else { return warn("pedido do editor ignorado") }
        client.editor.handle(request)
        if request.op == .identify { setIdentifying(client.editor.identifying, client) }
        // Responde sempre: a página desfaz o que o editor tiver recusado.
        client.lastPage = nil
        send(to: client)
    }

    private func setIdentifying(_ on: Bool, _ client: Client) {
        input.async { [weak self, weak client, controller, queue] in
            controller.setIdentification(on ? { button in
                queue.async {
                    guard let self, let client, self.client === client else { return }
                    client.editor.identified(button)
                    self.send(to: client)
                }
            } : nil)
        }
    }

    private func refreshStatus(_ client: Client) {
        input.async { [weak self, weak client, controller, queue] in
            let status = controller.status
            queue.async {
                guard let self, let client, self.client === client else { return }
                client.editor.model = status.model
                client.editor.charge = status.charge
                self.send(to: client)
            }
        }
    }

    private func send(to client: Client) {
        let page = client.editor.page
        guard page != client.lastPage else { return }
        client.lastPage = page
        client.connection.send(page)
    }
}
