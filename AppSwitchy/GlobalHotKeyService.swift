import Carbon.HIToolbox
@preconcurrency import CoreGraphics

@MainActor
protocol GlobalHotKeyServiceDelegate: AnyObject {
    func globalHotKeyWasPressed(_ direction: CycleDirection)
    func globalHotKeyWasReleased()
}

private let appSwitcherHotKeySignature: OSType = 0x41535759 // ASWY

@MainActor
protocol GlobalHotKeyRegistering: AnyObject {
    func installHandler(userData: UnsafeMutableRawPointer) -> OSStatus
    func register(keyCode: CGKeyCode, modifiers: UInt32, id: UInt32) -> OSStatus
    func unregisterAll()
}

/// Owns Carbon handles so registration rollback can be tested without global input.
@MainActor
final class CarbonHotKeyRegistrar: GlobalHotKeyRegistering {
    private var hotKeys: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?

    func installHandler(userData: UnsafeMutableRawPointer) -> OSStatus {
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let status = eventTypes.withUnsafeMutableBufferPointer { eventTypes in
            InstallEventHandler(
                GetApplicationEventTarget(), appSwitcherHotKeyCallback,
                eventTypes.count, eventTypes.baseAddress, userData, &eventHandler
            )
        }
        return status == noErr && eventHandler == nil ? OSStatus(paramErr) : status
    }

    func register(keyCode: CGKeyCode, modifiers: UInt32, id: UInt32) -> OSStatus {
        var hotKey: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode), modifiers,
            EventHotKeyID(signature: appSwitcherHotKeySignature, id: id),
            GetApplicationEventTarget(), 0, &hotKey
        )
        if let hotKey { hotKeys.append(hotKey) }
        return status == noErr && hotKey == nil ? OSStatus(paramErr) : status
    }

    func unregisterAll() {
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        hotKeys.removeAll()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }
}

@MainActor
final class GlobalHotKeyService {
    weak var delegate: GlobalHotKeyServiceDelegate?

    private let registrar: any GlobalHotKeyRegistering
    private let keyIsPressed: (CGKeyCode) -> Bool
    private let repeatScheduler: ShortcutRepeatScheduler
    private var releaseTask: Task<Void, Never>?
    private var registeredShortcut: FallbackShortcut?
    private var gestureIsActive = false
    private var isDraining = false

    init(
        registrar: any GlobalHotKeyRegistering = CarbonHotKeyRegistrar(),
        keyIsPressed: @escaping (CGKeyCode) -> Bool = { CGEventSource.keyState(.combinedSessionState, key: $0) },
        repeatTiming: @escaping () -> (initialDelay: Duration, interval: Duration) = {
            (HoldRepeatTiming.initialDelay, HoldRepeatTiming.interval)
        }
    ) {
        self.registrar = registrar
        self.keyIsPressed = keyIsPressed
        self.repeatScheduler = ShortcutRepeatScheduler(timing: repeatTiming)
    }

    /// Registration is atomic: either both directions work or neither remains installed.
    @discardableResult
    func register(_ shortcut: FallbackShortcut) -> String? {
        unregister()
        let handlerStatus = registrar.installHandler(userData: Unmanaged.passUnretained(self).toOpaque())
        guard handlerStatus == noErr else {
            unregister()
            return "Could not start keyboard shortcuts (macOS error \(handlerStatus)). Retry the keyboard shortcut."
        }

        let modifiers: UInt32
        switch shortcut {
        case .commandTab: modifiers = UInt32(cmdKey)
        case .controlTab, .controlSpace: modifiers = UInt32(controlKey)
        }
        for (id, flags) in [(UInt32(1), modifiers), (UInt32(2), modifiers | UInt32(shiftKey))] {
            let status = registrar.register(keyCode: shortcut.keyCode, modifiers: flags, id: id)
            guard status == noErr else {
                unregister()
                return "Could not register \(shortcut.title) (macOS error \(status)). Choose another shortcut or close the app using it."
            }
        }
        registeredShortcut = shortcut
        return nil
    }

    func unregister() {
        repeatScheduler.stop()
        releaseTask?.cancel()
        releaseTask = nil
        gestureIsActive = false
        isDraining = false
        registeredShortcut = nil
        registrar.unregisterAll()
    }

    func cancelActiveGesture() {
        repeatScheduler.stop()
        guard gestureIsActive else { return }
        isDraining = true
        waitForFullRelease()
    }

    func pressed(_ direction: CycleDirection) {
        guard let shortcut = registeredShortcut, !isDraining else { return }
        releaseTask?.cancel()
        releaseTask = nil
        gestureIsActive = true
        repeatScheduler.start(
            direction,
            shouldContinue: { [weak self] in
                self?.keyIsPressed(shortcut.keyCode) ?? false
            },
            perform: { [weak self] direction in
                self?.delegate?.globalHotKeyWasPressed(direction)
            }
        )
    }

    func released() {
        repeatScheduler.stop()
        guard gestureIsActive else { return }
        waitForFullRelease()
    }

    private func waitForFullRelease() {
        releaseTask?.cancel()
        guard let registeredShortcut else { return }
        releaseTask = Task { @MainActor [weak self] in
            do {
                while self?.shortcutPartIsPressed(registeredShortcut) == true {
                    try await Task.sleep(for: .milliseconds(20))
                }
                guard !Task.isCancelled, let self else { return }
                let shouldCommit = gestureIsActive && !isDraining
                releaseTask = nil
                gestureIsActive = false
                isDraining = false
                if shouldCommit { delegate?.globalHotKeyWasReleased() }
            } catch {
                // Backend changes and a fresh press cancel release tracking.
            }
        }
    }

    private func shortcutPartIsPressed(_ shortcut: FallbackShortcut) -> Bool {
        if keyIsPressed(shortcut.keyCode) { return true }
        let modifierKeyCodes: [CGKeyCode]
        switch shortcut {
        case .commandTab: modifierKeyCodes = [54, 55]
        case .controlTab, .controlSpace: modifierKeyCodes = [59, 62]
        }
        return modifierKeyCodes.contains(where: keyIsPressed)
    }
}

private func appSwitcherHotKeyCallback(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData, let direction = hotKeyDirection(from: event) else {
        return OSStatus(eventNotHandledErr)
    }
    let service = Unmanaged<GlobalHotKeyService>.fromOpaque(userData).takeUnretainedValue()
    let eventKind = GetEventKind(event)
    return MainActor.assumeIsolated {
        switch eventKind {
        case UInt32(kEventHotKeyPressed): service.pressed(direction)
        case UInt32(kEventHotKeyReleased): service.released()
        default: return OSStatus(eventNotHandledErr)
        }
        return noErr
    }
}

private func hotKeyDirection(from event: EventRef) -> CycleDirection? {
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    guard status == noErr, hotKeyID.signature == appSwitcherHotKeySignature else { return nil }
    switch hotKeyID.id {
    case 1: return .forward
    case 2: return .backward
    default: return nil
    }
}
