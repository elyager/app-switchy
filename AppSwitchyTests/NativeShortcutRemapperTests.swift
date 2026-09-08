import CoreGraphics
import XCTest
@testable import AppSwitchy

final class NativeShortcutRemapperTests: XCTestCase {
    func testOptionReleaseBeforeTabBalancesAndDrainsTab() {
        var remapper = NativeShortcutRemapper()
        let opening = remapper.handle(input(.keyDown, 48, .maskAlternate))
        XCTAssertTrue(opening.suppressOriginal)
        XCTAssertEqual(opening.events.map(\.keyCode), [55, 48])
        XCTAssertEqual(opening.events.map(\.flags), [.maskCommand, .maskCommand])
        let release = remapper.handle(input(.flagsChanged, 58, []))
        XCTAssertEqual(release.events, [input(.keyUp, 48, .maskCommand), input(.flagsChanged, 55, [])])
        XCTAssertTrue(remapper.handle(input(.keyDown, 48, [])).suppressOriginal)
        let tabUp = remapper.handle(input(.keyUp, 48, []))
        XCTAssertTrue(tabUp.suppressOriginal)
        XCTAssertTrue(tabUp.events.isEmpty)
        XCTAssertTrue(remapper.reset(restoring: []).isEmpty)
    }

    func testTabReleaseBeforeOptionProducesOnlyOneTabRelease() {
        var remapper = NativeShortcutRemapper()
        _ = remapper.handle(input(.keyDown, 48, .maskAlternate))
        XCTAssertEqual(remapper.handle(input(.keyUp, 48, .maskAlternate)).events, [input(.keyUp, 48, .maskCommand)])
        XCTAssertEqual(remapper.handle(input(.flagsChanged, 58, [])).events, [input(.flagsChanged, 55, [])])
    }

    func testShiftChangesAndRepeatsKeepMappedModifierFlags() {
        var remapper = NativeShortcutRemapper()
        _ = remapper.handle(input(.keyDown, 48, .maskAlternate))
        let shift = remapper.handle(input(.flagsChanged, 56, [.maskAlternate, .maskShift]))
        XCTAssertTrue(shift.suppressOriginal)
        XCTAssertEqual(shift.events, [input(.flagsChanged, 56, [.maskCommand, .maskShift])])
        let repeated = remapper.handle(KeyboardInput(type: .keyDown, keyCode: 48, flags: [.maskAlternate, .maskShift], isRepeat: true))
        XCTAssertEqual(repeated.events.first?.flags, [.maskCommand, .maskShift])
        XCTAssertEqual(repeated.events.first?.isRepeat, true)
    }

    func testEscapeCancelsWithoutReopeningUntilOptionRelease() {
        var remapper = NativeShortcutRemapper()
        _ = remapper.handle(input(.keyDown, 48, .maskAlternate))
        let cancel = remapper.handle(input(.keyDown, 53, .maskAlternate))
        XCTAssertTrue(cancel.suppressOriginal)
        XCTAssertEqual(cancel.events.map(\.keyCode), [53, 53, 48, 55])
        XCTAssertTrue(remapper.handle(input(.keyUp, 53, .maskAlternate)).suppressOriginal)
        XCTAssertTrue(remapper.handle(input(.keyDown, 48, .maskAlternate)).events.isEmpty)
        XCTAssertTrue(remapper.handle(input(.keyUp, 48, .maskAlternate)).suppressOriginal)
        _ = remapper.handle(input(.flagsChanged, 58, []))
        XCTAssertEqual(remapper.handle(input(.keyDown, 48, .maskAlternate)).events.count, 2)
    }

    func testResetRestoresPhysicalModifiersAndIsIdempotent() {
        var remapper = NativeShortcutRemapper()
        _ = remapper.handle(input(.keyDown, 48, .maskAlternate))
        let physicalFlags: CGEventFlags = [.maskCommand, .maskShift]
        XCTAssertEqual(remapper.reset(restoring: physicalFlags).last, input(.flagsChanged, 55, physicalFlags))
        XCTAssertTrue(remapper.reset(restoring: physicalFlags).isEmpty)
    }

    func testExtraModifiersAndOrphanAutorepeatPass() {
        var remapper = NativeShortcutRemapper()
        XCTAssertFalse(remapper.handle(input(.keyDown, 48, [.maskAlternate, .maskControl])).suppressOriginal)
        XCTAssertFalse(remapper.handle(KeyboardInput(type: .keyDown, keyCode: 48, flags: .maskAlternate, isRepeat: true)).suppressOriginal)
    }

    private func input(_ type: KeyboardInputType, _ keyCode: CGKeyCode, _ flags: CGEventFlags) -> KeyboardInput {
        KeyboardInput(type: type, keyCode: keyCode, flags: flags)
    }
}
