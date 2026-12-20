import CoreGraphics
import XCTest
@testable import AppSwitchy

final class WindowFilterTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    func testAcceptsNormalVisibleWindow() {
        XCTAssertTrue(WindowFilter.qualifies(
            snapshot(),
            ownPID: 999,
            displayBounds: [display],
            ownerIsRegularApplication: true
        ))
    }

    func testRejectsOwnWindowsAndNonRegularApplications() {
        XCTAssertFalse(WindowFilter.qualifies(
            snapshot(pid: 42),
            ownPID: 42,
            displayBounds: [display],
            ownerIsRegularApplication: true
        ))
        XCTAssertFalse(WindowFilter.qualifies(
            snapshot(),
            ownPID: 999,
            displayBounds: [display],
            ownerIsRegularApplication: false
        ))
    }

    func testRejectsLayersTransparencyAndSmallWindows() {
        XCTAssertFalse(qualifies(snapshot(layer: 1)))
        XCTAssertFalse(qualifies(snapshot(alpha: 0)))
        XCTAssertFalse(qualifies(snapshot(bounds: CGRect(x: 0, y: 0, width: 99, height: 80))))
        XCTAssertFalse(qualifies(snapshot(bounds: CGRect(x: 0, y: 0, width: 100, height: 79))))
    }

    func testRejectsOffscreenAndNonIntersectingWindows() {
        XCTAssertFalse(qualifies(snapshot(onScreen: false)))
        XCTAssertFalse(qualifies(snapshot(bounds: CGRect(x: 3000, y: 3000, width: 400, height: 300))))
    }

    func testAcceptsWindowIntersectingAnyEligibleDisplay() {
        let secondDisplay = CGRect(x: 1920, y: 0, width: 1920, height: 1080)
        XCTAssertTrue(WindowFilter.qualifies(
            snapshot(bounds: CGRect(x: 2000, y: 100, width: 400, height: 300)),
            ownPID: 999,
            displayBounds: [display, secondDisplay],
            ownerIsRegularApplication: true
        ))
    }

    func testDetectsFullScreenWindowsIncludingNotchedAndElevatedLayers() {
        let notchedDisplay = CGRect(x: 0, y: 0, width: 1470, height: 956)
        // Exact full display
        XCTAssertTrue(WindowFilter.isFullScreen(
            snapshot(bounds: notchedDisplay),
            ownPID: 999,
            displayBounds: [notchedDisplay]
        ))
        // Native full-screen below a 33pt camera housing
        XCTAssertTrue(WindowFilter.isFullScreen(
            snapshot(bounds: CGRect(x: 0, y: 33, width: 1470, height: 923)),
            ownPID: 999,
            displayBounds: [notchedDisplay]
        ))
        // Full-screen video player rendered on an elevated window layer
        XCTAssertTrue(WindowFilter.isFullScreen(
            snapshot(layer: 1000, bounds: notchedDisplay),
            ownPID: 999,
            displayBounds: [notchedDisplay]
        ))
        // Normal window, off-screen window, or own process must not match
        XCTAssertFalse(WindowFilter.isFullScreen(
            snapshot(bounds: CGRect(x: 100, y: 100, width: 800, height: 600)),
            ownPID: 999,
            displayBounds: [notchedDisplay]
        ))
        XCTAssertFalse(WindowFilter.isFullScreen(
            snapshot(bounds: notchedDisplay, onScreen: false),
            ownPID: 999,
            displayBounds: [notchedDisplay]
        ))
        XCTAssertFalse(WindowFilter.isFullScreen(
            snapshot(pid: 999, bounds: notchedDisplay),
            ownPID: 999,
            displayBounds: [notchedDisplay]
        ))
    }

    func testCoversEntireDisplayRejectsMenuBarInsetMaximizedWindows() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1080)
        XCTAssertTrue(WindowFilter.coversEntireDisplay(
            snapshot(bounds: screen),
            displayBounds: [screen]
        ))
        XCTAssertFalse(WindowFilter.coversEntireDisplay(
            snapshot(bounds: CGRect(x: 0, y: 30, width: 2560, height: 1050)),
            displayBounds: [screen]
        ))
    }

    private func qualifies(_ window: WindowSnapshot) -> Bool {
        WindowFilter.qualifies(
            window,
            ownPID: 999,
            displayBounds: [display],
            ownerIsRegularApplication: true
        )
    }

    private func snapshot(
        pid: pid_t = 42,
        layer: Int = 0,
        alpha: Double = 1,
        bounds: CGRect = CGRect(x: 100, y: 100, width: 800, height: 600),
        onScreen: Bool = true
    ) -> WindowSnapshot {
        WindowSnapshot(
            ownerPID: pid,
            ownerName: "Example",
            layer: layer,
            alpha: alpha,
            bounds: bounds,
            isOnScreen: onScreen,
            rank: 0
        )
    }
}

