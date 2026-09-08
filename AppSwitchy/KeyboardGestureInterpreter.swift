import CoreGraphics

enum KeyboardInputType: Equatable {
    case keyDown
    case keyUp
    case flagsChanged
}

struct KeyboardInput: Equatable {
    let type: KeyboardInputType
    let keyCode: CGKeyCode
    let flags: CGEventFlags
    let isRepeat: Bool

    init(type: KeyboardInputType, keyCode: CGKeyCode, flags: CGEventFlags, isRepeat: Bool = false) {
        self.type = type
        self.keyCode = keyCode
        self.flags = flags
        self.isRepeat = isRepeat
    }

    var shortcutFlags: CGEventFlags {
        flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
    }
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
    private(set) var gestureID: UInt64 = 0
    private var activeGesture: FallbackShortcut?
    private var activeKeyIsDown = false
    private var isDraining = false
    private var escapeIsDown = false

    init(fallbackShortcut: FallbackShortcut = .commandTab) {
        self.fallbackShortcut = fallbackShortcut
    }

    mutating func handle(_ input: KeyboardInput) -> KeyboardGestureAction {
        let flags = input.shortcutFlags
        if escapeIsDown, input.keyCode == 53 {
            if input.type == .keyUp { escapeIsDown = false }
            return .suppress
        }

        if let activeGesture {
            let modifierIsDown = flags.contains(activeGesture.eventFlags)
            let shortcutMatches = flags.subtracting(.maskShift) == activeGesture.eventFlags

            if input.type == .flagsChanged {
                if !modifierIsDown, !activeKeyIsDown {
                    let action: KeyboardGestureAction = isDraining ? .pass : .commit
                    clearActiveGesture()
                    return action
                }
                if activeKeyIsDown {
                    guard !isDraining, shortcutMatches else { return .stopCycling }
                    return .cycle(flags.contains(.maskShift) ? .backward : .forward)
                }
                return .pass
            }

            if input.keyCode == 53, input.type == .keyDown, !isDraining {
                isDraining = true
                escapeIsDown = true
                return .cancel
            }

            if input.keyCode == activeGesture.keyCode, input.type == .keyDown {
                activeKeyIsDown = true
                guard !isDraining, shortcutMatches else { return .suppress }
                return .cycle(flags.contains(.maskShift) ? .backward : .forward)
            }

            if input.keyCode == activeGesture.keyCode, input.type == .keyUp {
                activeKeyIsDown = false
                if !modifierIsDown {
                    let action: KeyboardGestureAction = isDraining ? .suppress : .commit
                    clearActiveGesture()
                    return action
                }
                return .suppress
            }
            return .pass
        }

        guard input.type == .keyDown, !input.isRepeat,
              input.keyCode == fallbackShortcut.keyCode,
              flags.subtracting(.maskShift) == fallbackShortcut.eventFlags else { return .pass }

        activeGesture = fallbackShortcut
        gestureID &+= 1
        activeKeyIsDown = true
        isDraining = false
        return .cycle(flags.contains(.maskShift) ? .backward : .forward)
    }

    /// Cancellation consumes the rest of this physical chord, including autorepeat.
    mutating func cancelActiveGesture() {
        if activeGesture != nil { isDraining = true }
    }

    mutating func reset() {
        clearActiveGesture()
        escapeIsDown = false
    }

    private mutating func clearActiveGesture() {
        activeGesture = nil
        activeKeyIsDown = false
        isDraining = false
    }
}
