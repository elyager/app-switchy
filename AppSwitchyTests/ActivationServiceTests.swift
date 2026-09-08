import AppKit
import XCTest
@testable import AppSwitchy

@MainActor
final class ActivationServiceTests: XCTestCase {
    func testRejectedSystemRequestRemainsFailure() {
        var requestedPID: pid_t?
        let service = ActivationService { pid in
            requestedPID = pid
            return false
        }
        let candidate = candidate()
        XCTAssertFalse(service.activate(candidate))
        XCTAssertEqual(requestedPID, candidate.pid)
    }

    func testAcceptedSystemRequestIsReported() {
        XCTAssertTrue(ActivationService(activateProcess: { _ in true }).activate(candidate()))
    }

    private func candidate() -> AppCandidate {
        AppCandidate(id: "example", bundleIdentifier: "com.example", pid: 123,
                     name: "Example", icon: NSImage(size: NSSize(width: 32, height: 32)),
                     frontmostWindowRank: 0)
    }
}
