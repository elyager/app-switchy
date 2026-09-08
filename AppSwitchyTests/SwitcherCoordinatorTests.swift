import AppKit
import XCTest
@testable import AppSwitchy

@MainActor
final class SwitcherCoordinatorTests: XCTestCase {
    func testCyclingKeepsOriginalSnapshotUntilCommit() {
        let fixture = Fixture()
        fixture.cycle()
        XCTAssertEqual(fixture.panel.selectedID, "two")
        fixture.discovery.result = []
        fixture.cycle()
        XCTAssertEqual(fixture.panel.selectedID, "three")
        XCTAssertEqual(fixture.discovery.calls, 1)
        fixture.coordinator.commit()
        XCTAssertEqual(fixture.activation.requests, ["three"])
        XCTAssertFalse(fixture.panel.visible)
        fixture.cycle()
        XCTAssertEqual(fixture.discovery.calls, 2)
    }

    func testCancellationClearsInputAndPreventsLateCommit() {
        let fixture = Fixture()
        fixture.cycle()
        fixture.coordinator.cancel()
        fixture.coordinator.commit()
        XCTAssertEqual(fixture.cancelCount, 1)
        XCTAssertTrue(fixture.activation.requests.isEmpty)
        XCTAssertFalse(fixture.panel.visible)
        fixture.cycle()
        XCTAssertEqual(fixture.panel.selectedID, "two")
        XCTAssertEqual(fixture.discovery.calls, 2)
    }

    func testRejectedActivationReportsFailureAndAllowsNextGesture() {
        let fixture = Fixture()
        fixture.activation.accepted = false
        fixture.cycle()
        fixture.coordinator.commit()
        fixture.coordinator.commit()
        XCTAssertEqual(fixture.failureCount, 1)
        XCTAssertEqual(fixture.activation.requests, ["two"])
        XCTAssertFalse(fixture.panel.visible)
        fixture.cycle()
        XCTAssertTrue(fixture.panel.visible)
        XCTAssertEqual(fixture.discovery.calls, 2)
    }

    func testPointerActivationCancelsInputAndCommitsOnlyRequestedCandidate() {
        let fixture = Fixture()
        fixture.cycle()
        fixture.coordinator.activate("three")
        fixture.coordinator.commit()
        XCTAssertEqual(fixture.cancelCount, 1)
        XCTAssertEqual(fixture.activation.requests, ["three"])
    }

    func testStalePointerEventCannotActivateAnotherCandidate() {
        let fixture = Fixture()
        fixture.cycle()
        fixture.coordinator.activate("missing")
        XCTAssertTrue(fixture.activation.requests.isEmpty)
        XCTAssertTrue(fixture.panel.visible)
    }

    func testTerminationPreservesSelectionThenCancelsWhenEmpty() {
        let fixture = Fixture()
        fixture.cycle()
        fixture.coordinator.applicationTerminated(100)
        XCTAssertEqual(fixture.panel.selectedID, "two")
        fixture.coordinator.applicationTerminated(101)
        XCTAssertEqual(fixture.panel.selectedID, "three")
        fixture.coordinator.applicationTerminated(102)
        fixture.coordinator.commit()
        XCTAssertFalse(fixture.panel.visible)
        XCTAssertEqual(fixture.cancelCount, 1)
        XCTAssertTrue(fixture.activation.requests.isEmpty)
    }

    func testEmptyOrOnlyCurrentApplicationDoesNotPresent() {
        let fixture = Fixture()
        fixture.discovery.result = []
        fixture.cycle()
        XCTAssertFalse(fixture.panel.visible)
        fixture.discovery.result = [makeCandidate("one", pid: 100)]
        fixture.cycle()
        XCTAssertFalse(fixture.panel.visible)
        fixture.coordinator.commit()
        XCTAssertTrue(fixture.activation.requests.isEmpty)
    }

    func testFailedPresentationCancelsInputAndCannotCommitInvisibleSelection() {
        let fixture = Fixture()
        fixture.panel.canPresent = false
        fixture.cycle()
        fixture.coordinator.commit()
        XCTAssertFalse(fixture.panel.visible)
        XCTAssertTrue(fixture.activation.requests.isEmpty)
        XCTAssertEqual(fixture.cancelCount, 1)
        fixture.panel.canPresent = true
        fixture.cycle()
        XCTAssertTrue(fixture.panel.visible)
    }

    func testReverseGestureAndScopeReachDependencies() {
        let fixture = Fixture()
        fixture.coordinator.cycle(.backward, scope: .switcherDisplay, screen: nil)
        XCTAssertEqual(fixture.panel.selectedID, "three")
        XCTAssertEqual(fixture.discovery.scope, .switcherDisplay)
    }

    @MainActor
    private final class Fixture {
        let discovery = Discovery()
        let activation = Activation()
        let panel = Panel()
        var cancelCount = 0
        var failureCount = 0
        lazy var coordinator = SwitcherCoordinator(
            discovery: discovery,
            activation: activation,
            presentation: panel,
            currentApplicationID: { "one" },
            cancelInput: { [weak self] in self?.cancelCount += 1 },
            activationFailed: { [weak self] in self?.failureCount += 1 }
        )

        func cycle() {
            coordinator.cycle(.forward, scope: .allVisible, screen: nil)
        }
    }

    private final class Discovery: WindowDiscovering {
        var result = [makeCandidate("one", pid: 100), makeCandidate("two", pid: 101), makeCandidate("three", pid: 102)]
        var calls = 0
        var scope: DisplayScope?
        func candidates(scope: DisplayScope, switcherScreen: NSScreen?) -> [AppCandidate] {
            calls += 1
            self.scope = scope
            return result
        }
    }

    private final class Activation: ApplicationActivating {
        var accepted = true
        var requests: [String] = []
        func activate(_ candidate: AppCandidate) -> Bool {
            requests.append(candidate.id)
            return accepted
        }
    }

    private final class Panel: SwitcherPresenting {
        var visible = false
        var canPresent = true
        var selectedID: String?
        func show(candidates: [AppCandidate], selectedIndex: Int, on screen: NSScreen?) -> Bool {
            guard canPresent else { return false }
            visible = true
            update(candidates: candidates, selectedIndex: selectedIndex)
            return true
        }
        func update(candidates: [AppCandidate], selectedIndex: Int) {
            selectedID = candidates[selectedIndex].id
        }
        func hide() { visible = false }
    }
}

@MainActor
private func makeCandidate(_ id: String, pid: pid_t) -> AppCandidate {
    AppCandidate(id: id, bundleIdentifier: id, pid: pid, name: id,
                 icon: NSImage(size: NSSize(width: 32, height: 32)), frontmostWindowRank: 0)
}
