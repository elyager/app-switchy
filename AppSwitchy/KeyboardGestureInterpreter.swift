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
    let character: Character?

    init(
        type: KeyboardInputType,
        keyCode: CGKeyCode,
        flags: CGEventFlags,
        isRepeat: Bool = false,
        character: Character? = nil
    ) {
        self.type = type
        self.keyCode = keyCode
        self.flags = flags
        self.isRepeat = isRepeat
        self.character = character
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
    case filterCharacter(Character)
    case filterBackspace
    case submenuDown
    case submenuUp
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

            if shortcutMatches {
                switch input.keyCode {
                case 123: // Left arrow
                    guard !isDraining else { return .suppress }
                    return input.type == .keyDown ? .cycle(.backward) : .suppress
                case 124: // Right arrow
                    guard !isDraining else { return .suppress }
                    return input.type == .keyDown ? .cycle(.forward) : .suppress
                case 125: // Down arrow
                    guard !isDraining else { return .suppress }
                    return input.type == .keyDown ? .submenuDown : .suppress
                case 126: // Up arrow
                    guard !isDraining else { return .suppress }
                    return input.type == .keyDown ? .submenuUp : .suppress
                case 51: // Backspace
                    guard !isDraining else { return .suppress }
                    return input.type == .keyDown ? .filterBackspace : .suppress
                default:
                    if let char = Self.filterCharacter(for: input) {
                        guard !isDraining else { return .suppress }
                        return input.type == .keyDown ? .filterCharacter(char) : .suppress
                    }
                }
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

    private static func filterCharacter(for input: KeyboardInput) -> Character? {
        if let provided = input.character, provided.isLetter {
            return Character(provided.lowercased())
        }
        return ansiLetterMap[input.keyCode]
    }

    private static let ansiLetterMap: [CGKeyCode: Character] = [
        0: "a", 11: "b", 8: "c", 2: "d", 14: "e", 3: "f", 5: "g", 4: "h",
        34: "i", 38: "j", 40: "k", 37: "l", 46: "m", 45: "n", 31: "o", 35: "p",
        12: "q", 15: "r", 1: "s", 17: "t", 32: "u", 9: "v", 13: "w", 7: "x",
        16: "y", 6: "z"
    ]
}
