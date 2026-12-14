import CLinuxInput
import Foundation
import Glibc
import JoystickCore

/// Um controle aberto por `evdev`. Os drivers `hid-playstation` e `hid-nintendo` já entregam os botões por posição e,
/// ao contrário do macOS, também o PS e o Home.
final class Gamepad {
    enum Change {
        case button(ButtonID, pressed: Bool)
        case leftStick(x: Double, y: Double)
        case rightStick(x: Double, y: Double)
    }

    let path: String
    let info: ControllerInfo
    var onChange: ((Change, UInt64) -> Void)?
    var onGone: (() -> Void)?

    private let fd: Int32
    private let source: DispatchSourceRead
    private let analogTriggers: Bool
    private var ranges: [Int32: input_absinfo] = [:]
    private var raw: [Int32: Int32] = [:]
    private var triggers: [ButtonID: TriggerTracker] = [.l2: TriggerTracker(), .r2: TriggerTracker()]
    private var dirtySticks: Set<Int32> = []
    private var dropped = false
    private var finished = false

    private static let keys: [Int32: ButtonID] = [
        BTN_SOUTH: .cross, BTN_EAST: .circle, BTN_WEST: .square, BTN_NORTH: .triangle,
        BTN_TL: .l1, BTN_TR: .r1, BTN_TL2: .l2, BTN_TR2: .r2, BTN_THUMBL: .l3, BTN_THUMBR: .r3,
        BTN_START: .options, BTN_SELECT: .create, BTN_MODE: .ps, BTN_Z: .share,
    ]
    private static let axes = [ABS_X, ABS_Y, ABS_RX, ABS_RY, ABS_Z, ABS_RZ, ABS_HAT0X, ABS_HAT0Y]

    /// `nil` quando o nó não é um controle de um modelo aceito ou ainda não pode ser lido.
    init?(path: String, queue: DispatchQueue) {
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var id = input_id()
        var name = [CChar](repeating: 0, count: 256)
        let identity: ControllerModel.HIDIdentity
        guard jl_gamepad_open(fd, &id, &name, 255) else { Glibc.close(fd); return nil }
        identity = .init(vendorID: Int(id.vendor), productID: Int(id.product))
        guard let model = ControllerModel.allCases.first(where: { $0.matches(identity) }) else { Glibc.close(fd); return nil }
        let connection: ConnectionType = switch Int32(id.bustype) {
        case BUS_BLUETOOTH: .bluetooth
        case BUS_USB: .usb
        default: .unknown
        }
        self.fd = fd
        self.path = path
        info = ControllerInfo(id: UUID(), name: String(cString: name), connection: connection,
                              connectedAt: MonotonicClock.nowNs(), atStartup: false, model: model)
        analogTriggers = jl_has_abs(fd, ABS_Z) && jl_has_abs(fd, ABS_RZ)
        for axis in Self.axes {
            var range = input_absinfo()
            if jl_has_abs(fd, axis), jl_abs_info(fd, axis, &range) { ranges[axis] = range; raw[axis] = range.value }
        }
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setCancelHandler { Glibc.close(fd) }
        source.setEventHandler { [weak self] in self?.read() }
    }

    func start() { source.resume() }

    /// Carga informada pelo driver em `/sys`; `nil` se ele não a informa.
    var charge: ControllerCharge? {
        let node = path.split(separator: "/").last.map(String.init) ?? ""
        let folder = "/sys/class/input/\(node)/device/device/power_supply"
        guard let name = try? FileManager.default.contentsOfDirectory(atPath: folder).first else { return nil }
        func value(_ file: String) -> String? {
            (try? String(contentsOfFile: "\(folder)/\(name)/\(file)", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let percent = value("capacity").flatMap(Double.init) else { return nil }
        let state: ControllerChargeState = switch value("status") {
        case "Charging": .charging
        case "Full": .full
        case "Discharging", "Not charging": .discharging
        default: .unknown
        }
        return ControllerCharge(level: percent / 100, state: state)
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        source.cancel()
        onGone?()
    }

    private func read() {
        var events = [input_event](repeating: input_event(), count: 64)
        let stride = MemoryLayout<input_event>.stride
        while !finished {
            let count = Glibc.read(fd, &events, events.count * stride)
            if count < 0 && errno == EINTR { continue }
            if count < 0 && errno == EAGAIN { return }
            guard count > 0 else { finish(); return }
            for event in events.prefix(count / stride) { handle(event) }
        }
    }

    private func handle(_ event: input_event) {
        let code = Int32(event.code)
        let time = UInt64(event.time.tv_sec) * 1_000_000_000 + UInt64(event.time.tv_usec) * 1_000
        if Int32(event.type) == EV_SYN {
            if code == SYN_DROPPED { dropped = true }
            if code == SYN_REPORT {
                // O kernel perdeu eventos: o estado é relido inteiro, para nenhum botão ficar preso.
                if dropped { dropped = false; resync(time) }
                flushSticks(time)
            }
            return
        }
        guard !dropped else { return }
        switch Int32(event.type) {
        case EV_KEY where event.value != 2: key(code, pressed: event.value == 1, time)
        case EV_ABS: axis(code, event.value, time)
        default: break
        }
    }

    private func key(_ code: Int32, pressed: Bool, _ time: UInt64) {
        guard let button = Self.keys[code] else { return }
        // Com gatilho analógico vale o limiar do núcleo, e não o bit digital do driver.
        if analogTriggers, button == .l2 || button == .r2 { return }
        onChange?(.button(button, pressed: pressed), time)
    }

    private func axis(_ code: Int32, _ value: Int32, _ time: UInt64) {
        let old = raw.updateValue(value, forKey: code) ?? 0
        switch code {
        case ABS_X, ABS_Y, ABS_RX, ABS_RY: dirtySticks.insert(code)
        case ABS_Z: trigger(.l2, code, time)
        case ABS_RZ: trigger(.r2, code, time)
        case ABS_HAT0X: hat(old, value, negative: .dpadLeft, positive: .dpadRight, time)
        case ABS_HAT0Y: hat(old, value, negative: .dpadUp, positive: .dpadDown, time)
        default: break
        }
    }

    private func trigger(_ button: ButtonID, _ code: Int32, _ time: UInt64) {
        let value = (normalized(code) + 1) / 2
        if let pressed = triggers[button]?.update(value) { onChange?(.button(button, pressed: pressed), time) }
    }

    private func hat(_ old: Int32, _ new: Int32, negative: ButtonID, positive: ButtonID, _ time: UInt64) {
        guard old.signum() != new.signum() else { return }
        if old != 0 { onChange?(.button(old < 0 ? negative : positive, pressed: false), time) }
        if new != 0 { onChange?(.button(new < 0 ? negative : positive, pressed: true), time) }
    }

    /// Um relatório do controle pode trazer os dois eixos; o analógico sai uma vez só, com ambos.
    private func flushSticks(_ time: UInt64) {
        if dirtySticks.contains(ABS_X) || dirtySticks.contains(ABS_Y) {
            onChange?(.leftStick(x: normalized(ABS_X), y: -normalized(ABS_Y)), time)
        }
        if dirtySticks.contains(ABS_RX) || dirtySticks.contains(ABS_RY) {
            onChange?(.rightStick(x: normalized(ABS_RX), y: -normalized(ABS_RY)), time)
        }
        dirtySticks.removeAll()
    }

    /// De −1 a 1, com Y para baixo, como no `evdev`.
    private func normalized(_ code: Int32) -> Double {
        guard let range = ranges[code], range.maximum > range.minimum else { return 0 }
        let low = Double(range.minimum), high = Double(range.maximum)
        return (Double(raw[code] ?? 0) - low) / (high - low) * 2 - 1
    }

    private func resync(_ time: UInt64) {
        for code in Self.keys.keys {
            let state = jl_key_state(fd, code)
            if state >= 0 { key(code, pressed: state == 1, time) }
        }
        for code in ranges.keys {
            var now = input_absinfo()
            if jl_abs_info(fd, code, &now) { axis(code, now.value, time) }
        }
    }
}
