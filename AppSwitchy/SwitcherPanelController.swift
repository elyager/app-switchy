import AppKit
import SwiftUI

private final class SwitcherPanel: NSPanel {
    var onCancel: () -> Void = {}
    var onPointerMoved: (NSPoint) -> Void = { _ in }
    var isHoveringCandidate: () -> Bool = { false }

    override func sendEvent(_ event: NSEvent) {
        super.sendEvent(event)
        if isVisible, event.type == .mouseMoved {
            onPointerMoved(NSEvent.mouseLocation)
        }
        // Hosting views can reset the cursor while dispatching mouse events.
        // Apply the tile cursor after that dispatch, including cursorUpdate.
        switch event.type {
        case .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate:
            if isVisible {
                (isHoveringCandidate() ? NSCursor.pointingHand : NSCursor.arrow).set()
            }
        default:
            break
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.keyCode == 53 {
            onCancel()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel()
        } else {
            super.keyDown(with: event)
        }
    }
}

@MainActor
final class SwitcherPanelController: SwitcherPresenting {
    static let panelLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))

    private let model = SwitcherViewModel()
    private let panel: SwitcherPanel
    private let preferences: AppPreferences?
    private var activeScreen: NSScreen?
    private var initialPointerLocation: NSPoint = .zero

    var panelWindowLevel: NSWindow.Level { panel.level }
    var panelCollectionBehavior: NSWindow.CollectionBehavior { panel.collectionBehavior }

    init(preferences: AppPreferences? = nil) {
        self.preferences = preferences
        panel = SwitcherPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = Self.panelLevel
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.onPointerMoved = { [weak model] location in
            model?.handlePointerMoved(to: location)
        }
        panel.isHoveringCandidate = { [weak model] in
            model?.shouldUsePointingHandCursor ?? false
        }
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentViewController = NSHostingController(rootView: SwitcherView(model: model))
    }

    func setInteractionHandlers(
        onHover: @escaping (String) -> Void,
        onActivate: @escaping (String) -> Void,
        onActivateWindow: @escaping (String) -> Void = { _ in },
        onCancel: @escaping () -> Void = {}
    ) {
        model.onHoverCandidate = onHover
        model.onActivateCandidate = onActivate
        model.onActivateWindow = onActivateWindow
        panel.onCancel = onCancel
    }

    @discardableResult
    func show(candidates: [AppCandidate], selectedIndex: Int, on screen: NSScreen?) -> Bool {
        guard let screen else { return false }
        activeScreen = screen
        initialPointerLocation = NSEvent.mouseLocation
        applyPreferences()
        model.prepareForPresentation(pointerLocation: initialPointerLocation)
        model.candidates = candidates
        model.selectedIndex = selectedIndex
        model.filterQuery = ""
        model.expandedWindows = []
        model.selectedWindowIndex = nil

        layoutPanel(on: screen)
        // Keep keyboard focus away from the previously active application for
        // the complete switching gesture. The nonactivating style lets the
        // panel become key without making App Switchy the active application.
        // Order front regardless so the panel stays above full-screen videos
        // and full-screen Spaces while App Switchy remains inactive.
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        return panel.isVisible
    }

    func update(candidates: [AppCandidate], selectedIndex: Int) {
        update(
            candidates: candidates,
            selectedIndex: selectedIndex,
            filterQuery: model.filterQuery,
            expandedWindows: model.expandedWindows,
            selectedWindowIndex: model.selectedWindowIndex
        )
    }

    func update(
        candidates: [AppCandidate],
        selectedIndex: Int,
        filterQuery: String,
        expandedWindows: [AppWindowInfo],
        selectedWindowIndex: Int?
    ) {
        let needsResize = model.candidates.count != candidates.count
            || model.filterQuery.isEmpty != filterQuery.isEmpty
            || model.expandedWindows.count != expandedWindows.count
        model.candidates = candidates
        model.selectedIndex = selectedIndex
        model.filterQuery = filterQuery
        model.expandedWindows = expandedWindows
        model.selectedWindowIndex = selectedWindowIndex
        model.suppressHoverUntilPointerMoves(from: NSEvent.mouseLocation)
        if needsResize, let activeScreen {
            layoutPanel(on: activeScreen)
        }
    }

    func hide() {
        NSCursor.arrow.set()
        panel.orderOut(nil)
        activeScreen = nil
        model.resetPresentation()
    }

    private func applyPreferences() {
        guard let preferences else { return }
        model.iconSizePreset = preferences.iconSizePreset
        model.labelDisplayMode = preferences.labelDisplayMode
        model.showWindowCountBadges = preferences.showWindowCountBadges
        model.showNotificationBadges = preferences.showNotificationBadges
    }

    private func layoutPanel(on screen: NSScreen) {
        let iconPreset = preferences?.iconSizePreset ?? .medium
        let labelMode = preferences?.labelDisplayMode ?? .automatic
        let position = preferences?.panelPosition ?? .center
        let hasWindowCountDots = model.showWindowCountBadges
            && model.candidates.contains { $0.windowCount > 1 }
        let size = SwitcherLayout.panelSize(
            candidateCount: model.candidates.count,
            displayWidth: screen.visibleFrame.width,
            iconSizePreset: iconPreset,
            labelDisplayMode: labelMode,
            hasFilterBar: !model.filterQuery.isEmpty,
            submenuRowCount: model.expandedWindows.count,
            hasWindowCountDots: hasWindowCountDots
        )
        let origin = SwitcherLayout.panelOrigin(
            size: size,
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            position: position,
            pointerLocation: initialPointerLocation
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}
