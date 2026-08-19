import Carbon.HIToolbox
@preconcurrency import CoreGraphics

@MainActor
protocol GlobalHotKeyServiceDelegate: AnyObject {
    func globalHotKeyWasPressed(_ direction: CycleDirection)
    func globalHotKeyWasReleased()
}

@MainActor
final class GlobalHotKeyService {
    weak var delegate: GlobalHotKeyServiceDelegate?

    private var hotKeys: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private var repeatTask: Task<Void, Never>?
    private var releaseTask: Task<Void, Never>?
    private var registeredShortcut: FallbackShortcut?
    private let signature: OSType = 0x41535759 // ASWY

    func register(_ shortcut: FallbackShortcut) {
        unregister()
        registeredShortcut = shortcut

        var eventTypes = [
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            ),
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyReleased)
            )
        ]
        let userData = Unmanaged.passUnretained(self).toOpaque()
        _ = eventTypes.withUnsafeMutableBufferPointer { eventTypes in
            InstallEventHandler(
                GetApplicationEventTarget(),
                appSwitcherHotKeyCallback,
                eventTypes.count,
                eventTypes.baseAddress,
                userData,
                &eventHandler
            )
        }

        let modifiers: UInt32
        switch shortcut {
        case .commandTab:
            modifiers = UInt32(cmdKey)
        case .controlTab, .controlSpace:
            modifiers = UInt32(controlKey)
        }

        let registrations: [(id: UInt32, modifiers: UInt32)] = [
            (1, modifiers),
            (2, modifiers | UInt32(shiftKey))
        ]
        for registration in registrations {
            var hotKey: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: signature, id: registration.id)
            let status = RegisterEventHotKey(
                UInt32(shortcut.keyCode),
                registration.modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKey
            )
            if status == noErr, let hotKey {
                hotKeys.append(hotKey)
            }
        }
    }

    func unregister() {
        stopRepeating()
        releaseTask?.cancel()
        releaseTask = nil
        registeredShortcut = nil
        for hotKey in hotKeys {
            UnregisterEventHotKey(hotKey)
        }
        hotKeys.removeAll()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }

    func cancelActiveGesture() {
        stopRepeating()
        releaseTask?.cancel()
        releaseTask = nil
    }

    fileprivate func pressed(_ direction: CycleDirection) {
        guard repeatTask == nil else { return }
        delegate?.globalHotKeyWasPressed(direction)

        repeatTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: HoldRepeatTiming.initialDelay)
                while !Task.isCancelled {
                    delegate?.globalHotKeyWasPressed(direction)
                    try await Task.sleep(for: HoldRepeatTiming.interval)
                }
            } catch is CancellationError {
                // Releasing the shortcut normally cancels the repeat task.
            } catch {
                // Task.sleep currently only throws on cancellation.
            }
        }
    }

    fileprivate func released() {
        stopRepeating()
        waitForFullRelease()
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil
    }

    private func waitForFullRelease() {
        releaseTask?.cancel()
        guard let registeredShortcut else {
            delegate?.globalHotKeyWasReleased()
            return
        }

        releaseTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                while shortcutPartIsPressed(registeredShortcut) {
                    try await Task.sleep(for: .milliseconds(20))
                }
                guard !Task.isCancelled else { return }
                releaseTask = nil
                delegate?.globalHotKeyWasReleased()
            } catch is CancellationError {
                // Unregistering the hotkey cancels release tracking.
            } catch {
                // Task.sleep currently only throws on cancellation.
            }
        }
    }

    private func shortcutPartIsPressed(_ shortcut: FallbackShortcut) -> Bool {
        let sourceState = CGEventSourceStateID.combinedSessionState
        if CGEventSource.keyState(sourceState, key: shortcut.keyCode) {
            return true
        }

        let modifierKeyCodes: [CGKeyCode]
        switch shortcut {
        case .commandTab:
            modifierKeyCodes = [54, 55]
        case .controlTab, .controlSpace:
            modifierKeyCodes = [59, 62]
        }
        return modifierKeyCodes.contains {
            CGEventSource.keyState(sourceState, key: $0)
        }
    }
}

private func appSwitcherHotKeyCallback(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    let service = Unmanaged<GlobalHotKeyService>.fromOpaque(userData).takeUnretainedValue()
    let eventKind = GetEventKind(event)
    let direction = eventKind == UInt32(kEventHotKeyPressed)
        ? hotKeyDirection(from: event)
        : nil
    MainActor.assumeIsolated {
        switch eventKind {
        case UInt32(kEventHotKeyPressed):
            service.pressed(direction ?? .forward)
        case UInt32(kEventHotKeyReleased):
            service.released()
        default:
            break
        }
    }
    return noErr
}

private func hotKeyDirection(from event: EventRef) -> CycleDirection {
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
    return status == noErr && hotKeyID.id == 2 ? .backward : .forward
}
