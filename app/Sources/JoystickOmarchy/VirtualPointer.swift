import CLinuxInput
import Foundation
import JoystickCore

/// Mouse virtual por `uinput`, no lugar do `EventInjector` e do `ScrollInjector` do macOS.
///
/// O deslocamento é relativo: quem limita o cursor às telas é o compositor. Todo acesso ocorre na fila `input`.
final class VirtualPointer {
    static let name = "joystick-ai-pointer"
    static let scrollName = "joystick-ai-scroll"
    /// Pausa na rolagem que permite rearmar o botão sem atrasar o gesto seguinte.
    private static let rearmDelay = DispatchTimeInterval.milliseconds(500)

    private let queue: DispatchQueue
    private let device: UInputDevice
    /// A rolagem não usa a roda porque o Hyprland junta os passos finos dela em entalhes inteiros, e a página anda aos
    /// saltos. Este dispositivo se apresenta como trackpoint, cujo movimento, com o botão de rolagem apertado, a
    /// libinput entrega como rolagem contínua, pixel a pixel.
    private let scroller: UInputDevice
    private var rearm: DispatchWorkItem?

    init(queue: DispatchQueue) throws {
        self.queue = queue
        device = try UInputDevice(jl_pointer_create(Self.name))
        scroller = try UInputDevice(jl_scroll_create(Self.scrollName))
        // O compositor leva um instante para abrir o dispositivo, e um aperto anterior a isso se perde.
        queue.asyncAfter(deadline: .now() + .seconds(1)) { [weak self] in self?.holdScrollButton() }
    }

    func close() {
        device.close()
        scroller.close()
    }

    func move(by delta: PointDelta) {
        write([(EV_REL, REL_X, Int32(delta.dx)), (EV_REL, REL_Y, Int32(delta.dy))])
    }

    func post(_ action: MouseAction) {
        let (button, value): (MouseButton, Int32) = switch action {
        case .down(let button, _): (button, 1)
        case .up(let button, _): (button, 0)
        }
        write([(EV_KEY, button == .left ? BTN_LEFT : BTN_RIGHT, value)])
    }

    /// Recebe pixels na convenção do `ScrollMapper`: vertical negativo desce e horizontal negativo vai à direita.
    func scroll(vertical: Int32, horizontal: Int32) {
        rearm?.cancel()
        rearm = nil
        scroller.write([(EV_REL, REL_X, -horizontal), (EV_REL, REL_Y, -vertical)].filter { $0.2 != 0 })
    }

    /// O botão fica apertado entre os gestos, porque a libinput descarta os primeiros 200 ms depois de cada aperto.
    /// Ele é reapertado numa pausa, para voltar a valer se o compositor tiver reaberto o dispositivo.
    func endScroll() {
        rearm?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.rearm = nil
            self?.holdScrollButton()
        }
        rearm = item
        queue.asyncAfter(deadline: .now() + Self.rearmDelay, execute: item)
    }

    private func holdScrollButton() {
        scroller.write([(EV_KEY, BTN_TASK, 0)])
        scroller.write([(EV_KEY, BTN_TASK, 1)])
    }

    private func write(_ events: [(type: Int32, code: Int32, value: Int32)]) {
        device.write(events.filter { $0.type != EV_REL || $0.value != 0 })
    }
}
