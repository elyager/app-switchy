@preconcurrency import CoreGraphics

@MainActor
protocol EventTapServiceDelegate: AnyObject {
    func eventTapDidTriggerCycle(_ direction: CycleDirection)
    func eventTapDidRequestCommit()
    func eventTapDidRequestCancel()
    func eventTapHealthDidChange(_ healthy: Bool)
}

enum KeyboardInputType: Equatable {
    case keyDown
    case keyUp
    case flagsChanged
}

struct KeyboardInput {
    let type: KeyboardInputType
    let keyCode: CGKeyCode
    let flags: CGEventFlags
}

enum KeyboardGestureAction: Equatable {
    case pass
    case suppress
    case stopCycling
    case cycle(CycleDirection)
    case commit
    case cancel
}

struct KeyboardGestureInterpreter {
    var fallbackShortcut: FallbackShortcut = .commandTab
    private var activeGesture: FallbackShortcut?
    private var activeKeyIsDown = false
    private var shortcutModifierWasReleased = false

    init(fallbackShortcut: FallbackShortcut = .commandTab) {
        self.fallbackShortcut = fallbackShortcut
    }

    mutating func handle(_ input: KeyboardInput) -> KeyboardGestureAction {
        let relevantFlags = input.flags.intersection([
            .maskCommand,
            .maskAlternate,
            .maskControl,
            .maskShift
        ])

        if let activeGesture {
            if input.type == .flagsChanged,
               !relevantFlags.contains(activeGesture.eventFlags) {
                if activeKeyIsDown {
                    shortcutModifierWasReleased = true
                    return .stopCycling
                }
                clearActiveGesture()
                return .commit
            }

            if input.keyCode == 53, input.type == .keyDown {
                clearActiveGesture()
                return .cancel
            }

            if input.keyCode == activeGesture.keyCode, input.type == .keyDown {
                activeKeyIsDown = true
                return .cycle(relevantFlags.contains(.maskShift) ? .backward : .forward)
            }

            if input.keyCode == activeGesture.keyCode, input.type == .keyUp {
                activeKeyIsDown = false
                if shortcutModifierWasReleased {
                    clearActiveGesture()
                    return .commit
                }
                return .suppress
            }
            return .pass
        }

        guard input.type == .keyDown else { return .pass }

        if input.keyCode == fallbackShortcut.keyCode,
           relevantFlags.contains(fallbackShortcut.eventFlags) {
            activeGesture = fallbackShortcut
            activeKeyIsDown = true
            shortcutModifierWasReleased = false
            return .cycle(relevantFlags.contains(.maskShift) ? .backward : .forward)
        }

        return .pass
    }

    mutating func reset() {
        clearActiveGesture()
    }

    private mutating func clearActiveGesture() {
        activeGesture = nil
        activeKeyIsDown = false
        shortcutModifierWasReleased = false
    }
}

@MainActor
final class EventTapService {
    weak var delegate: EventTapServiceDelegate?
    var fallbackShortcut: FallbackShortcut = .commandTab {
        didSet { interpreter.fallbackShortcut = fallbackShortcut }
    }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var interpreter = KeyboardGestureInterpreter()
    private var repeatTask: Task<Void, Never>?
    private var repeatDirection = CycleDirection.forward
    private var nativeSwitcherCommandIsDown = false
    private let syntheticEventMarker: Int64 = 0x41535759

    var isHealthy: Bool {
        guard let tap else { return false }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    func start() {
        stop()

        let eventTypes: [CGEventType] = [
            .keyDown,
            .keyUp,
            .flagsChanged,
            .tapDisabledByTimeout,
            .tapDisabledByUserInput
        ]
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
            delegate?.eventTapHealthDidChange(false)
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
        CGEvent.tapEnable(tap: tap, enable: true)
        delegate?.eventTapHealthDidChange(isHealthy)
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        source = nil
        tap = nil
        stopRepeating()
        interpreter.reset()
        releaseNativeSwitcherCommandIfNeeded()
    }

    func cancelActiveGesture() {
        stopRepeating()
        interpreter.reset()
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            let healthy = isHealthy
            delegate?.eventTapHealthDidChange(healthy)
            return Unmanaged.passUnretained(event)
        }


        if event.getIntegerValueField(.eventSourceUserData) == syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }

        if handleNativeSwitcherRemap(type: type, event: event) {
            return nil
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
            flags: event.flags
        )

        switch interpreter.handle(input) {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .suppress:
            stopRepeating()
            return nil
        case .stopCycling:
            stopRepeating()
            return Unmanaged.passUnretained(event)
        case .cycle(let direction):
            beginRepeating(direction)
            return nil
        case .commit:
            stopRepeating()
            delegate?.eventTapDidRequestCommit()
            return inputType == .keyUp ? nil : Unmanaged.passUnretained(event)
        case .cancel:
            stopRepeating()
            delegate?.eventTapDidRequestCancel()
            return nil
        }
    }

    private func beginRepeating(_ direction: CycleDirection) {
        repeatDirection = direction
        guard repeatTask == nil else { return }

        delegate?.eventTapDidTriggerCycle(direction)
        repeatTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: HoldRepeatTiming.initialDelay)
                while !Task.isCancelled {
                    delegate?.eventTapDidTriggerCycle(repeatDirection)
                    try await Task.sleep(for: HoldRepeatTiming.interval)
                }
            } catch is CancellationError {
                // Releasing either shortcut key normally cancels repetition.
            } catch {
                // Task.sleep currently only throws on cancellation.
            }
        }
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil
    }

    private func handleNativeSwitcherRemap(type: CGEventType, event: CGEvent) -> Bool {
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])

        if type == .keyDown,
           keyCode == 48,
           flags.contains(.maskAlternate),
           !flags.contains(.maskCommand),
           !flags.contains(.maskControl) {
            if !nativeSwitcherCommandIsDown {
                postSyntheticKey(keyCode: 55, isDown: true, flags: .maskCommand)
                nativeSwitcherCommandIsDown = true
            }
            var tabFlags = CGEventFlags.maskCommand
            if flags.contains(.maskShift) {
                tabFlags.insert(.maskShift)
            }
            postSyntheticKey(keyCode: 48, isDown: true, flags: tabFlags)
            return true
        }

        if type == .keyUp, keyCode == 48, nativeSwitcherCommandIsDown {
            var tabFlags = CGEventFlags.maskCommand
            if flags.contains(.maskShift) {
                tabFlags.insert(.maskShift)
            }
            postSyntheticKey(keyCode: 48, isDown: false, flags: tabFlags)
            return true
        }

        if type == .flagsChanged,
           nativeSwitcherCommandIsDown,
           !flags.contains(.maskAlternate) {
            releaseNativeSwitcherCommandIfNeeded()
            return false
        }

        return false
    }

    private func releaseNativeSwitcherCommandIfNeeded() {
        guard nativeSwitcherCommandIsDown else { return }
        nativeSwitcherCommandIsDown = false
        postSyntheticKey(keyCode: 55, isDown: false, flags: [])
    }

    private func postSyntheticKey(keyCode: CGKeyCode, isDown: Bool, flags: CGEventFlags) {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: isDown) else {
            return
        }
        event.flags = flags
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
