import AppKit
import SwiftUI

@MainActor
@Observable
final class SwitcherViewModel {
    static let hoverActivationMovementThreshold: CGFloat = 3

    var candidates: [AppCandidate] = []
    var selectedIndex = 0
    var hoveredCandidateID: String?
    var onHoverCandidate: (String) -> Void = { _ in }
    var onActivateCandidate: (String) -> Void = { _ in }

    @ObservationIgnored private var initialPointerLocation: NSPoint?
    @ObservationIgnored private var hasPointerMovedSincePresentation = false
    @ObservationIgnored private var isHandlingHoverSelection = false

    var selectedCandidate: AppCandidate? {
        candidates.indices.contains(selectedIndex) ? candidates[selectedIndex] : nil
    }

    var shouldUsePointingHandCursor: Bool {
        guard hasPointerMovedSincePresentation,
              let id = hoveredCandidateID else { return false }
        return candidates.contains { $0.id == id }
    }

    func prepareForPresentation(pointerLocation: NSPoint) {
        hoveredCandidateID = nil
        initialPointerLocation = pointerLocation
        hasPointerMovedSincePresentation = false
    }

    func suppressHoverUntilPointerMoves(from pointerLocation: NSPoint) {
        guard !isHandlingHoverSelection else { return }
        initialPointerLocation = pointerLocation
        hasPointerMovedSincePresentation = false
    }

    func resetPresentation() {
        hoveredCandidateID = nil
        initialPointerLocation = nil
        hasPointerMovedSincePresentation = false
        isHandlingHoverSelection = false
        candidates = []
        selectedIndex = 0
    }

    @discardableResult
    func handlePointerMoved(to location: NSPoint) -> Bool {
        guard !hasPointerMovedSincePresentation,
              pointerMovedEnough(to: location) else { return false }
        hasPointerMovedSincePresentation = true
        if let hoveredCandidateID,
           candidates.contains(where: { $0.id == hoveredCandidateID }) {
            deliverHoverSelection(hoveredCandidateID)
        }
        return true
    }

    func handleHoverChange(candidateID: String, isHovering: Bool, pointerLocation: NSPoint) {
        if isHovering {
            hoveredCandidateID = candidateID
            if !hasPointerMovedSincePresentation, pointerMovedEnough(to: pointerLocation) {
                hasPointerMovedSincePresentation = true
            }
            if hasPointerMovedSincePresentation {
                deliverHoverSelection(candidateID)
            }
        } else if hoveredCandidateID == candidateID {
            hoveredCandidateID = nil
        }
    }

    private func deliverHoverSelection(_ candidateID: String) {
        isHandlingHoverSelection = true
        defer { isHandlingHoverSelection = false }
        onHoverCandidate(candidateID)
    }

    private func pointerMovedEnough(to location: NSPoint) -> Bool {
        guard let initialPointerLocation else { return true }
        return hypot(location.x - initialPointerLocation.x, location.y - initialPointerLocation.y)
            >= Self.hoverActivationMovementThreshold
    }
}

struct SwitcherView: View {
    @Bindable var model: SwitcherViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private let panelCornerRadius: CGFloat = 26

    var body: some View {
        GeometryReader { proxy in
            let layout = SwitcherLayout(
                candidateCount: model.candidates.count,
                containerWidth: proxy.size.width
            )

            VStack(spacing: 8) {
                HStack(spacing: layout.itemSpacing) {
                    ForEach(Array(model.candidates.enumerated()), id: \.element.id) { index, candidate in
                        let candidateID = candidate.id
                        let isSelected = index == model.selectedIndex

                        candidateView(
                            candidate,
                            selected: isSelected,
                            layout: layout
                        )
                        .contentShape(
                            RoundedRectangle(cornerRadius: layout.tileCornerRadius, style: .continuous)
                        )
                        .onHover { isHovering in
                            model.handleHoverChange(
                                candidateID: candidateID,
                                isHovering: isHovering,
                                pointerLocation: NSEvent.mouseLocation
                            )
                            (model.shouldUsePointingHandCursor ? NSCursor.pointingHand : NSCursor.arrow).set()
                        }
                        .onTapGesture {
                            model.onActivateCandidate(candidateID)
                        }
                        .help(candidate.name)
                    }
                }

                if layout.showsSelectedLabel, let selected = model.selectedCandidate {
                    Text(selected.name)
                        .font(.system(size: SwitcherLayout.selectedLabelSize, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, SwitcherLayout.horizontalPadding)
            .padding(.vertical, SwitcherLayout.verticalPadding)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background {
            TahoeGlassSurface(cornerRadius: panelCornerRadius)
        }
        .overlay {
            if contrast == .increased {
                RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                    .strokeBorder(.primary, lineWidth: 1)
            } else {
                RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.38), .white.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous))
        .padding(SwitcherLayout.borderInset)
    }

    private func candidateView(
        _ candidate: AppCandidate,
        selected: Bool,
        layout: SwitcherLayout
    ) -> some View {
        let showsInlineLabel = !layout.showsSelectedLabel

        return VStack(spacing: layout.iconLabelSpacing) {
            Image(nsImage: candidate.icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: layout.iconSize, height: layout.iconSize)
                .shadow(color: .black.opacity(selected ? 0.24 : 0.16), radius: 5, y: 2)

            if showsInlineLabel {
                Text(candidate.name)
                    .font(
                        .system(
                            size: layout.inlineLabelSize,
                            weight: selected ? .semibold : .medium,
                            design: .rounded
                        )
                    )
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: layout.inlineLabelWidth)
            }
        }
        .padding(.vertical, layout.tileVerticalPadding)
        .padding(.horizontal, layout.tileHorizontalPadding)
        .frame(width: layout.itemWidth)
        .frame(minHeight: showsInlineLabel ? nil : 44)
        .background {
            RoundedRectangle(cornerRadius: layout.tileCornerRadius, style: .continuous)
                .fill(
                    selected
                        ? Color(nsColor: .controlAccentColor).opacity(contrast == .increased ? 0.35 : 0.24)
                        : .white.opacity(0.035)
                )
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: layout.tileCornerRadius, style: .continuous)
                    .strokeBorder(
                        contrast == .increased ? Color.primary : .white.opacity(0.28),
                        lineWidth: contrast == .increased ? 2 : 1
                    )
            }
        }
        .scaleEffect(reduceMotion || selected ? 1 : 0.96)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(candidate.name)
        .accessibilityValue(selected ? "Selected" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityAction {
            model.onActivateCandidate(candidate.id)
        }
    }
}

private struct TahoeGlassSurface: View {
    let cornerRadius: CGFloat
    var tintColor: NSColor?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .overlay {
                    if let tintColor {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Color(nsColor: tintColor))
                    }
                }
        } else {
            PlatformGlassSurface(cornerRadius: cornerRadius, tintColor: tintColor)
                .overlay {
                    if #unavailable(macOS 26.0), let tintColor {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Color(nsColor: tintColor))
                    }
                }
        }
    }
}

private struct PlatformGlassSurface: NSViewRepresentable {
    let cornerRadius: CGFloat
    var tintColor: NSColor?

    func makeNSView(context: Context) -> NSView {
        makeView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if #available(macOS 26.0, *), let glassView = nsView as? NSGlassEffectView {
            if glassView.cornerRadius != cornerRadius {
                glassView.cornerRadius = cornerRadius
            }
            if glassView.tintColor != tintColor {
                glassView.tintColor = tintColor
            }
            if glassView.style != .regular {
                glassView.style = .regular
            }
        } else if let effectView = nsView as? NSVisualEffectView {
            if effectView.material != .hudWindow {
                effectView.material = .hudWindow
            }
            if effectView.blendingMode != .behindWindow {
                effectView.blendingMode = .behindWindow
            }
            if effectView.state != .active {
                effectView.state = .active
            }
            if effectView.layer?.cornerRadius != cornerRadius {
                effectView.layer?.cornerRadius = cornerRadius
            }
        }
    }

    private func makeView() -> NSView {
        if #available(macOS 26.0, *) {
            let glassView = NSGlassEffectView()
            glassView.cornerRadius = cornerRadius
            glassView.tintColor = tintColor
            glassView.style = .regular
            return glassView
        }

        let effectView = NSVisualEffectView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = cornerRadius
        return effectView
    }
}
