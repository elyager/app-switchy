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
    private var allCandidates: [AppCandidate] = []
    private(set) var candidates: [AppCandidate] = []
    private(set) var selectedIndex = 0
    private(set) var filterQuery = ""
    private(set) var expandedWindows: [AppWindowInfo] = []
    private(set) var selectedWindowIndex: Int?

    var selectedCandidate: AppCandidate? {
        guard candidates.indices.contains(selectedIndex) else { return nil }
        return candidates[selectedIndex]
    }

    var selectedWindow: AppWindowInfo? {
        guard let selectedWindowIndex, expandedWindows.indices.contains(selectedWindowIndex) else {
            return nil
        }
        return expandedWindows[selectedWindowIndex]
    }

    var isSubmenuOpen: Bool {
        !expandedWindows.isEmpty
    }

    @discardableResult
    func begin(
        candidates: [AppCandidate],
        currentApplicationID: String?,
        direction: CycleDirection
    ) -> Bool {
        guard phase == .idle, !candidates.isEmpty else { return false }
        self.allCandidates = candidates
        self.candidates = candidates
        self.filterQuery = ""
        self.expandedWindows = []
        self.selectedWindowIndex = nil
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
        closeSubmenu()
        selectedIndex = wrappedIndex(selectedIndex + (direction == .forward ? 1 : -1))
    }

    func select(candidateID: String) {
        guard phase == .tracking,
              let index = candidates.firstIndex(where: { $0.id == candidateID }) else { return }
        if index != selectedIndex {
            closeSubmenu()
        }
        selectedIndex = index
    }

    @discardableResult
    func select(index: Int) -> Bool {
        guard phase == .tracking, candidates.indices.contains(index) else { return false }
        closeSubmenu()
        selectedIndex = index
        return true
    }

    func appendFilterCharacter(_ character: Character) {
        guard phase == .tracking else { return }
        closeSubmenu()
        filterQuery.append(character)
        recomputeFilteredCandidates()
    }

    func backspaceFilter() {
        guard phase == .tracking, !filterQuery.isEmpty else { return }
        closeSubmenu()
        filterQuery.removeLast()
        recomputeFilteredCandidates()
    }

    func clearFilter() {
        guard phase == .tracking, !filterQuery.isEmpty else { return }
        closeSubmenu()
        filterQuery = ""
        recomputeFilteredCandidates()
    }

    func openSubmenu(windows: [AppWindowInfo]) {
        guard phase == .tracking, !windows.isEmpty else { return }
        expandedWindows = windows
        selectedWindowIndex = 0
    }

    func navigateSubmenu(_ direction: CycleDirection) {
        guard phase == .tracking, !expandedWindows.isEmpty else { return }
        let current = selectedWindowIndex ?? 0
        switch direction {
        case .forward:
            selectedWindowIndex = (current + 1) % expandedWindows.count
        case .backward:
            if current == 0 {
                closeSubmenu()
            } else {
                selectedWindowIndex = current - 1
            }
        }
    }

    @discardableResult
    func selectSubmenuWindow(id: String) -> AppWindowInfo? {
        guard phase == .tracking,
              let index = expandedWindows.firstIndex(where: { $0.id == id }) else { return nil }
        selectedWindowIndex = index
        return expandedWindows[index]
    }

    func closeSubmenu() {
        expandedWindows = []
        selectedWindowIndex = nil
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
        allCandidates.removeAll { $0.pid == processIdentifier }
        candidates.removeAll { $0.pid == processIdentifier }
        if expandedWindows.contains(where: { $0.pid == processIdentifier }) {
            closeSubmenu()
        }

        guard !allCandidates.isEmpty else {
            phase = .cancelled
            selectedIndex = 0
            return
        }

        if let oldSelectionID,
           let newIndex = candidates.firstIndex(where: { $0.id == oldSelectionID }) {
            selectedIndex = newIndex
        } else {
            selectedIndex = candidates.isEmpty ? 0 : min(selectedIndex, candidates.count - 1)
        }
    }

    func reset() {
        phase = .idle
        allCandidates = []
        candidates = []
        selectedIndex = 0
        filterQuery = ""
        expandedWindows = []
        selectedWindowIndex = nil
    }

    private func recomputeFilteredCandidates() {
        let oldSelectionID = selectedCandidate?.id
        let query = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            candidates = allCandidates
        } else {
            let prefixMatches = allCandidates.filter { $0.name.lowercased().hasPrefix(query) }
            let prefixIDs = Set(prefixMatches.map(\.id))
            let substringMatches = allCandidates.filter {
                !prefixIDs.contains($0.id) && $0.name.lowercased().contains(query)
            }
            let substringIDs = Set(substringMatches.map(\.id))
            let fuzzyMatches = allCandidates.filter {
                !prefixIDs.contains($0.id) && !substringIDs.contains($0.id)
                    && Self.isSubsequence(query, in: $0.name.lowercased())
            }
            candidates = prefixMatches + substringMatches + fuzzyMatches
        }

        if let oldSelectionID,
           let newIndex = candidates.firstIndex(where: { $0.id == oldSelectionID }) {
            selectedIndex = newIndex
        } else {
            selectedIndex = 0
        }
    }

    private static func isSubsequence(_ needle: String, in haystack: String) -> Bool {
        var needleIndex = needle.startIndex
        for char in haystack where needleIndex < needle.endIndex {
            if char == needle[needleIndex] {
                needleIndex = needle.index(after: needleIndex)
            }
        }
        return needleIndex == needle.endIndex
    }

    private func wrappedIndex(_ value: Int) -> Int {
        guard !candidates.isEmpty else { return 0 }
        return (value % candidates.count + candidates.count) % candidates.count
    }
}
