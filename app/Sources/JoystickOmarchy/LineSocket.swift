import Foundation
import Glibc

/// Soquete local com mensagens de uma linha, só para o próprio usuário. Todo acesso ocorre na fila dada.
final class LineSocket {
    final class Connection {
        var onLine: ((Data) -> Void)?
        var onClose: (() -> Void)?

        private let fd: Int32
        private let source: DispatchSourceRead
        private var buffer = Data()
        private var closed = false
        private static let maxLine = 1 << 16

        fileprivate init(fd: Int32, queue: DispatchQueue) {
            self.fd = fd
            source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setCancelHandler { Glibc.close(fd) }
            source.setEventHandler { [weak self] in self?.read() }
        }

        fileprivate func start() { source.resume() }

        func close() {
            guard !closed else { return }
            closed = true
            source.cancel()
            onClose?()
        }

        func send(_ message: some Encodable) {
            guard !closed, var data = try? JSONEncoder().encode(message) else { return }
            data.append(0x0A)
            let sent = data.withUnsafeBytes { buffer -> Bool in
                var offset = 0
                while offset < buffer.count {
                    let count = Glibc.send(fd, buffer.baseAddress! + offset, buffer.count - offset, Int32(MSG_NOSIGNAL))
                    if count > 0 { offset += count; continue }
                    if errno == EINTR { continue }
                    var waiting = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    // Quem parou de ler não pode segurar a fila.
                    guard errno == EAGAIN, poll(&waiting, 1, 500) > 0 else { return false }
                }
                return true
            }
            if !sent { close() }
        }

        private func read() {
            var bytes = [UInt8](repeating: 0, count: 4096)
            while !closed {
                let count = Glibc.read(fd, &bytes, bytes.count)
                if count < 0 && errno == EINTR { continue }
                if count < 0 && errno == EAGAIN { break }
                guard count > 0 else { return close() }
                buffer.append(contentsOf: bytes.prefix(count))
                guard buffer.count <= Self.maxLine else { return close() }
            }
            while !closed, let end = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[buffer.startIndex..<end])
                buffer = Data(buffer[buffer.index(after: end)...])
                onLine?(line)
            }
        }
    }

    let path: String
    private let queue: DispatchQueue
    private var listener: DispatchSourceRead?

    init(name: String, queue: DispatchQueue) {
        path = Self.path(name: name)
        self.queue = queue
    }

    private static func path(name: String) -> String {
        (ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] ?? "/run/user/\(getuid())") + "/" + name
    }

    /// Se há alguém atendendo: um soquete que sobrou de um app encerrado à força recusa a conexão.
    static func isServed(name: String) -> Bool {
        let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue) | Int32(SOCK_CLOEXEC.rawValue), 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        return withAddress(path(name: name)) { Glibc.connect(fd, $0, $1) } == 0
    }

    /// Conexão a um soquete alheio, sem bloqueio nas leituras; `nil` se ninguém atende.
    static func connect(path: String) -> Int32? {
        let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue) | Int32(SOCK_CLOEXEC.rawValue), 0)
        guard fd >= 0 else { return nil }
        guard withAddress(path, { Glibc.connect(fd, $0, $1) }) == 0 else { close(fd); return nil }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        return fd
    }

    /// `nil` se o caminho não cabe no endereço.
    private static func withAddress<T>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    /// `false` se o soquete não pôde ser criado; `errno` diz por quê.
    func start(onConnection: @escaping (Connection) -> Void) -> Bool {
        unlink(path)
        let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue) | Int32(SOCK_NONBLOCK.rawValue) | Int32(SOCK_CLOEXEC.rawValue), 0)
        guard fd >= 0 else { return false }
        let bound = Self.withAddress(path) { bind(fd, $0, $1) }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 4) == 0 else { close(fd); return false }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [queue] in
            let client = Glibc.accept(fd, nil, nil)
            guard client >= 0 else { return }
            _ = fcntl(client, F_SETFL, O_NONBLOCK)
            _ = fcntl(client, F_SETFD, FD_CLOEXEC)
            let connection = Connection(fd: client, queue: queue)
            onConnection(connection)
            connection.start()
        }
        source.resume()
        listener = source
        return true
    }

    func remove() { unlink(path) }
}
