import AppKit
import os

@MainActor
protocol WindowDiscovering {
    func candidates(scope: DisplayScope, switcherScreen: NSScreen?) -> [AppCandidate]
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
    func hide()
}

/// Owns one stable candidate snapshot from the first cycle until commit or cancellation.
@MainActor
final class SwitcherCoordinator {
    private let discovery: any WindowDiscovering
    private let activation: any ApplicationActivating
    private let presentation: any SwitcherPresenting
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
        currentApplicationID: @escaping @MainActor () -> String?,
        cancelInput: @escaping @MainActor () -> Void,
        activationFailed: @escaping @MainActor () -> Void = {}
    ) {
        self.discovery = discovery
        self.activation = activation
        self.presentation = presentation
        self.currentApplicationID = currentApplicationID
        self.cancelInput = cancelInput
        self.activationFailed = activationFailed
    }

    func cycle(_ direction: CycleDirection, scope: DisplayScope, screen: NSScreen?) {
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
        let candidates = discovery.candidates(scope: scope, switcherScreen: screen)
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

    func activate(_ candidateID: String) {
        guard state.phase == .tracking,
              state.candidates.contains(where: { $0.id == candidateID }) else { return }
        state.select(candidateID: candidateID)
        cancelInput()
        commit()
    }

    func commit() {
        guard let candidate = state.prepareCommit() else { return }
        presentation.hide()
        // A successful request is not proof of activation. The workspace observer
        // alone updates MRU after macOS confirms which application became active.
        let accepted = activation.activate(candidate)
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
        presentation.update(candidates: state.candidates, selectedIndex: state.selectedIndex)
    }
}
