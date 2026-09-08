import ServiceManagement
import XCTest
@testable import AppSwitchy

@MainActor
final class PermissionServiceTests: XCTestCase {
    func testKeyboardStatusDistinguishesPermissionFromShortcutAvailability() {
        var trusted = false
        let permissions = PermissionService(
            readAccessibilityTrust: { trusted },
            readLoginItemStatus: { .notRegistered }
        )
        XCTAssertEqual(permissions.keyboardStatus, .requiresAccessibility)

        permissions.setFallbackStatus(isRegistered: true, error: nil)
        XCTAssertEqual(permissions.keyboardStatus, .basic)
        XCTAssertFalse(permissions.accessibilityTrusted)

        permissions.setFallbackStatus(isRegistered: false, error: "Shortcut is already in use.")
        trusted = true
        permissions.refresh()
        XCTAssertEqual(permissions.keyboardStatus, .unavailable)
        XCTAssertEqual(permissions.fallbackError, "Shortcut is already in use.")

        permissions.setEventTapHealthy(true)
        XCTAssertEqual(permissions.keyboardStatus, .ready)
    }

    func testLoginItemAwaitingApprovalRemainsRequestedAndCanOpenSettings() {
        var status = SMAppService.Status.notRegistered
        var settingsOpened = 0
        let permissions = PermissionService(
            readAccessibilityTrust: { true },
            readLoginItemStatus: { status },
            registerLoginItem: { status = .requiresApproval },
            unregisterLoginItem: { status = .notRegistered },
            openLoginItemsSettings: { settingsOpened += 1 }
        )

        permissions.setLaunchAtLogin(true)
        XCTAssertTrue(permissions.launchAtLoginRequested)
        XCTAssertTrue(permissions.launchAtLoginNeedsApproval)
        XCTAssertFalse(permissions.launchAtLoginEnabled)
        XCTAssertNil(permissions.lastError)

        permissions.openLoginItems()
        XCTAssertEqual(settingsOpened, 1)

        permissions.setLaunchAtLogin(false)
        XCTAssertFalse(permissions.launchAtLoginRequested)
        XCTAssertFalse(permissions.launchAtLoginNeedsApproval)
    }

    func testApprovalGrantedExternallyBecomesEnabledOnRefresh() {
        var status = SMAppService.Status.requiresApproval
        let permissions = PermissionService(
            readAccessibilityTrust: { true },
            readLoginItemStatus: { status }
        )
        status = .enabled
        permissions.refresh()

        XCTAssertTrue(permissions.launchAtLoginEnabled)
        XCTAssertFalse(permissions.launchAtLoginNeedsApproval)
    }

    func testFailedLoginRegistrationDoesNotReportEnabled() {
        struct RegistrationError: Error {}
        let permissions = PermissionService(
            readAccessibilityTrust: { true },
            readLoginItemStatus: { .notRegistered },
            registerLoginItem: { throw RegistrationError() }
        )

        permissions.setLaunchAtLogin(true)

        XCTAssertFalse(permissions.launchAtLoginRequested)
        XCTAssertNotNil(permissions.lastError)
    }
}
