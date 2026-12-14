import AppKit
import os

@MainActor
protocol WindowDiscovering {
    func candidates(scope: DisplayScope, switcherScreen: NSScreen?) -> [AppCandidate]
    func candidates(
        scope: DisplayScope,
        switcherScreen: NSScreen?,
        includeMinimizedAndHidden: Bool,
        includeNotificationBadges: Bool
    ) -> [AppCandidate]
    func candidates(
        scope: DisplayScope,
        switcherScreen: NSScreen?,
        includeMinimizedAndHidden: Bool,
        includeNotificationBadges: Bool,
        ignoredBundleIdentifiers: Set<String>
    ) -> [AppCandidate]
}

extension WindowDiscovering {
    func candidates(
        scope: DisplayScope,
        switcherScreen: NSScreen?,
        includeMinimizedAndHidden: Bool,
        includeNotificationBadges: Bool
    ) -> [AppCandidate] {
        candidates(scope: scope, switcherScreen: switcherScreen)
    }

    func candidates(
        scope: DisplayScope,
        switcherScreen: NSScreen?,
        includeMinimizedAndHidden: Bool,
        includeNotificationBadges: Bool,
        ignoredBundleIdentifiers: Set<String>
    ) -> [AppCandidate] {
        candidates(
            scope: scope,
            switcherScreen: switcherScreen,
            includeMinimizedAndHidden: includeMinimizedAndHidden,
            includeNotificationBadges: includeNotificationBadges
        )
    }
}

@MainActor
protocol ApplicationActivating {
    func activate(_ candidate: AppCandidate) -> Bool
}

@MainActor
protocol SwitcherPresenting {
    @discardableResult
    func show(candidates: [AppCandidate], selectedIndex: Int, on screen: NSScreen?) -> Bool
    func update(candidates: [AppCandidate], selectedIndex: Int)
    func update(
        candidates: [AppCandidate],
        selectedIndex: Int,
        filterQuery: String,
        expandedWindows: [AppWindowInfo],
        selectedWindowIndex: Int?
    )
    func hide()
}

extension SwitcherPresenting {
    func update(
        candidates: [AppCandidate],
        selectedIndex: Int,
        filterQuery: String,
        expandedWindows: [AppWindowInfo],
        selectedWindowIndex: Int?
    ) {
        update(candidates: candidates, selectedIndex: selectedIndex)
    }
}

/// Owns one stable candidate snapshot from the first cycle until commit or cancellation.
@MainActor
final class SwitcherCoordinator {
    private let discovery: any WindowDiscovering
    private let activation: any ApplicationActivating
    private let presentation: any SwitcherPresenting
    private let windowListing: (any AppWindowListing)?
    private let windowRaising: (any AppWindowRaising)?
    private let currentApplicationID: @MainActor () -> String?
    private let cancelInput: @MainActor () -> Void
    private let activationFailed: @MainActor () -> Void
    private let state = SwitcherStateMachine()
    private let logger = Logger(subsystem: "com.elyager.AppSwitchy", category: "Switching")
    private let signposter = OSSignposter(subsystem: "com.elyager.AppSwitchy", category: "Switching")

    init(
        discovery: any WindowDiscovering,
        activation: any ApplicationActivating,
        presentation: any SwitcherPresenting,
        windowListing: (any AppWindowListing)? = nil,
        windowRaising: (any AppWindowRaising)? = nil,
        currentApplicationID: @escaping @MainActor () -> String?,
        cancelInput: @escaping @MainActor () -> Void,
        activationFailed: @escaping @MainActor () -> Void = {}
    ) {
        self.discovery = discovery
        self.activation = activation
        self.presentation = presentation
        self.windowListing = windowListing
        self.windowRaising = windowRaising
        self.currentApplicationID = currentApplicationID
        self.cancelInput = cancelInput
        self.activationFailed = activationFailed
    }

    func cycle(
        _ direction: CycleDirection,
        scope: DisplayScope,
        screen: NSScreen?,
        includeMinimizedAndHidden: Bool = false,
        includeNotificationBadges: Bool = false,
        ignoredBundleIdentifiers: Set<String> = []
    ) {
        if state.phase == .tracking {
            state.cycle(direction)
            updatePresentation()
            return
        }

        guard state.phase == .idle else { return }
        let interval = signposter.beginInterval("OpenSwitcher")
        defer { signposter.endInterval("OpenSwitcher", interval) }
        // Capture frontmost identity before discovery; the panel must not influence it.
        let currentID = currentApplicationID()
        let candidates = discovery.candidates(
            scope: scope,
            switcherScreen: screen,
            includeMinimizedAndHidden: includeMinimizedAndHidden,
            includeNotificationBadges: includeNotificationBadges,
            ignoredBundleIdentifiers: ignoredBundleIdentifiers
        )
        guard !(candidates.count == 1 && candidates.first?.id == currentID),
              state.begin(candidates: candidates, currentApplicationID: currentID, direction: direction)
        else { return }

        logger.debug("Opening switcher with \(candidates.count) candidates")
        if !presentation.show(candidates: state.candidates, selectedIndex: state.selectedIndex, on: screen) {
            cancel()
        }
    }

    func select(_ candidateID: String) {
        guard state.phase == .tracking else { return }
        state.select(candidateID: candidateID)
        updatePresentation()
    }

    func appendFilterCharacter(_ character: Character) {
        guard state.phase == .tracking else { return }
        state.appendFilterCharacter(character)
        updatePresentation()
    }

    func backspaceFilter() {
        guard state.phase == .tracking else { return }
        state.backspaceFilter()
        updatePresentation()
    }

    func navigateSubmenu(_ direction: CycleDirection, enabled: Bool = true) {
        guard state.phase == .tracking, enabled else { return }
        if state.isSubmenuOpen {
            state.navigateSubmenu(direction)
            updatePresentation()
            return
        }
        guard direction == .forward,
              let candidate = state.selectedCandidate,
              let windows = windowListing?.windows(for: candidate),
              !windows.isEmpty else { return }
        state.openSubmenu(windows: windows)
        updatePresentation()
    }

    func activate(_ candidateID: String) {
        guard state.phase == .tracking,
              state.candidates.contains(where: { $0.id == candidateID }) else { return }
        state.select(candidateID: candidateID)
        cancelInput()
        commit()
    }

    func activateWindow(_ windowID: String) {
        guard state.phase == .tracking,
              state.selectSubmenuWindow(id: windowID) != nil else { return }
        cancelInput()
        commit()
    }

    func commit() {
        guard state.phase == .tracking else { return }
        let selectedWindow = state.selectedWindow
        guard let candidate = state.prepareCommit() else {
            presentation.hide()
            state.reset()
            return
        }
        presentation.hide()
        // A successful request is not proof of activation. The workspace observer
        // alone updates MRU after macOS confirms which application became active.
        let accepted: Bool
        if let selectedWindow, let windowRaising {
            let raised = windowRaising.raiseWindow(selectedWindow)
            accepted = raised || activation.activate(candidate)
        } else {
            accepted = activation.activate(candidate)
        }
        state.reset()
        if !accepted {
            logger.error("Application activation request was rejected")
            activationFailed()
        }
    }

    func cancel() {
        cancelInput()
        state.cancel()
        presentation.hide()
        state.reset()
    }

    func applicationTerminated(_ processIdentifier: pid_t) {
        state.removeCandidate(processIdentifier: processIdentifier)
        switch state.phase {
        case .cancelled: cancel()
        case .tracking: updatePresentation()
        default: break
        }
    }

    private func updatePresentation() {
        presentation.update(
            candidates: state.candidates,
            selectedIndex: state.selectedIndex,
            filterQuery: state.filterQuery,
            expandedWindows: state.expandedWindows,
            selectedWindowIndex: state.selectedWindowIndex
        )
    }
}
