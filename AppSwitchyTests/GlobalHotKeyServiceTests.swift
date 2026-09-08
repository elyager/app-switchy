import Carbon.HIToolbox
import CoreGraphics
import XCTest
@testable import AppSwitchy

@MainActor
final class GlobalHotKeyServiceTests: XCTestCase {
    func testHandlerFailureLeavesNoActiveShortcut() {
        let registrar = RegistrarSpy()
        registrar.handlerStatus = OSStatus(paramErr)
        let service = GlobalHotKeyService(registrar: registrar, keyIsPressed: { _ in false })
        let delegate = HotKeyDelegateSpy()
        service.delegate = delegate
        XCTAssertNotNil(service.register(.controlTab))
        XCTAssertEqual(registrar.attemptedIDs, [])
        XCTAssertFalse(registrar.handlerInstalled)
        XCTAssertEqual(registrar.cleanupCount, 2)
        service.pressed(.forward)
        XCTAssertTrue(delegate.directions.isEmpty)
    }

    func testForwardRegistrationFailureRollsBackHandler() {
        let registrar = RegistrarSpy()
        registrar.failingID = 1
        let service = GlobalHotKeyService(registrar: registrar, keyIsPressed: { _ in false })
        XCTAssertNotNil(service.register(.commandTab))
        XCTAssertEqual(registrar.attemptedIDs, [1])
        XCTAssertTrue(registrar.registeredIDs.isEmpty)
        XCTAssertFalse(registrar.handlerInstalled)
    }

    func testReverseRegistrationFailureRollsBackForwardShortcut() {
        let registrar = RegistrarSpy()
        registrar.failingID = 2
        let service = GlobalHotKeyService(registrar: registrar, keyIsPressed: { _ in false })
        XCTAssertNotNil(service.register(.controlSpace))
        XCTAssertEqual(registrar.attemptedIDs, [1, 2])
        XCTAssertTrue(registrar.registeredIDs.isEmpty)
        XCTAssertFalse(registrar.handlerInstalled)
    }

    func testBothDirectionsRegisterWithConfiguredKeyAndShiftModifier() {
        let registrar = RegistrarSpy()
        let service = GlobalHotKeyService(registrar: registrar, keyIsPressed: { _ in false })
        XCTAssertNil(service.register(.controlSpace))
        XCTAssertEqual(registrar.registeredIDs, [1, 2])
        XCTAssertEqual(registrar.keyCodes, [49, 49])
        XCTAssertEqual(registrar.modifiers, [UInt32(controlKey), UInt32(controlKey | shiftKey)])
        service.unregister()
        XCTAssertTrue(registrar.registeredIDs.isEmpty)
        XCTAssertFalse(registrar.handlerInstalled)
    }

    func testCancellationDrainsTheHeldChordWithoutCommitting() async throws {
        let registrar = RegistrarSpy()
        var held: Set<CGKeyCode> = [48, 55]
        let service = GlobalHotKeyService(registrar: registrar, keyIsPressed: { held.contains($0) })
        let delegate = HotKeyDelegateSpy()
        service.delegate = delegate
        XCTAssertNil(service.register(.commandTab))
        service.pressed(.forward)
        service.cancelActiveGesture()
        service.pressed(.backward)
        held.remove(48)
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(delegate.directions, [.forward])
        XCTAssertEqual(delegate.commits, 0)
        held.remove(55)
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(delegate.commits, 0)
        held = [48, 55]
        service.pressed(.backward)
        XCTAssertEqual(delegate.directions, [.forward, .backward])
        service.unregister()
    }

    func testCommitWaitsForBothKeysInEitherReleaseOrder() async throws {
        for firstReleased: CGKeyCode in [48, 55] {
            let registrar = RegistrarSpy()
            var held: Set<CGKeyCode> = [48, 55]
            let service = GlobalHotKeyService(registrar: registrar, keyIsPressed: { held.contains($0) })
            let delegate = HotKeyDelegateSpy()
            service.delegate = delegate
            XCTAssertNil(service.register(.commandTab))
            service.pressed(.forward)
            held.remove(firstReleased)
            service.released()
            try await Task.sleep(for: .milliseconds(40))
            XCTAssertEqual(delegate.commits, 0)
            held.removeAll()
            try await Task.sleep(for: .milliseconds(40))
            XCTAssertEqual(delegate.commits, 1)
            service.unregister()
        }
    }

    func testUnregisterCancelsPendingReleaseWithoutCommit() async throws {
        let registrar = RegistrarSpy()
        var held: Set<CGKeyCode> = [55]
        let service = GlobalHotKeyService(registrar: registrar, keyIsPressed: { held.contains($0) })
        let delegate = HotKeyDelegateSpy()
        service.delegate = delegate
        XCTAssertNil(service.register(.commandTab))
        service.pressed(.forward)
        service.released()
        service.unregister()
        held.removeAll()
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(delegate.commits, 0)
    }
}

@MainActor
private final class RegistrarSpy: GlobalHotKeyRegistering {
    var handlerStatus = noErr
    var failingID: UInt32?
    var handlerInstalled = false
    var registeredIDs: [UInt32] = []
    var attemptedIDs: [UInt32] = []
    var keyCodes: [CGKeyCode] = []
    var modifiers: [UInt32] = []
    var cleanupCount = 0

    func installHandler(userData: UnsafeMutableRawPointer) -> OSStatus {
        handlerInstalled = handlerStatus == noErr
        return handlerStatus
    }

    func register(keyCode: CGKeyCode, modifiers: UInt32, id: UInt32) -> OSStatus {
        attemptedIDs.append(id)
        keyCodes.append(keyCode)
        self.modifiers.append(modifiers)
        if failingID == id { return OSStatus(paramErr) }
        registeredIDs.append(id)
        return noErr
    }

    func unregisterAll() {
        cleanupCount += 1
        handlerInstalled = false
        registeredIDs.removeAll()
    }
}

@MainActor
private final class HotKeyDelegateSpy: GlobalHotKeyServiceDelegate {
    var directions: [CycleDirection] = []
    var commits = 0
    func globalHotKeyWasPressed(_ direction: CycleDirection) { directions.append(direction) }
    func globalHotKeyWasReleased() { commits += 1 }
}
