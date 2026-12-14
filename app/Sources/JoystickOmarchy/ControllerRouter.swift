import Foundation
import JoystickCore

/// Liga os controles ao mouse e ao teclado virtuais: movimento e rolagem a 120 Hz, cliques e atalhos, com as regras
/// do `JoystickCore`.
///
/// Todo acesso ocorre na fila `input`.
final class ControllerRouter {
    private let queue: DispatchQueue
    private let pointer: VirtualPointer
    private let shortcuts: ShortcutRunner
    private let palette: PaletteRunner
    private let settings: PointerSettings
    private var registry = ActiveControllerRegistry<ObjectIdentifier>()
    /// Filtro de rajadas do DualShock 4 (`BUG-20260922-33HN`), por controle.
    private var debouncers: [ObjectIdentifier: ButtonDebouncer] = [:]
    /// Botões traseiros do GameSir, por controle, e os eventos à espera de saber se o L1 é de um deles.
    private var paddles: [ObjectIdentifier: PaddleFilter] = [:]
    private var waiting: [(button: ButtonID, pressed: Bool, time: UInt64)] = []
    private var waitingFlush: DispatchWorkItem?
    private var gamepads: [ObjectIdentifier: Gamepad] = [:]
    private var engine: PointerMotionEngine
    private var scroll: ScrollMapper
    private var scrollAxis = ScrollAxisLock()
    private var clicks: ClickStateMachine
    private var windowLayer = WindowLayer()
    private var timer: DispatchSourceTimer?
    /// Com a identificação ligada, os botões vão ao editor em vez de agir.
    private var onIdentify: ((ButtonID) -> Void)?
    /// Chamado quando um controle entra ou sai.
    var onControllersChange: (() -> Void)?
    private var lastTickNs: UInt64 = 0
    /// No modo jogo, só PS segurado é ouvido.
    private(set) var gameMode = GameMode()
    var onGameModeChange: ((GameMode) -> Void)?
    private var gameHold: DispatchWorkItem?

    /// Maior intervalo aceito entre ticks, para que um atraso do sistema não vire salto do cursor.
    private static let maxTickSeconds = 0.05
    /// O duplo clique é reconhecido pelos aplicativos no Linux; a posição só alimenta a contagem do núcleo.
    private static let anyPoint = ScreenPoint(x: 0, y: 0)

    init(queue: DispatchQueue, pointer: VirtualPointer, shortcuts: ShortcutRunner, palette: PaletteRunner,
         settings: PointerSettings) {
        self.queue = queue
        self.pointer = pointer
        self.shortcuts = shortcuts
        self.palette = palette
        self.settings = settings
        engine = PointerMotionEngine(settings: settings)
        scroll = ScrollMapper(unit: .pixel, settings: settings)
        clicks = ClickStateMachine(settings: settings)
    }

    func attach(_ gamepad: Gamepad, onGone: @escaping () -> Void) {
        let key = ObjectIdentifier(gamepad)
        gamepads[key] = gamepad
        if gamepad.info.model == .dualShock4 {
            debouncers[key] = ButtonDebouncer()
            paddles[key] = PaddleFilter()
        }
        _ = registry.connect(key: key, info: gamepad.info, accepted: true)
        say("conectado: \(gamepad.info.name) (\(gamepad.info.model.rawValue), \(gamepad.info.connection.rawValue))"
            + (registry.isActive(key) ? "" : ", na fila"))
        onControllersChange?()
        gamepad.onChange = { [weak self] change, time in self?.handle(change, from: key, time: time) }
        gamepad.onGone = { [weak self] in
            self?.detach(key)
            onGone()
        }
    }

    /// Liga ou desliga a identificação pelo editor; os cliques continuam funcionando, para operar a janela.
    func setIdentification(_ handler: ((ButtonID) -> Void)?) {
        if (handler == nil) != (onIdentify == nil) { shortcuts.releaseAll() }
        if handler != nil { palette.close(.identify) }
        onIdentify = handler
    }

    var status: (model: ControllerModel?, charge: ChargeDisplay) {
        let active = gamepads.first { registry.isActive($0.key) }?.value
        return (active?.info.model, .decide(hasActiveController: active != nil, charge: active?.charge))
    }

    func gameFocusChanged(_ isGame: Bool) { changeGameMode { $0.focusChanged(isGame: isGame) } }

    private func changeGameMode(_ change: (inout GameMode) -> Void) {
        let old = gameMode
        change(&gameMode)
        guard gameMode != old else { return }
        if gameMode.isActive, !old.isActive {
            palette.close(.gameMode)
            releaseAll()
        }
        if gameMode.isActive != old.isActive { say(gameMode.isActive ? "modo jogo ligado" : "modo jogo desligado") }
        onGameModeChange?(gameMode)
    }

    /// PS segurado liga e desliga o modo jogo; um toque continua com a ação dele. Como modificador, PS já é feito para
    /// ficar segurado, e só serve aqui para sair do modo.
    private func trackGameHold(_ button: ButtonID, pressed: Bool) {
        guard button == .ps else { return }
        gameHold?.cancel()
        gameHold = nil
        guard pressed, onIdentify == nil, gameMode.isActive || !shortcuts.isModifier(.ps) else { return }
        let item = DispatchWorkItem { [weak self] in self?.changeGameMode { $0.toggle() } }
        gameHold = item
        queue.asyncAfter(deadline: .now() + .milliseconds(GameMode.holdMs), execute: item)
    }

    /// Solta tudo e para; usado na desconexão do controle ativo e no encerramento.
    func releaseAll() {
        gameHold?.cancel()
        gameHold = nil
        waitingFlush?.cancel()
        waitingFlush = nil
        waiting.removeAll()
        for key in paddles.keys { paddles[key]?.reset() }
        windowLayer = WindowLayer()
        shortcuts.releaseAll()
        clicks.releaseAll().forEach(pointer.post)
        _ = engine.setLeftStick(x: 0, y: 0, pressed: [])
        if isScrolling { pointer.endScroll() }
        _ = engine.setRightStick(x: 0, y: 0)
        scroll.reset()
        scrollAxis = ScrollAxisLock()
        stopTimer()
    }

    private func detach(_ key: ObjectIdentifier) {
        let outcome = registry.disconnect(key: key)
        if outcome.wasActive {
            palette.close(.disconnected)
            releaseAll()
        }
        gamepads[key] = nil
        debouncers[key] = nil
        paddles[key] = nil
        onControllersChange?()
        say("desconectado: \(outcome.removed?.name ?? "controle")" + (outcome.promoted.map { "; ativo: \($0.name)" } ?? ""))
    }

    private func handle(_ change: Gamepad.Change, from key: ObjectIdentifier, time: UInt64) {
        if registry.isActive(key) { palette.noteActivity() }
        switch change {
        case .button(let button, let pressed):
            // O soltar é medido antes do filtro de rajadas, que o atrasa.
            if !pressed { settlePaddle(button, from: key, time: time) }
            if let model = registry.info(for: key)?.model, ButtonDebouncer.applies(to: button, model: model),
               !debounce(button, pressed: pressed, from: key, time: time) { return }
            if pressed, holdPaddle(button, from: key, time: time) { return }
            route(button, pressed: pressed, from: key, time: time)
        case .leftStick(let x, let y):
            guard registry.isActive(key), !gameMode.isActive else { return }
            let stick = Normalization.stick(x: x, y: y, deadzone: settings.deadzone)
            apply(engine.setLeftStick(x: stick.x, y: stick.y, pressed: registry.pressed))
        case .rightStick(let x, let y):
            guard registry.isActive(key), !gameMode.isActive else { return }
            let raw = Normalization.stick(x: x, y: y, deadzone: settings.deadzone)
            let stick = scrollAxis.filter(x: raw.x, y: raw.y)
            let wasScrolling = isScrolling
            let out = engine.setRightStick(x: stick.x, y: stick.y)
            if out.scrollOnset {
                scroll.reset()
                scrollStep(dt: PointerMotionEngine.tickInterval)
            } else if wasScrolling, !isScrolling {
                pointer.endScroll()
            }
            apply(out)
        }
    }

    /// Retém o botão que veio no ritmo de um botão traseiro, até o soltar decidir.
    private func holdPaddle(_ button: ButtonID, from key: ObjectIdentifier, time: UInt64) -> Bool {
        guard registry.isActive(key), !gameMode.isActive, paddles[key]?.press(button, at: time) == true else { return false }
        waiting.append((button, true, time))
        scheduleFlush(afterNs: PaddleFilter.decisionNs(for: button), from: key)
        return true
    }

    /// Decide o botão retido. Se era um traseiro, ele toma o lugar do botão gravado, como um toque único e sem o L1.
    private func settlePaddle(_ button: ButtonID, from key: ObjectIdentifier, time: UInt64) {
        guard registry.isActive(key), !gameMode.isActive, let outcome = paddles[key]?.release(button, at: time) else { return }
        switch outcome {
        case .none: return
        case .hand: break
        case .paddle(let paddle):
            let modifier = PaddleFilter.modifier
            if shortcuts.heldModifiers.contains(modifier) { shortcuts.handle(modifier, pressed: false) }
            if let index = waiting.firstIndex(where: { $0.button == button && $0.pressed }) {
                waiting.replaceSubrange(index...index, with: [(paddle, true, time), (paddle, false, time)])
            }
        }
        flushWaiting(from: key)
    }

    /// Entrega o botão, ou o retém enquanto o L1 recém-apertado ainda puder ser de um botão traseiro.
    private func route(_ button: ButtonID, pressed: Bool, from key: ObjectIdentifier, time: UInt64) {
        guard registry.isActive(key), !gameMode.isActive, !ShortcutConfig.pointerButtons.contains(button) else {
            return deliver(button, pressed: pressed, from: key, time: time)
        }
        if button == PaddleFilter.modifier { flushWaiting(from: key) }
        let isModifier = shortcuts.isModifier(button)
        if waiting.contains(where: { $0.button == button }) || (paddles[key]?.isUndecided == true && (pressed || isModifier)) {
            waiting.append((button, pressed, time))
        } else if pressed, !isModifier, let delay = paddles[key]?.delayNs(for: button, at: time) {
            waiting.append((button, pressed, time))
            if waitingFlush == nil { scheduleFlush(afterNs: delay, from: key) }
        } else {
            deliver(button, pressed: pressed, from: key, time: time)
        }
    }

    private func scheduleFlush(afterNs delay: UInt64, from key: ObjectIdentifier) {
        waitingFlush?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.flushWaiting(from: key) }
        waitingFlush = item
        queue.asyncAfter(deadline: .now() + .nanoseconds(Int(delay)), execute: item)
    }

    private func flushWaiting(from key: ObjectIdentifier) {
        waitingFlush?.cancel()
        waitingFlush = nil
        paddles[key]?.expire()
        let events = waiting
        waiting.removeAll()
        for event in events { deliver(event.button, pressed: event.pressed, from: key, time: event.time) }
    }

    private func deliver(_ button: ButtonID, pressed: Bool, from key: ObjectIdentifier, time: UInt64) {
        guard pressed ? registry.press(button, from: key) : registry.release(button, from: key) else { return }
        trackGameHold(button, pressed: pressed)
        if gameMode.isActive { return }
        if let onIdentify, !ShortcutConfig.pointerButtons.contains(button) {
            if pressed { onIdentify(button) }
            return
        }
        // Os botões de clique continuam no mouse, mesmo com a paleta aberta.
        if palette.isOpen, !ShortcutConfig.pointerButtons.contains(button) {
            palette.handle(button, pressed: pressed)
            return
        }
        switch windowLayer.handle(button, pressed: pressed, timeNs: time, modifiers: shortcuts.heldModifiers) {
        case .pass: break
        case .consumed: return
        case .window(let action): return Hyprland.perform(action)
        case .rightClick: return rightClick(time)
        }
        let action = pressed ? clicks.press(button, at: Self.anyPoint, timeNs: time)
            : clicks.release(button, at: Self.anyPoint, timeNs: time)
        if let action { pointer.post(action) }
        shortcuts.handle(button, pressed: pressed)
    }

    private func rightClick(_ time: UInt64) {
        clicks.press(.r2, at: Self.anyPoint, timeNs: time).map(pointer.post)
        // Um clique de duração zero pode ser descartado pelo filtro de botões do sistema.
        queue.asyncAfter(deadline: .now() + .milliseconds(20)) { [weak self] in
            self?.clicks.release(.r2, at: Self.anyPoint, timeNs: time).map { self?.pointer.post($0) }
        }
    }

    /// Devolve `true` quando a borda deve ser entregue agora; o soltar fica retido até a janela vencer.
    private func debounce(_ button: ButtonID, pressed: Bool, from key: ObjectIdentifier, time: UInt64) -> Bool {
        if pressed { return debouncers[key]?.press(button, at: time) ?? true }
        guard debouncers[key]?.release(button, at: time) == true else { return false }
        // A folga de 5 ms garante que o relógio já tenha vencido a janela.
        queue.asyncAfter(deadline: .now() + .nanoseconds(Int(ButtonDebouncer.windowNs) + 5_000_000)) { [weak self] in
            let now = MonotonicClock.nowNs()
            guard let self, self.debouncers[key]?.flush(button, at: now) == true else { return }
            self.route(button, pressed: false, from: key, time: now)
        }
        return false
    }

    private func apply(_ out: MotionOutput) {
        if let move = out.move { pointer.move(by: move) }
        switch out.timer {
        case .start: startTimer()
        case .stop: stopTimer()
        case .none: break
        }
    }

    private func tick() {
        let now = MonotonicClock.nowNs()
        let dt = min(Self.maxTickSeconds, Double(now &- lastTickNs) / 1e9)
        lastTickNs = now
        apply(engine.tick(dt: dt, pressed: registry.pressed))
        scrollStep(dt: dt)
    }

    private var isScrolling: Bool { engine.state.rightStick != (0, 0) }

    private func scrollStep(dt: Double) {
        guard isScrolling else { return }
        let stick = engine.state.rightStick
        let step = scroll.step(x: stick.x, y: stick.y, dt: dt,
                               precision: PointerMotionEngine.precisionActive(pressed: registry.pressed))
        pointer.scroll(vertical: step.vertical, horizontal: step.horizontal)
    }

    private func startTimer() {
        guard timer == nil else { return }
        lastTickNs = MonotonicClock.nowNs()
        let source = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        let interval = DispatchTimeInterval.nanoseconds(Int(PointerMotionEngine.tickInterval * 1e9))
        source.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(1))
        source.setEventHandler { [weak self] in self?.tick() }
        source.resume()
        timer = source
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }
}
