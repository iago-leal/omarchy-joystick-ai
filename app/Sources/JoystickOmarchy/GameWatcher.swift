import Foundation
import Glibc
import JoystickCore

/// Percebe quando um jogo ganha ou perde o foco, pelos eventos do Hyprland. Todo acesso ocorre na fila própria.
final class GameWatcher {
    /// Chamado na fila própria, só quando o valor muda.
    var onChange: ((Bool) -> Void)?

    private let queue = DispatchQueue(label: "games")
    private var source: DispatchSourceRead?
    private var pending: [DispatchWorkItem] = []
    private var recheck: DispatchWorkItem?
    private var rechecksLeft = 0
    private var isGame = false

    private static let retrySeconds = 5
    /// A segunda leitura pega o que a janela só informa depois de abrir, como o tipo de conteúdo.
    private static let checkDelaysMs = [50, 2000]
    private static let fullscreenRecheckMs = 3000
    private static let maxRechecks = 20

    func start() { queue.async { self.connect() } }

    private func connect() {
        let environment = ProcessInfo.processInfo.environment
        let runtime = environment["XDG_RUNTIME_DIR"] ?? "/run/user/\(getuid())"
        guard let instance = environment["HYPRLAND_INSTANCE_SIGNATURE"],
              let fd = LineSocket.connect(path: "\(runtime)/hypr/\(instance)/.socket2.sock") else { return retry() }
        var tail: [UInt8] = []
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            guard let self else { return }
            var bytes = [UInt8](repeating: 0, count: 4096)
            var relevant = false
            while true {
                let count = read(fd, &bytes, bytes.count)
                if count < 0 && errno == EINTR { continue }
                if count < 0 && errno == EAGAIN { break }
                guard count > 0 else {
                    self.source?.cancel()
                    self.source = nil
                    return self.retry()
                }
                tail += bytes.prefix(count)
                while let end = tail.firstIndex(of: 0x0A) {
                    let name = String(decoding: tail[..<end].prefix { $0 != 0x3E }, as: UTF8.self)
                    if ["activewindowv2", "fullscreen", "closewindow"].contains(name) { relevant = true }
                    tail.removeSubrange(...end)
                }
                // Só o nome do evento interessa; um título enorme não precisa ser guardado.
                if tail.count > 65_536 { tail.removeAll() }
            }
            if relevant { self.schedule(Self.checkDelaysMs) }
        }
        source.resume()
        self.source = source
        schedule([0])
    }

    private func retry() { queue.asyncAfter(deadline: .now() + .seconds(Self.retrySeconds)) { [weak self] in self?.connect() } }

    private func schedule(_ delays: [Int]) {
        pending.forEach { $0.cancel() }
        rechecksLeft = Self.maxRechecks
        pending = delays.map { delay in
            let item = DispatchWorkItem { [weak self] in self?.check() }
            queue.asyncAfter(deadline: .now() + .milliseconds(delay), execute: item)
            return item
        }
    }

    private func check() {
        guard let window = Hyprland.focusedWindow() else { return }
        let found = window.isKnownGame || (window.mayBeGame && Self.readsGamepad(pid: window.pid))
        // Um jogo nativo pode abrir o controle bem depois de ocupar a tela.
        recheck?.cancel()
        if window.mayBeGame, !found, rechecksLeft > 0 {
            rechecksLeft -= 1
            let item = DispatchWorkItem { [weak self] in self?.check() }
            queue.asyncAfter(deadline: .now() + .milliseconds(Self.fullscreenRecheckMs), execute: item)
            recheck = item
        }
        guard found != isGame else { return }
        isGame = found
        onChange?(found)
    }

    /// Só os nós de controle são legíveis para o usuário, então qualquer nó de entrada aberto é um deles.
    private static func readsGamepad(pid: Int32) -> Bool {
        let folder = "/proc/\(pid)/fd"
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return false }
        return files.contains { file in
            guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: "\(folder)/\(file)") else { return false }
            return target.hasPrefix("/dev/input/event") || target.hasPrefix("/dev/input/js")
        }
    }
}
