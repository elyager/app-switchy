import CoreGraphics
import XCTest
@testable import AppSwitchy

@MainActor
final class EventTapServiceTests: XCTestCase {
    func testFastCompleteGesturesAreDeliveredInOrderAfterCallbackReturns() async throws {
        let service = EventTapService(readPhysicalFlags: { [] })
        let delegate = DelegateSpy()
        service.delegate = delegate
        for _ in 0..<2 {
            send(.keyDown, 48, .maskCommand, to: service)
            send(.keyUp, 48, .maskCommand, to: service)
            send(.flagsChanged, 55, [], to: service)
        }
        XCTAssertTrue(delegate.events.isEmpty)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(delegate.events, ["cycle", "commit", "cycle", "commit"])
        service.stop()
    }

    func testExplicitCancellationDropsQueuedCyclesAndDrainsRelease() async throws {
        let service = EventTapService(readPhysicalFlags: { [] })
        let delegate = DelegateSpy()
        service.delegate = delegate
        send(.keyDown, 48, .maskCommand, to: service)
        service.cancelActiveGesture()
        send(.keyDown, 48, .maskCommand, to: service)
        send(.keyUp, 48, .maskCommand, to: service)
        send(.flagsChanged, 55, [], to: service)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertTrue(delegate.events.isEmpty)
        service.stop()
    }

    func testRecoveryCancellationDoesNotDiscardHealthNotification() async throws {
        let service = EventTapService(readPhysicalFlags: { [] })
        let delegate = DelegateSpy()
        delegate.onCancel = { service.cancelActiveGesture() }
        service.delegate = delegate
        send(.keyDown, 48, .maskCommand, to: service)
        send(.tapDisabledByTimeout, 0, [], to: service)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(delegate.events, ["cancel", "health:false"])
        service.stop()
    }

    func testQueuedEscapeCancellationPreservesTheNextPhysicalGesture() async throws {
        let service = EventTapService(readPhysicalFlags: { [] })
        let delegate = DelegateSpy()
        delegate.onCancel = { service.cancelActiveGesture() }
        service.delegate = delegate
        send(.keyDown, 48, .maskCommand, to: service)
        send(.keyDown, 53, .maskCommand, to: service)
        send(.keyUp, 53, .maskCommand, to: service)
        send(.keyUp, 48, .maskCommand, to: service)
        send(.flagsChanged, 55, [], to: service)
        send(.keyDown, 48, .maskCommand, to: service)
        send(.keyUp, 48, .maskCommand, to: service)
        send(.flagsChanged, 55, [], to: service)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(delegate.events, ["cycle", "cancel", "cycle", "commit"])
        service.stop()
    }

    func testQueuedRecoveryPreservesGestureReceivedBeforeDelivery() async throws {
        let service = EventTapService(readPhysicalFlags: { [] })
        let delegate = DelegateSpy()
        delegate.onCancel = { service.cancelActiveGesture() }
        delegate.onHealth = { service.cancelActiveGesture() }
        service.delegate = delegate
        send(.tapDisabledByTimeout, 0, [], to: service)
        send(.keyDown, 48, .maskCommand, to: service)
        send(.keyUp, 48, .maskCommand, to: service)
        send(.flagsChanged, 55, [], to: service)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(delegate.events, ["cancel", "health:false", "cycle", "commit"])
        service.stop()
    }

    func testOSAutorepeatKeyDownDoesNotTriggerExtraCycles() async throws {
        let service = EventTapService(
            readPhysicalFlags: { [] },
            isPhysicalKeyDown: { _ in false },
            repeatTiming: { (.seconds(10), .seconds(10)) }
        )
        let delegate = DelegateSpy()
        service.delegate = delegate

        send(.keyDown, 48, .maskCommand, isRepeat: false, to: service)
        for _ in 0..<5 {
            send(.keyDown, 48, .maskCommand, isRepeat: true, to: service)
        }
        send(.keyUp, 48, .maskCommand, to: service)
        send(.flagsChanged, 55, [], to: service)

        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(delegate.events, ["cycle", "commit"])
        service.stop()
    }

    func testRepeatStopsWhenPhysicalKeyIsReleasedEvenIfKeyUpIsDelayed() async throws {
        var keyDown = true
        let service = EventTapService(
            readPhysicalFlags: { [] },
            isPhysicalKeyDown: { _ in keyDown },
            repeatTiming: { (.milliseconds(20), .milliseconds(20)) }
        )
        let delegate = DelegateSpy()
        service.delegate = delegate

        send(.keyDown, 48, .maskCommand, to: service)
        keyDown = false
        try await Task.sleep(for: .milliseconds(70))
        XCTAssertEqual(delegate.events, ["cycle"])
        service.stop()
    }

    private func send(
        _ type: CGEventType,
        _ keyCode: CGKeyCode,
        _ flags: CGEventFlags,
        isRepeat: Bool = false,
        to service: EventTapService
    ) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: type == .keyDown)!
        event.flags = flags
        event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        _ = service.handle(type: type, event: event)
    }
}

@MainActor
private final class DelegateSpy: EventTapServiceDelegate {
    var events: [String] = []
    var onCancel: (() -> Void)?
    var onHealth: (() -> Void)?
    func eventTapDidTriggerCycle(_ direction: CycleDirection) { events.append("cycle") }
    func eventTapDidRequestCommit() { events.append("commit") }
    func eventTapDidRequestCancel() {
        events.append("cancel")
        onCancel?()
    }
    func eventTapHealthDidChange(_ healthy: Bool) {
        events.append("health:\(healthy)")
        onHealth?()
    }
}
