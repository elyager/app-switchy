import AppKit
import XCTest
@testable import AppSwitchy

@MainActor
final class SwitcherStateMachineTests: XCTestCase {
    func testForwardBeginsAfterCurrentApplicationAndWraps() {
        let machine = SwitcherStateMachine()
        let apps = candidates()

        XCTAssertTrue(machine.begin(candidates: apps, currentApplicationID: "one", direction: .forward))
        XCTAssertEqual(machine.selectedCandidate?.id, "two")
        machine.cycle(.forward)
        XCTAssertEqual(machine.selectedCandidate?.id, "three")
        machine.cycle(.forward)
        XCTAssertEqual(machine.selectedCandidate?.id, "one")
    }

    func testBackwardBeginsBeforeCurrentApplicationAndWraps() {
        let machine = SwitcherStateMachine()
        XCTAssertTrue(machine.begin(
            candidates: candidates(),
            currentApplicationID: "one",
            direction: .backward
        ))
        XCTAssertEqual(machine.selectedCandidate?.id, "three")
    }

    func testEscapeStateDoesNotCommit() {
        let machine = SwitcherStateMachine()
        _ = machine.begin(candidates: candidates(), currentApplicationID: "one", direction: .forward)
        machine.cancel()
        XCTAssertEqual(machine.phase, .cancelled)
        XCTAssertNil(machine.prepareCommit())
    }

    func testCommitReturnsSelectionAndResetClearsSnapshot() {
        let machine = SwitcherStateMachine()
        _ = machine.begin(candidates: candidates(), currentApplicationID: "one", direction: .forward)
        XCTAssertEqual(machine.prepareCommit()?.id, "two")
        XCTAssertEqual(machine.phase, .committing)
        machine.reset()
        XCTAssertEqual(machine.phase, .idle)
        XCTAssertTrue(machine.candidates.isEmpty)
    }

    func testPointerSelectionUpdatesCandidateBeforeCommit() {
        let machine = SwitcherStateMachine()
        _ = machine.begin(candidates: candidates(), currentApplicationID: "one", direction: .forward)
        machine.select(candidateID: "three")
        XCTAssertEqual(machine.prepareCommit()?.id, "three")
    }

    func testTerminatedSelectionIsRemovedAndEmptyListCancels() {
        let machine = SwitcherStateMachine()
        let apps = candidates()
        _ = machine.begin(candidates: apps, currentApplicationID: "one", direction: .forward)
        machine.removeCandidate(processIdentifier: apps[1].pid)
        XCTAssertEqual(machine.selectedCandidate?.id, "three")

        machine.removeCandidate(processIdentifier: apps[0].pid)
        machine.removeCandidate(processIdentifier: apps[2].pid)
        XCTAssertEqual(machine.phase, .cancelled)
    }

    private func candidates() -> [AppCandidate] {
        ["one", "two", "three"].enumerated().map { index, id in
            AppCandidate(
                id: id,
                bundleIdentifier: "com.example.\(id)",
                pid: pid_t(index + 100),
                name: id.capitalized,
                icon: NSImage(size: NSSize(width: 32, height: 32)),
                frontmostWindowRank: index
            )
        }
    }
}
