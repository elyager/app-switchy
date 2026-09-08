import CoreGraphics

struct NativeShortcutResult: Equatable {
    var suppressOriginal = false
    var events: [KeyboardInput] = []
}

/// Pure event translation: every synthetic key-down has a matching release.
struct NativeShortcutRemapper {
    private var commandIsDown = false
    private var syntheticTabIsDown = false
    private var physicalTabIsDown = false
    private var drainingTab = false
    private var cancelledUntilOptionRelease = false
    private var escapeIsDown = false

    var hasSyntheticKeysDown: Bool { commandIsDown || syntheticTabIsDown }

    mutating func handle(_ input: KeyboardInput) -> NativeShortcutResult {
        let flags = input.shortcutFlags
        if escapeIsDown, input.keyCode == 53 {
            if input.type == .keyUp { escapeIsDown = false }
            return NativeShortcutResult(suppressOriginal: true)
        }

        if cancelledUntilOptionRelease {
            if input.keyCode == 48, input.type != .flagsChanged {
                physicalTabIsDown = input.type == .keyDown
                return NativeShortcutResult(suppressOriginal: true)
            }
            if input.type == .flagsChanged, !flags.contains(.maskAlternate) {
                cancelledUntilOptionRelease = false
                drainingTab = physicalTabIsDown
            }
            return NativeShortcutResult()
        }

        if drainingTab, input.keyCode == 48, input.type != .flagsChanged {
            if input.type == .keyUp {
                drainingTab = false
                physicalTabIsDown = false
            }
            return NativeShortcutResult(suppressOriginal: true)
        }

        guard commandIsDown else {
            guard !drainingTab, input.type == .keyDown, !input.isRepeat,
                  input.keyCode == 48,
                  flags.subtracting(.maskShift) == .maskAlternate else { return NativeShortcutResult() }
            commandIsDown = true
            physicalTabIsDown = true
            syntheticTabIsDown = true
            let mappedFlags = nativeFlags(input.flags)
            return NativeShortcutResult(suppressOriginal: true, events: [
                KeyboardInput(type: .flagsChanged, keyCode: 55, flags: mappedFlags),
                KeyboardInput(type: .keyDown, keyCode: 48, flags: mappedFlags)
            ])
        }

        if input.type == .keyDown, input.keyCode == 53 {
            escapeIsDown = true
            cancelledUntilOptionRelease = true
            let mappedFlags = nativeFlags(input.flags)
            let escape = [
                KeyboardInput(type: .keyDown, keyCode: 53, flags: mappedFlags),
                KeyboardInput(type: .keyUp, keyCode: 53, flags: mappedFlags)
            ]
            return NativeShortcutResult(
                suppressOriginal: true,
                events: escape + releaseSyntheticKeys(restoring: input.flags)
            )
        }

        if input.type == .flagsChanged {
            if !flags.contains(.maskAlternate) || !flags.intersection([.maskCommand, .maskControl]).isEmpty {
                drainingTab = physicalTabIsDown
                return NativeShortcutResult(events: releaseSyntheticKeys(restoring: input.flags))
            }
            return NativeShortcutResult(suppressOriginal: true, events: [
                KeyboardInput(type: .flagsChanged, keyCode: input.keyCode, flags: nativeFlags(input.flags))
            ])
        }

        if input.keyCode == 48 {
            physicalTabIsDown = input.type == .keyDown
            syntheticTabIsDown = physicalTabIsDown
            return NativeShortcutResult(suppressOriginal: true, events: [
                KeyboardInput(type: input.type, keyCode: 48, flags: nativeFlags(input.flags), isRepeat: input.isRepeat)
            ])
        }
        return NativeShortcutResult()
    }

    mutating func reset(restoring physicalFlags: CGEventFlags) -> [KeyboardInput] {
        let releases = releaseSyntheticKeys(restoring: physicalFlags)
        physicalTabIsDown = false
        drainingTab = false
        cancelledUntilOptionRelease = false
        escapeIsDown = false
        return releases
    }

    private func nativeFlags(_ flags: CGEventFlags) -> CGEventFlags {
        flags.subtracting(.maskAlternate).union(.maskCommand)
    }

    private mutating func releaseSyntheticKeys(restoring physicalFlags: CGEventFlags) -> [KeyboardInput] {
        var events: [KeyboardInput] = []
        if syntheticTabIsDown {
            events.append(KeyboardInput(type: .keyUp, keyCode: 48, flags: nativeFlags(physicalFlags)))
        }
        if commandIsDown {
            events.append(KeyboardInput(type: .flagsChanged, keyCode: 55, flags: physicalFlags))
        }
        syntheticTabIsDown = false
        commandIsDown = false
        return events
    }
}
