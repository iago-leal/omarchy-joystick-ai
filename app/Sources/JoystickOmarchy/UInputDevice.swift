import CLinuxInput
import Foundation
import Glibc

/// Dispositivo virtual já criado por `uinput`. Todo acesso ocorre na fila `input`.
final class UInputDevice {
    private let fd: Int32

    /// Recebe o descritor ou `-errno`, como devolvido pela criação em C.
    init(_ result: Int32) throws {
        guard result >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: -result) ?? .EIO) }
        fd = result
    }

    func close() { jl_device_destroy(fd) }

    /// Escreve os eventos como um só relatório.
    func write(_ events: [(type: Int32, code: Int32, value: Int32)]) {
        guard !events.isEmpty else { return }
        var batch = events.map { input_event(time: timeval(), type: UInt16($0.type), code: UInt16($0.code), value: $0.value) }
        batch.append(input_event(time: timeval(), type: UInt16(EV_SYN), code: UInt16(SYN_REPORT), value: 0))
        let size = batch.count * MemoryLayout<input_event>.stride
        if Glibc.write(fd, &batch, size) != size { warn("falha no dispositivo virtual: \(String(cString: strerror(errno)))") }
    }
}
