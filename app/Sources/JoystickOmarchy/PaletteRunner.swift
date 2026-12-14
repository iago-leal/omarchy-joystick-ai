import Foundation
import JoystickCore

/// Executa a `PaletteMachine`: repetição do direcional, digitação do item e fechamento por inatividade. Todo acesso
/// ocorre na fila `input`.
final class PaletteRunner {
    var onRender: ((PaletteSnapshot) -> Void)?
    var onOpenEditor: (() -> Void)?

    private let queue: DispatchQueue
    private let keyboard: VirtualKeyboard
    private var machine: PaletteMachine
    private var repeatTimer: DispatchSourceTimer?
    private var idleTimer: DispatchSourceTimer?

    private static let idleSeconds = 60

    init(queue: DispatchQueue, keyboard: VirtualKeyboard, items: [PaletteItem]) {
        self.queue = queue
        self.keyboard = keyboard
        machine = PaletteMachine(items: items)
    }

    var isOpen: Bool { machine.isOpen }

    func open() {
        perform(machine.open())
        noteActivity()
    }

    func handle(_ button: ButtonID, pressed: Bool) { perform(pressed ? machine.press(button) : machine.release(button)) }

    func close(_ reason: PaletteCloseReason) { perform(machine.close(reason)) }

    /// A lista nova recria a máquina: o último item confirmado pode não existir mais nela.
    func apply(items: [PaletteItem]) {
        guard items != machine.items else { return }
        close(.configChanged)
        machine = PaletteMachine(items: items)
    }

    /// Qualquer entrada do controle adia o fechamento por inatividade.
    func noteActivity() {
        guard machine.isOpen else { return }
        if idleTimer == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.setEventHandler { [weak self] in self?.close(.idle) }
            timer.resume()
            idleTimer = timer
        }
        idleTimer?.schedule(deadline: .now() + .seconds(Self.idleSeconds), leeway: .seconds(1))
    }

    private func perform(_ effects: [PaletteEffect]) {
        for effect in effects {
            switch effect {
            case .render(let snapshot):
                if !snapshot.isOpen { idleTimer?.cancel(); idleTimer = nil }
                onRender?(snapshot)
            case .startRepeat: startRepeat()
            case .stopRepeat: stopRepeat()
            case .confirm(_, let item): keyboard.type(item.text, enterOn: item.pressEnter ? queue : nil)
            case .closed: break
            case .openEditor: onOpenEditor?()
            }
        }
    }

    private func startRepeat() {
        stopRepeat()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + KeyRepeat.delay, repeating: KeyRepeat.interval, leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.perform(self.machine.repeatTick())
        }
        timer.resume()
        repeatTimer = timer
    }

    private func stopRepeat() {
        repeatTimer?.cancel()
        repeatTimer = nil
    }
}
