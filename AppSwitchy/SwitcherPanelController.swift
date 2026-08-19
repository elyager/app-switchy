import AppKit
import SwiftUI

private final class SwitcherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class SwitcherPanelController {
    private let model = SwitcherViewModel()
    private let panel: NSPanel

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
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentViewController = NSHostingController(rootView: SwitcherView(model: model))
    }

    func setInteractionHandlers(
        onHover: @escaping (String) -> Void,
        onActivate: @escaping (String) -> Void
    ) {
        model.onHoverCandidate = onHover
        model.onActivateCandidate = onActivate
    }

    func show(candidates: [AppCandidate], selectedIndex: Int, on screen: NSScreen) {
        model.candidates = candidates
        model.selectedIndex = selectedIndex

        let naturalWidth = naturalContentWidth(candidateCount: candidates.count) + 36
        let width = min(max(naturalWidth, 220), screen.visibleFrame.width * 0.8)
        model.itemScale = itemScale(candidateCount: candidates.count, availableWidth: width - 36)
        let size = NSSize(width: width, height: 154)
        let origin = NSPoint(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.midY - size.height / 2
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        // Keep keyboard focus away from the previously active application for
        // the complete switching gesture. The nonactivating style lets the
        // panel become key without making App Switchy the active application.
        panel.makeKeyAndOrderFront(nil)
    }

    func update(candidates: [AppCandidate], selectedIndex: Int) {
        model.candidates = candidates
        model.selectedIndex = selectedIndex
        model.itemScale = itemScale(
            candidateCount: candidates.count,
            availableWidth: panel.frame.width - 36
        )
    }

    private func naturalContentWidth(candidateCount: Int) -> CGFloat {
        CGFloat(candidateCount) * 108 + CGFloat(max(candidateCount - 1, 0)) * 6
    }

    private func itemScale(candidateCount: Int, availableWidth: CGFloat) -> CGFloat {
        let naturalWidth = naturalContentWidth(candidateCount: candidateCount)
        return naturalWidth > 0
            ? min(1, max(availableWidth, 0) / naturalWidth)
            : 1
    }

    func hide() {
        panel.orderOut(nil)
        model.candidates = []
        model.selectedIndex = 0
    }
}
