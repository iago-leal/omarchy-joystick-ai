import Foundation
import JoystickCore

/// Publica o `ShellStatus` para o plugin da barra, que mostra o ícone e desenha a paleta. Só envia: a barra não manda
/// nada ao app. Todo acesso ocorre na fila `editor`.
final class ShellServer {
    static let socketName = "joystick-ai-barra.sock"

    private let socket: LineSocket
    private var markerPath: String { (socket.path as NSString).deletingLastPathComponent + "/joystick-ai.ativo" }

    private let queue: DispatchQueue
    private let input: DispatchQueue
    private let store: ConfigStore
    private let controller: ControllerRouter
    private var connections: [ObjectIdentifier: LineSocket.Connection] = [:]
    private var status = ShellStatus()
    private var timer: DispatchSourceTimer?

    private static let chargeInterval = 30

    init(queue: DispatchQueue, input: DispatchQueue, store: ConfigStore, controller: ControllerRouter) {
        self.queue = queue
        self.input = input
        self.store = store
        self.controller = controller
        socket = LineSocket(name: Self.socketName, queue: queue)
    }

    func start() {
        readStore(&status)
        store.onChange = { [weak self] in
            guard let self else { return }
            self.update(self.readStore)
        }
        if !socket.start(onConnection: { [weak self] in self?.accept($0) }) {
            return warn("a barra do Omarchy não poderá se conectar (\(String(cString: strerror(errno))))")
        }
        // O plugin observa este arquivo para saber quando vale a pena se conectar.
        unlink(markerPath)
        _ = FileManager.default.createFile(atPath: markerPath, contents: nil)
    }

    func remove() {
        unlink(markerPath)
        socket.remove()
    }

    /// Relê a carga e o controle ativo; chamado também a cada conexão e desconexão de controle.
    func refreshController() {
        input.async { [weak self, controller, queue] in
            let charge = controller.status.charge
            queue.async { self?.update { $0.set(charge: charge) } }
        }
    }

    func show(_ palette: PaletteSnapshot) {
        update {
            $0.paletteOpen = palette.isOpen
            $0.selection = palette.selection
        }
    }

    func show(_ mode: GameMode) {
        update {
            $0.gameMode = mode.isActive
            $0.gameModeManual = mode.isManual
        }
    }

    private func readStore(_ status: inout ShellStatus) {
        status.items = store.current.palette.map(ShellStatus.label)
        status.invalidConfig = store.invalid != nil
        status.invalidLine = store.invalid?.line
    }

    private func update(_ change: (inout ShellStatus) -> Void) {
        let old = status
        change(&status)
        guard status != old else { return }
        for connection in Array(connections.values) { connection.send(status) }
    }

    private func accept(_ connection: LineSocket.Connection) {
        let key = ObjectIdentifier(connection)
        connections[key] = connection
        connection.onClose = { [weak self] in
            guard let self else { return }
            self.connections[key] = nil
            if self.connections.isEmpty { self.timer?.cancel(); self.timer = nil }
        }
        connection.send(status)
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(Self.chargeInterval), leeway: .seconds(5))
        timer.setEventHandler { [weak self] in self?.refreshController() }
        timer.resume()
        self.timer = timer
    }
}
