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

    func testEmptyCandidatesDoesNotPresent() {
        let fixture = Fixture()
        fixture.discovery.result = []
        fixture.cycle()
        XCTAssertFalse(fixture.panel.visible)
        fixture.coordinator.commit()
        XCTAssertTrue(fixture.activation.requests.isEmpty)
    }

    func testSingleCurrentApplicationStillPresentsAndCommits() {
        let fixture = Fixture()
        fixture.discovery.result = [makeCandidate("one", pid: 100)]
        fixture.cycle()
        XCTAssertTrue(fixture.panel.visible)
        XCTAssertEqual(fixture.panel.selectedID, "one")
        fixture.coordinator.commit()
        XCTAssertFalse(fixture.panel.visible)
        XCTAssertEqual(fixture.activation.requests, ["one"])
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

    func testIgnoredBundleIdentifiersReachDiscovery() {
        let fixture = Fixture()
        let ignored: Set<String> = ["com.example.overlay"]
        fixture.coordinator.cycle(
            .forward,
            scope: .allVisible,
            screen: nil,
            ignoredBundleIdentifiers: ignored
        )
        XCTAssertEqual(fixture.discovery.ignoredBundleIdentifiers, ignored)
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
        var ignoredBundleIdentifiers: Set<String> = []
        func candidates(scope: DisplayScope, switcherScreen: NSScreen?) -> [AppCandidate] {
            calls += 1
            self.scope = scope
            return result
        }
        func candidates(
            scope: DisplayScope,
            switcherScreen: NSScreen?,
            includeMinimizedAndHidden: Bool,
            includeNotificationBadges: Bool,
            ignoredBundleIdentifiers: Set<String>
        ) -> [AppCandidate] {
            self.ignoredBundleIdentifiers = ignoredBundleIdentifiers
            return candidates(scope: scope, switcherScreen: switcherScreen)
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
final class SwitcherViewModelTests: XCTestCase {
    func testInitialHoverUnderStationaryPointerDoesNotChangeSelection() {
        let model = SwitcherViewModel()
        var hovered: [String] = []
        model.onHoverCandidate = { hovered.append($0) }
        model.candidates = [
            makeCandidate("one", pid: 100),
            makeCandidate("two", pid: 101),
            makeCandidate("three", pid: 102),
            makeCandidate("four", pid: 103)
        ]
        model.selectedIndex = 1

        let start = NSPoint(x: 500, y: 400)
        model.prepareForPresentation(pointerLocation: start)
        model.handleHoverChange(candidateID: "four", isHovering: true, pointerLocation: start)

        XCTAssertTrue(hovered.isEmpty)
        XCTAssertFalse(model.shouldUsePointingHandCursor)

        // Small sub-threshold jitter should still not hijack selection.
        XCTAssertFalse(model.handlePointerMoved(to: NSPoint(x: 501, y: 401)))
        XCTAssertTrue(hovered.isEmpty)

        // Intentional pointer movement engages hover selection on the hovered tile once.
        XCTAssertTrue(model.handlePointerMoved(to: NSPoint(x: 505, y: 400)))
        XCTAssertEqual(hovered, ["four"])
        XCTAssertTrue(model.shouldUsePointingHandCursor)

        // Further movement inside the same tile does not spam selection.
        XCTAssertFalse(model.handlePointerMoved(to: NSPoint(x: 510, y: 400)))
        XCTAssertEqual(hovered, ["four"])
    }

    func testPointerEnteringFromOutsidePanelSelectsCandidateImmediately() {
        let model = SwitcherViewModel()
        var hovered: [String] = []
        model.onHoverCandidate = { hovered.append($0) }
        model.candidates = [
            makeCandidate("one", pid: 100),
            makeCandidate("two", pid: 101),
            makeCandidate("three", pid: 102)
        ]

        model.prepareForPresentation(pointerLocation: NSPoint(x: 100, y: 100))
        model.handleHoverChange(candidateID: "three", isHovering: true, pointerLocation: NSPoint(x: 450, y: 400))

        XCTAssertEqual(hovered, ["three"])
        XCTAssertTrue(model.shouldUsePointingHandCursor)
    }

    func testResetPresentationReenablesStationaryHoverGuardOnNextShow() {
        let model = SwitcherViewModel()
        var hovered: [String] = []
        model.onHoverCandidate = { hovered.append($0) }
        model.candidates = [
            makeCandidate("one", pid: 100),
            makeCandidate("two", pid: 101)
        ]

        let point = NSPoint(x: 300, y: 300)
        model.prepareForPresentation(pointerLocation: point)
        model.handleHoverChange(candidateID: "two", isHovering: true, pointerLocation: NSPoint(x: 320, y: 300))
        XCTAssertEqual(hovered, ["two"])

        model.resetPresentation()
        model.candidates = [
            makeCandidate("one", pid: 100),
            makeCandidate("two", pid: 101)
        ]
        model.prepareForPresentation(pointerLocation: point)
        model.handleHoverChange(candidateID: "two", isHovering: true, pointerLocation: point)

        XCTAssertEqual(hovered, ["two"])
        XCTAssertFalse(model.shouldUsePointingHandCursor)
    }

    func testKeyboardCycleRearmsHoverGuardSoStationaryCursorCannotHijackSelection() {
        let model = SwitcherViewModel()
        var hovered: [String] = []
        model.onHoverCandidate = { hovered.append($0) }
        model.candidates = [
            makeCandidate("one", pid: 100),
            makeCandidate("two", pid: 101),
            makeCandidate("three", pid: 102),
            makeCandidate("four", pid: 103)
        ]

        model.prepareForPresentation(pointerLocation: NSPoint(x: 100, y: 100))
        let tileFourPoint = NSPoint(x: 450, y: 400)
        model.handleHoverChange(candidateID: "four", isHovering: true, pointerLocation: tileFourPoint)
        XCTAssertEqual(hovered, ["four"])

        // Keyboard cycle updates selection and re-arms hover guard at current cursor position.
        model.suppressHoverUntilPointerMoves(from: tileFourPoint)
        model.handleHoverChange(candidateID: "four", isHovering: true, pointerLocation: tileFourPoint)
        XCTAssertEqual(hovered, ["four"])
        XCTAssertFalse(model.shouldUsePointingHandCursor)

        // Deliberate movement re-enables hover selection.
        XCTAssertTrue(model.handlePointerMoved(to: NSPoint(x: 455, y: 400)))
        XCTAssertEqual(hovered, ["four", "four"])
    }
}

@MainActor
private func makeCandidate(_ id: String, pid: pid_t) -> AppCandidate {
    AppCandidate(id: id, bundleIdentifier: id, pid: pid, name: id,
                 icon: NSImage(size: NSSize(width: 32, height: 32)), frontmostWindowRank: 0)
}
