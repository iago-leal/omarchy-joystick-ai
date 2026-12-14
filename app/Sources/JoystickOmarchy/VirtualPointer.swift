import CLinuxInput
import Foundation
import JoystickCore

/// Mouse virtual por `uinput`, no lugar do `EventInjector` e do `ScrollInjector` do macOS.
///
/// O deslocamento é relativo: quem limita o cursor às telas é o compositor. Todo acesso ocorre na fila `input`.
final class VirtualPointer {
    static let name = "joystick-ai-pointer"
    /// `ScrollMapper` usa 20 px por linha e um entalhe de roda rola cerca de 3 linhas: 120 unidades para 60 px.
    private static let hiResPerPixel: Int32 = 2
    private static let hiResPerDetent: Int32 = 120

    private let device: UInputDevice
    private var wheelRest: (vertical: Int32, horizontal: Int32) = (0, 0)

    init() throws {
        device = try UInputDevice(jl_pointer_create(Self.name))
    }

    func close() { device.close() }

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
        guard vertical != 0 || horizontal != 0 else { return }
        let v = vertical * Self.hiResPerPixel, h = -horizontal * Self.hiResPerPixel
        wheelRest.vertical += v
        wheelRest.horizontal += h
        // O kernel pede os dois eixos: o de alta resolução e o clássico, a cada entalhe completo.
        let detentV = wheelRest.vertical / Self.hiResPerDetent, detentH = wheelRest.horizontal / Self.hiResPerDetent
        wheelRest.vertical -= detentV * Self.hiResPerDetent
        wheelRest.horizontal -= detentH * Self.hiResPerDetent
        write([(EV_REL, REL_WHEEL_HI_RES, v), (EV_REL, REL_WHEEL, detentV),
               (EV_REL, REL_HWHEEL_HI_RES, h), (EV_REL, REL_HWHEEL, detentH)])
    }

    func resetScroll() { wheelRest = (0, 0) }

    private func write(_ events: [(type: Int32, code: Int32, value: Int32)]) {
        device.write(events.filter { $0.type != EV_REL || $0.value != 0 })
    }
}
