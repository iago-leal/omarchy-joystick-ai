import Foundation
import Glibc

/// Acha os controles em `/dev/input` na abertura e a cada conexão.
final class GamepadMonitor {
    var onFound: ((Gamepad) -> Void)?
    private let queue: DispatchQueue
    private var known: Set<String> = []
    private var source: DispatchSourceRead?
    private static let directory = "/dev/input"

    init(queue: DispatchQueue) { self.queue = queue }

    func start() {
        let fd = inotify_init1(Int32(IN_NONBLOCK) | Int32(IN_CLOEXEC))
        // `IN_ATTRIB`: o nó nasce só do root, e o udev libera o acesso logo depois.
        if fd >= 0, inotify_add_watch(fd, Self.directory, UInt32(IN_CREATE) | UInt32(IN_ATTRIB)) >= 0 {
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in
                var buffer = [UInt8](repeating: 0, count: 4096)
                while read(fd, &buffer, buffer.count) > 0 {}
                self?.scan()
            }
            source.resume()
            self.source = source
        } else {
            warn("sem aviso de conexão: controles ligados depois da abertura não serão vistos")
        }
        scan()
    }

    /// Um controle novo pode ter ocupado o mesmo nó antes de o antigo ser dado como perdido; por isso a nova busca.
    func forget(_ path: String) {
        known.remove(path)
        scan()
    }

    private func scan() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.directory)) ?? []
        for name in names.sorted() where name.hasPrefix("event") {
            let path = Self.directory + "/" + name
            guard !known.contains(path), let gamepad = Gamepad(path: path, queue: queue) else { continue }
            known.insert(path)
            onFound?(gamepad)
            gamepad.start()
        }
    }
}
