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
    private let model = SwitcherViewModel()
    private let panel: SwitcherPanel

    init() {
        panel = SwitcherPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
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
        onCancel: @escaping () -> Void = {}
    ) {
        model.onHoverCandidate = onHover
        model.onActivateCandidate = onActivate
        panel.onCancel = onCancel
    }

    @discardableResult
    func show(candidates: [AppCandidate], selectedIndex: Int, on screen: NSScreen?) -> Bool {
        guard let screen else { return false }
        model.prepareForPresentation(pointerLocation: NSEvent.mouseLocation)
        model.candidates = candidates
        model.selectedIndex = selectedIndex

        let size = SwitcherLayout.panelSize(
            candidateCount: candidates.count,
            displayWidth: screen.visibleFrame.width
        )
        let origin = NSPoint(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.midY - size.height / 2
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        // Keep keyboard focus away from the previously active application for
        // the complete switching gesture. The nonactivating style lets the
        // panel become key without making App Switchy the active application.
        panel.makeKeyAndOrderFront(nil)
        return panel.isVisible
    }

    func update(candidates: [AppCandidate], selectedIndex: Int) {
        model.candidates = candidates
        model.selectedIndex = selectedIndex
        model.suppressHoverUntilPointerMoves(from: NSEvent.mouseLocation)
    }

    func hide() {
        NSCursor.arrow.set()
        panel.orderOut(nil)
        model.resetPresentation()
    }
}
