import Foundation
import Glibc
import JoystickCore

/// Dono dos atalhos vigentes: lê, grava e percebe mudanças feitas por fora. Todo acesso ocorre na fila `editor`.
/// Uma leitura com erro nunca substitui a vigente.
final class ConfigStore {
    private(set) var current: ShortcutsDocument
    private(set) var invalid: ShortcutIssue?
    /// Chamado quando os atalhos passam a valer.
    var onApply: ((ShortcutsDocument) -> Void)?
    /// Chamado quando o arquivo muda por fora, inclusive para um conteúdo com erro.
    var onExternalChange: (() -> Void)?
    /// Chamado a cada mudança dos atalhos vigentes ou do erro do arquivo, venha de onde vier.
    var onChange: (() -> Void)?

    private let url: URL
    private let queue: DispatchQueue
    private var lastBytes: Data?
    private var watcher: DispatchSourceRead?

    init(url: URL, loaded: ConfigLoadResult, queue: DispatchQueue) {
        self.url = url
        self.queue = queue
        current = loaded.shortcuts
        invalid = loaded.shortcutIssues.first
        lastBytes = loaded.data
    }

    func save(_ document: ShortcutsDocument, confirmBackup: Bool) -> OmarchyEditor.SaveOutcome {
        switch ConfigWriter(url: url).write(document, confirmBackup: confirmBackup) {
        case .written(let bytes, _, _):
            lastBytes = bytes
            current = document
            invalid = nil
            onApply?(document)
            onChange?()
            watch()
            return .saved
        case .needsBackupConfirmation(let line): return .needsBackupConfirmation(line: line)
        case .failed(let message): return .failed(message: message)
        }
    }

    /// Observa a pasta, e não o arquivo, porque os editores gravam trocando o arquivo por outro. Cria a pasta,
    /// para perceber também o primeiro arquivo, que pode vir da IA.
    func watch() {
        guard watcher == nil else { return }
        let folder = ConfigWriter.resolveLinks(url).deletingLastPathComponent().path
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let fd = inotify_init1(Int32(IN_NONBLOCK) | Int32(IN_CLOEXEC))
        guard fd >= 0 else { return }
        guard inotify_add_watch(fd, folder, UInt32(IN_CLOSE_WRITE) | UInt32(IN_MOVED_TO)) >= 0 else { close(fd); return }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 4096)
            while read(fd, &buffer, buffer.count) > 0 {}
            self?.reload()
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }

    private func reload() {
        let result = ConfigLoader.load(from: url, defaults: OmarchyDefaults.document)
        // Arquivo removido: a vigente continua até a próxima abertura.
        guard let data = result.data, data != lastBytes else { return }
        lastBytes = data
        invalid = result.shortcutIssues.first
        if let invalid {
            warn("config.json recusado: \(invalid.path) (\(invalid.rule.rawValue))" + (invalid.line.map { ", linha \($0)" } ?? ""))
        } else if result.shortcuts != current {
            current = result.shortcuts
            onApply?(current)
        }
        onExternalChange?()
        onChange?()
    }
}
