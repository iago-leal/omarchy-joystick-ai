import CLinuxInput
import Foundation
import JoystickCore

/// Teclado virtual por `uinput`, no lugar do `KeyboardInjector` do macOS. Todo acesso ocorre na fila `input`.
final class VirtualKeyboard {
    static let name = "joystick-ai-keyboard"

    private let device: UInputDevice
    /// Quantas teclas ou botões mantêm cada modificador pressionado.
    private var modifierCounts: [KeyModifier: Int] = [:]
    private let textQueue = DispatchQueue(label: "text")

    init() throws {
        let keys = LinuxKeyCodes.all
        device = try UInputDevice(jl_keyboard_create(Self.name, keys, Int32(keys.count)))
    }

    func close() { device.close() }

    func modifierDown(_ modifier: KeyModifier) {
        modifierCounts[modifier, default: 0] += 1
        if modifierCounts[modifier] == 1 { post(LinuxKeyCodes.code(for: modifier), down: true) }
    }

    func modifierUp(_ modifier: KeyModifier) {
        guard let count = modifierCounts[modifier], count > 0 else { return }
        modifierCounts[modifier] = count - 1
        if count == 1 { post(LinuxKeyCodes.code(for: modifier), down: false) }
    }

    func chordDown(_ chord: KeyChord) {
        guard let code = LinuxKeyCodes.code(forMacKey: chord.keyCode) else { return }
        for modifier in chord.modifiers.sorted() { modifierDown(modifier) }
        post(code, down: true)
    }

    func chordUp(_ chord: KeyChord) {
        guard let code = LinuxKeyCodes.code(forMacKey: chord.keyCode) else { return }
        post(code, down: false)
        for modifier in chord.modifiers.sorted().reversed() { modifierUp(modifier) }
    }

    /// Digita pelo `wtype`, que não depende do *layout* do teclado, e depois, se pedido, dá Enter na fila `input`.
    func type(_ text: String, enterOn queue: DispatchQueue?) {
        textQueue.async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/wtype")
            process.arguments = ["--", text]
            do { try process.run() } catch { return warn("wtype indisponível; o texto não foi digitado") }
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return warn("o wtype não conseguiu digitar o texto") }
            // Folga para o aplicativo receber o texto, que vem de outro teclado virtual, antes do Enter.
            queue?.asyncAfter(deadline: .now() + .milliseconds(60)) {
                self?.chordDown(KeyChord(KeyChord.returnKey))
                self?.chordUp(KeyChord(KeyChord.returnKey))
            }
        }
    }

    private func post(_ code: UInt16, down: Bool) {
        device.write([(EV_KEY, Int32(code), down ? 1 : 0)])
    }
}
