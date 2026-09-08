import AppKit
import XCTest
@testable import AppSwitchy

@MainActor
final class AppDelegateTests: XCTestCase {
    func testUnitTestHostDoesNotStartDesktopServices() {
        let delegate = AppDelegate()
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        delegate.applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
        XCTAssertFalse(delegate.servicesStarted)
        XCTAssertFalse(delegate.permissions.eventTapHealthy)
        XCTAssertFalse(delegate.permissions.fallbackRegistered)
    }
}
