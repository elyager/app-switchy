import CoreGraphics
import XCTest
@testable import AppSwitchy

final class KeyboardGestureInterpreterTests: XCTestCase {
    func testCommandTabCyclesAndSuppressesTabKeyUp() {
        var interpreter = KeyboardGestureInterpreter()
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskCommand)), .cycle(.forward))
        XCTAssertEqual(interpreter.handle(input(.keyUp, keyCode: 48, flags: .maskCommand)), .suppress)
    }

    func testShiftCommandTabCyclesBackwardAndRepeats() {
        var interpreter = KeyboardGestureInterpreter()
        let flags: CGEventFlags = [.maskCommand, .maskShift]
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 48, flags: flags)), .cycle(.backward))
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 48, flags: flags)), .cycle(.backward))
    }

    func testCommandReleaseCommitsAndUnrelatedEventsPass() {
        var interpreter = KeyboardGestureInterpreter()
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 0, flags: [])), .pass)
        _ = interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskCommand))
        _ = interpreter.handle(input(.keyUp, keyCode: 48, flags: .maskCommand))
        XCTAssertEqual(interpreter.handle(input(.flagsChanged, keyCode: 55, flags: [])), .commit)
    }

    func testEscapeCancelsActiveGesture() {
        var interpreter = KeyboardGestureInterpreter()
        _ = interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskCommand))
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 53, flags: .maskCommand)), .cancel)
    }

    func testOptionTabPassesToNativeRemappingLayer() {
        var interpreter = KeyboardGestureInterpreter()
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskAlternate)), .pass)
    }

    func testConfiguredFallbackUsesItsModifierAndSupportsReverse() {
        var interpreter = KeyboardGestureInterpreter(fallbackShortcut: .controlSpace)
        XCTAssertEqual(
            interpreter.handle(input(.keyDown, keyCode: 49, flags: [.maskControl, .maskShift])),
            .cycle(.backward)
        )
        XCTAssertEqual(interpreter.handle(input(.flagsChanged, keyCode: 59, flags: [])), .stopCycling)
        XCTAssertEqual(interpreter.handle(input(.keyUp, keyCode: 49, flags: [])), .commit)
    }

    func testFallbackCommitsOnlyAfterTabAndModifierAreReleased() {
        var interpreter = KeyboardGestureInterpreter(fallbackShortcut: .commandTab)
        XCTAssertEqual(
            interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskCommand)),
            .cycle(.forward)
        )
        XCTAssertEqual(
            interpreter.handle(input(.keyUp, keyCode: 48, flags: .maskCommand)),
            .suppress
        )
        XCTAssertEqual(interpreter.handle(input(.flagsChanged, keyCode: 55, flags: [])), .commit)
    }

    func testAdditionalShortcutModifiersPassThrough() {
        for flags: CGEventFlags in [[.maskCommand, .maskControl], [.maskCommand, .maskAlternate]] {
            var interpreter = KeyboardGestureInterpreter()
            XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 48, flags: flags)), .pass)
        }
    }

    func testAutorepeatDoesNotRestartAfterModifierRelease() {
        var interpreter = KeyboardGestureInterpreter()
        _ = interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskCommand))
        XCTAssertEqual(interpreter.handle(input(.flagsChanged, keyCode: 55, flags: [])), .stopCycling)
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 48, flags: [])), .suppress)
        XCTAssertEqual(interpreter.handle(input(.keyUp, keyCode: 48, flags: [])), .commit)
    }

    func testRepressedModifierMustBeReleasedBeforeCommit() {
        var interpreter = KeyboardGestureInterpreter()
        _ = interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskCommand))
        _ = interpreter.handle(input(.flagsChanged, keyCode: 55, flags: []))
        _ = interpreter.handle(input(.flagsChanged, keyCode: 55, flags: .maskCommand))
        XCTAssertEqual(interpreter.handle(input(.keyUp, keyCode: 48, flags: .maskCommand)), .suppress)
        XCTAssertEqual(interpreter.handle(input(.flagsChanged, keyCode: 55, flags: [])), .commit)
    }

    func testEscapeDrainsHeldShortcutBeforeAnotherGesture() {
        var interpreter = KeyboardGestureInterpreter()
        _ = interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskCommand))
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 53, flags: .maskCommand)), .cancel)
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskCommand)), .suppress)
        XCTAssertEqual(interpreter.handle(input(.keyUp, keyCode: 48, flags: .maskCommand)), .suppress)
        XCTAssertEqual(interpreter.handle(input(.flagsChanged, keyCode: 55, flags: [])), .pass)
        XCTAssertEqual(interpreter.handle(input(.keyDown, keyCode: 48, flags: .maskCommand)), .cycle(.forward))
    }

    private func input(
        _ type: KeyboardInputType,
        keyCode: CGKeyCode,
        flags: CGEventFlags
    ) -> KeyboardInput {
        KeyboardInput(type: type, keyCode: keyCode, flags: flags)
    }
}
