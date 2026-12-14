import Foundation
import JoystickCore

/// Executa no teclado virtual as ações do `ShortcutMapper`. Todo acesso ocorre na fila `input`.
///
/// O compositor repete sozinho toda tecla mantida. Por isso só os acordes com repetição ficam pressionados com o botão;
/// os demais saem como um toque único, para que segurar ✕ não mande vários Enter.
final class ShortcutRunner {
    private let queue: DispatchQueue
    private let keyboard: VirtualKeyboard
    private var mapper: ShortcutMapper
    /// Acordes mantidos e quantos botões mantêm cada um.
    private var heldChords: [KeyChord: Int] = [:]

    var onOpenPalette: (() -> Void)?

    init(queue: DispatchQueue, keyboard: VirtualKeyboard, config: ShortcutConfig) {
        self.queue = queue
        self.keyboard = keyboard
        mapper = ShortcutMapper(config: config)
    }

    /// Modificadores segurados, pela configuração em vigor.
    var heldModifiers: Set<ButtonID> { Set(mapper.modifierOrder) }

    func isModifier(_ button: ButtonID) -> Bool { mapper.config.isModifier(button) }

    func handle(_ button: ButtonID, pressed: Bool) {
        perform(pressed ? mapper.press(button) : mapper.release(button))
    }

    /// Troca os atalhos; o que estiver pressionado é solto antes.
    func apply(_ config: ShortcutConfig) {
        releaseAll()
        mapper = ShortcutMapper(config: config)
    }

    func releaseAll() { perform(mapper.releaseAll()) }

    private func perform(_ actions: [ShortcutAction]) {
        for action in actions {
            switch action {
            case .keyDown(let chord, let repeats):
                keyboard.chordDown(chord)
                if repeats { heldChords[chord, default: 0] += 1 } else { keyboard.chordUp(chord) }
            case .keyUp(let chord):
                guard let count = heldChords[chord] else { continue }
                heldChords[chord] = count > 1 ? count - 1 : nil
                keyboard.chordUp(chord)
            case .text(let text, let pressEnter):
                keyboard.type(text, enterOn: pressEnter ? queue : nil)
            case .modifierDown(let modifier): keyboard.modifierDown(modifier)
            case .modifierUp(let modifier): keyboard.modifierUp(modifier)
            case .openPalette:
                releaseAll()
                onOpenPalette?()
            case .systemDown(let shortcut):
                switch OmarchyDefaults.action(for: shortcut) {
                case .chord(let chord)?:
                    keyboard.chordDown(chord)
                    keyboard.chordUp(chord)
                case .openConsole?: Hyprland.setConsole(open: true)
                case .closeConsole?: Hyprland.setConsole(open: false)
                case nil: break
                }
            case .systemUp: break
            }
        }
    }
}
