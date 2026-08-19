import Foundation
import Observation

@MainActor
@Observable
final class SwitcherStateMachine {
    enum Phase: Equatable {
        case idle
        case tracking
        case committing
        case cancelled
    }

    private(set) var phase: Phase = .idle
    private(set) var candidates: [AppCandidate] = []
    private(set) var selectedIndex = 0

    var selectedCandidate: AppCandidate? {
        guard candidates.indices.contains(selectedIndex) else { return nil }
        return candidates[selectedIndex]
    }

    @discardableResult
    func begin(
        candidates: [AppCandidate],
        currentApplicationID: String?,
        direction: CycleDirection
    ) -> Bool {
        guard phase == .idle, !candidates.isEmpty else { return false }
        self.candidates = candidates
        phase = .tracking

        if let currentApplicationID,
           let currentIndex = candidates.firstIndex(where: { $0.id == currentApplicationID }) {
            switch direction {
            case .forward:
                selectedIndex = wrappedIndex(currentIndex + 1)
            case .backward:
                selectedIndex = wrappedIndex(currentIndex - 1)
            }
        } else {
            selectedIndex = direction == .forward ? 0 : candidates.count - 1
        }
        return true
    }

    func cycle(_ direction: CycleDirection) {
        guard phase == .tracking, !candidates.isEmpty else { return }
        selectedIndex = wrappedIndex(selectedIndex + (direction == .forward ? 1 : -1))
    }

    func select(candidateID: String) {
        guard phase == .tracking,
              let index = candidates.firstIndex(where: { $0.id == candidateID }) else { return }
        selectedIndex = index
    }

    @discardableResult
    func prepareCommit() -> AppCandidate? {
        guard phase == .tracking else { return nil }
        phase = .committing
        return selectedCandidate
    }

    func cancel() {
        guard phase == .tracking else { return }
        phase = .cancelled
    }

    func removeCandidate(processIdentifier: pid_t) {
        guard phase == .tracking else { return }
        let oldSelectionID = selectedCandidate?.id
        candidates.removeAll { $0.pid == processIdentifier }

        guard !candidates.isEmpty else {
            phase = .cancelled
            selectedIndex = 0
            return
        }

        if let oldSelectionID,
           let newIndex = candidates.firstIndex(where: { $0.id == oldSelectionID }) {
            selectedIndex = newIndex
        } else {
            selectedIndex = min(selectedIndex, candidates.count - 1)
        }
    }

    func reset() {
        phase = .idle
        candidates = []
        selectedIndex = 0
    }

    private func wrappedIndex(_ value: Int) -> Int {
        guard !candidates.isEmpty else { return 0 }
        return (value % candidates.count + candidates.count) % candidates.count
    }
}
