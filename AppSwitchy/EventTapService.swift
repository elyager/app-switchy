@preconcurrency import CoreGraphics

@MainActor
protocol EventTapServiceDelegate: AnyObject {
    func eventTapDidTriggerCycle(_ direction: CycleDirection)
    func eventTapDidTypeFilterCharacter(_ character: Character)
    func eventTapDidBackspaceFilter()
    func eventTapDidNavigateSubmenu(_ direction: CycleDirection)
    func eventTapDidRequestCommit()
    func eventTapDidRequestCancel()
    func eventTapHealthDidChange(_ healthy: Bool)
}

extension EventTapServiceDelegate {
    func eventTapDidTypeFilterCharacter(_ character: Character) {}
    func eventTapDidBackspaceFilter() {}
    func eventTapDidNavigateSubmenu(_ direction: CycleDirection) {}
}

@MainActor
final class EventTapService {
    weak var delegate: EventTapServiceDelegate?
    var fallbackShortcut: FallbackShortcut = .commandTab {
        didSet { interpreter.fallbackShortcut = fallbackShortcut }
    }

    private enum Delivery {
        case cycle(CycleDirection, UInt64)
        case filterCharacter(Character, UInt64)
        case filterBackspace(UInt64)
        case submenu(CycleDirection, UInt64)
        case commit(UInt64)
        case cancel(UInt64)
        case health(Bool, UInt64)

        var gestureID: UInt64 {
            switch self {
            case .cycle(_, let id),
                 .filterCharacter(_, let id),
                 .filterBackspace(let id),
                 .submenu(_, let id),
                 .commit(let id),
                 .cancel(let id),
                 .health(_, let id):
                id
            }
        }
    }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var interpreter = KeyboardGestureInterpreter()
    private var nativeRemapper = NativeShortcutRemapper()
    private let repeatScheduler: ShortcutRepeatScheduler
    private var pendingDeliveries: [Delivery] = []
    private var deliveryTask: Task<Void, Never>?
    private var deliveryGeneration = 0
    private var deliveringGestureID: UInt64?
    private let syntheticEventMarker: Int64 = 0x41535759
    private let readPhysicalFlags: () -> CGEventFlags
    private let isPhysicalKeyDown: (CGKeyCode) -> Bool

    init(
        readPhysicalFlags: @escaping () -> CGEventFlags = { CGEventSource.flagsState(.hidSystemState) },
        isPhysicalKeyDown: @escaping (CGKeyCode) -> Bool = { CGEventSource.keyState(.hidSystemState, key: $0) },
        repeatTiming: @escaping () -> (initialDelay: Duration, interval: Duration) = {
            (HoldRepeatTiming.initialDelay, HoldRepeatTiming.interval)
        }
    ) {
        self.readPhysicalFlags = readPhysicalFlags
        self.isPhysicalKeyDown = isPhysicalKeyDown
        self.repeatScheduler = ShortcutRepeatScheduler(timing: repeatTiming)
    }

    var isHealthy: Bool {
        guard let tap else { return false }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    func start() {
        stop()
        enqueue(.cancel(interpreter.gestureID))

        let eventTypes: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = eventTypes.reduce(CGEventMask(0)) { partial, eventType in
            partial | (CGEventMask(1) << eventType.rawValue)
        }
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: appSwitcherEventTapCallback,
            userInfo: userInfo
        ) else {
            enqueue(.health(false, interpreter.gestureID))
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
        CGEvent.tapEnable(tap: tap, enable: true)
        enqueue(.health(isHealthy, interpreter.gestureID))
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        source = nil
        tap = nil
        repeatScheduler.stop()
        interpreter.reset()
        resetNativeRemapping()
        invalidateDeliveries()
    }

    func cancelActiveGesture() {
        let boundary = deliveringGestureID
        if boundary.map({ interpreter.gestureID <= $0 }) ?? true {
            repeatScheduler.stop()
            interpreter.cancelActiveGesture()
        }
        // Keep lifecycle notifications queued even when the coordinator cancels
        // in response to an earlier cancellation notification.
        pendingDeliveries.removeAll { delivery in
            switch delivery {
            case .cycle, .filterCharacter, .filterBackspace, .submenu, .commit:
                boundary.map { delivery.gestureID <= $0 } ?? true
            case .cancel, .health:
                false
            }
        }
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            repeatScheduler.stop()
            interpreter.reset()
            resetNativeRemapping()
            invalidateDeliveries()
            enqueue(.cancel(interpreter.gestureID))
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            enqueue(.health(isHealthy, interpreter.gestureID))
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }

        let inputType: KeyboardInputType
        switch type {
        case .keyDown: inputType = .keyDown
        case .keyUp: inputType = .keyUp
        case .flagsChanged: inputType = .flagsChanged
        default: return Unmanaged.passUnretained(event)
        }
        let input = KeyboardInput(
            type: inputType,
            keyCode: CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode)),
            flags: event.flags,
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            character: inputType == .keyDown ? Self.unicodeCharacter(from: event) : nil
        )
        let remapping = nativeRemapper.handle(input)
        remapping.events.forEach(postSyntheticKey)
        if remapping.suppressOriginal { return nil }

        switch interpreter.handle(input) {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .suppress:
            repeatScheduler.stop()
            return nil
        case .stopCycling:
            repeatScheduler.stop()
            return Unmanaged.passUnretained(event)
        case .cycle(let direction):
            if inputType == .flagsChanged {
                repeatScheduler.updateDirection(direction)
                return Unmanaged.passUnretained(event)
            }
            if input.isRepeat {
                repeatScheduler.updateDirection(direction)
                return nil
            }
            let gestureID = interpreter.gestureID
            let activeKeyCode = input.keyCode
            repeatScheduler.start(
                direction,
                shouldContinue: { [weak self] in
                    self?.isPhysicalKeyDown(activeKeyCode) ?? false
                },
                perform: { [weak self] direction in
                    self?.enqueue(.cycle(direction, gestureID))
                }
            )
            return nil
        case .filterCharacter(let character):
            repeatScheduler.stop()
            enqueue(.filterCharacter(character, interpreter.gestureID))
            return nil
        case .filterBackspace:
            repeatScheduler.stop()
            enqueue(.filterBackspace(interpreter.gestureID))
            return nil
        case .submenuDown:
            repeatScheduler.stop()
            enqueue(.submenu(.forward, interpreter.gestureID))
            return nil
        case .submenuUp:
            repeatScheduler.stop()
            enqueue(.submenu(.backward, interpreter.gestureID))
            return nil
        case .commit:
            repeatScheduler.stop()
            enqueue(.commit(interpreter.gestureID))
            return inputType == .keyUp ? nil : Unmanaged.passUnretained(event)
        case .cancel:
            repeatScheduler.stop()
            enqueue(.cancel(interpreter.gestureID))
            return nil
        }
    }

    /// Input decisions stay synchronous; discovery, UI, and activation run after
    /// the tap returns. One FIFO preserves even a complete chord received at once.
    private func enqueue(_ delivery: Delivery) {
        pendingDeliveries.append(delivery)
        guard deliveryTask == nil else { return }
        let generation = deliveryGeneration
        deliveryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while generation == deliveryGeneration, !Task.isCancelled, !pendingDeliveries.isEmpty {
                let delivery = pendingDeliveries.removeFirst()
                deliveringGestureID = delivery.gestureID
                switch delivery {
                case .cycle(let direction, _): delegate?.eventTapDidTriggerCycle(direction)
                case .filterCharacter(let character, _): delegate?.eventTapDidTypeFilterCharacter(character)
                case .filterBackspace: delegate?.eventTapDidBackspaceFilter()
                case .submenu(let direction, _): delegate?.eventTapDidNavigateSubmenu(direction)
                case .commit: delegate?.eventTapDidRequestCommit()
                case .cancel: delegate?.eventTapDidRequestCancel()
                case .health(let healthy, _): delegate?.eventTapHealthDidChange(healthy)
                }
                deliveringGestureID = nil
            }
            if generation == deliveryGeneration { deliveryTask = nil }
        }
    }

    private func invalidateDeliveries() {
        deliveryGeneration &+= 1
        deliveryTask?.cancel()
        deliveryTask = nil
        pendingDeliveries.removeAll()
    }

    private func resetNativeRemapping() {
        // No WindowServer query is needed when this service has no synthetic
        // keys to release (including unit tests and ordinary startup).
        let flags = nativeRemapper.hasSyntheticKeysDown ? readPhysicalFlags() : []
        nativeRemapper.reset(restoring: flags).forEach(postSyntheticKey)
    }

    private static func unicodeCharacter(from event: CGEvent) -> Character? {
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: buffer.count, actualStringLength: &length, unicodeString: &buffer)
        guard length > 0 else { return nil }
        let string = String(utf16CodeUnits: buffer, count: length)
        return string.first
    }

    private func postSyntheticKey(_ input: KeyboardInput) {
        guard let event = CGEvent(
            keyboardEventSource: nil,
            virtualKey: input.keyCode,
            keyDown: input.type != .keyUp
        ) else { return }
        switch input.type {
        case .keyDown: event.type = .keyDown
        case .keyUp: event.type = .keyUp
        case .flagsChanged: event.type = .flagsChanged
        }
        event.flags = input.flags
        event.setIntegerValueField(.keyboardEventAutorepeat, value: input.isRepeat ? 1 : 0)
        event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        event.post(tap: .cgSessionEventTap)
    }
}

private func appSwitcherEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let service = Unmanaged<EventTapService>.fromOpaque(userInfo).takeUnretainedValue()
    return MainActor.assumeIsolated {
        service.handle(type: type, event: event)
    }
}
