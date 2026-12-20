import AppKit
import SwiftUI

@MainActor
@Observable
final class SwitcherViewModel {
    static let hoverActivationMovementThreshold: CGFloat = 3

    var candidates: [AppCandidate] = []
    var selectedIndex = 0
    var filterQuery = ""
    var expandedWindows: [AppWindowInfo] = []
    var selectedWindowIndex: Int?
    var hoveredCandidateID: String?
    var iconSizePreset: IconSizePreset = .medium
    var labelDisplayMode: LabelDisplayMode = .automatic
    var showWindowCountBadges = true
    var showNotificationBadges = true
    var onHoverCandidate: (String) -> Void = { _ in }
    var onActivateCandidate: (String) -> Void = { _ in }
    var onActivateWindow: (String) -> Void = { _ in }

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
        filterQuery = ""
        expandedWindows = []
        selectedWindowIndex = nil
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    private let panelCornerRadius: CGFloat = 26

    private var selectedAccent: AdaptiveAppAccent {
        let baseRGB = model.selectedCandidate.map(AppIconColorExtractor.dominantColor(for:))
            ?? AppIconColorExtractor.systemFallbackAccent()
        return AppIconColorExtractor.adaptiveAccent(
            from: baseRGB,
            colorScheme: colorScheme,
            increasedContrast: contrast == .increased,
            reduceTransparency: reduceTransparency
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let accent = selectedAccent
            let hasWindowCountDots = model.showWindowCountBadges
                && model.candidates.contains { $0.windowCount > 1 }
            let layout = SwitcherLayout(
                candidateCount: model.candidates.count,
                containerWidth: proxy.size.width,
                iconSizePreset: model.iconSizePreset,
                labelDisplayMode: model.labelDisplayMode,
                hasFilterBar: !model.filterQuery.isEmpty,
                submenuRowCount: model.expandedWindows.count,
                hasWindowCountDots: hasWindowCountDots
            )

            VStack(spacing: 8) {
                if !model.filterQuery.isEmpty {
                    filterBarView
                }

                if model.candidates.isEmpty {
                    Text("No matching apps")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                } else {
                    HStack(spacing: layout.itemSpacing) {
                        ForEach(Array(model.candidates.enumerated()), id: \.element.id) { index, candidate in
                            let candidateID = candidate.id
                            let isSelected = index == model.selectedIndex

                            candidateView(
                                candidate,
                                selected: isSelected,
                                accent: accent,
                                layout: layout,
                                reservesDotRow: hasWindowCountDots && layout.iconSize >= 32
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
                }

                if layout.showsSelectedLabel, let selected = model.selectedCandidate {
                    Text(selected.name)
                        .font(.system(size: SwitcherLayout.selectedLabelSize, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }

                if !model.expandedWindows.isEmpty {
                    windowSubmenuView(accent: accent)
                }
            }
            .padding(.horizontal, SwitcherLayout.horizontalPadding)
            .padding(.vertical, SwitcherLayout.verticalPadding)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background {
            TahoeGlassSurface(
                cornerRadius: panelCornerRadius,
                tintColor: selectedAccent.panelTintNSColor
            )
        }
        .overlay {
            if contrast == .increased {
                RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                    .strokeBorder(.primary, lineWidth: 1.5)
            } else {
                RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                selectedAccent.panelBorderColor.opacity(0.42),
                                .white.opacity(0.18),
                                selectedAccent.panelBorderColor.opacity(0.22)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous))
        .padding(SwitcherLayout.borderInset)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: selectedAccent)
    }

    private var filterBarView: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text(model.filterQuery)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .lineLimit(1)
            Spacer()
            Text("\(model.candidates.count)")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(height: SwitcherLayout.filterBarHeight - 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.primary.opacity(contrast == .increased ? 0.14 : 0.08))
        )
    }

    private func windowSubmenuView(accent: AdaptiveAppAccent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Divider()
                .padding(.bottom, 2)
            HStack {
                Text("Windows")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("↑↓ navigate • release to switch")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
            .frame(height: SwitcherLayout.submenuHeaderHeight - 4)
            .padding(.horizontal, 6)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(model.expandedWindows.enumerated()), id: \.element.id) { index, window in
                        let isWindowSelected = index == model.selectedWindowIndex
                        HStack(spacing: 8) {
                            Image(systemName: window.isMinimized ? "macwindow.badge.minus" : "macwindow")
                                .font(.system(size: 11))
                                .foregroundStyle(isWindowSelected ? .primary : .secondary)
                            Text(window.title)
                                .font(.system(size: 12, weight: isWindowSelected ? .semibold : .regular, design: .rounded))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            if window.isMinimized {
                                Text("Minimized")
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(height: SwitcherLayout.submenuRowHeight - 2)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isWindowSelected ? accent.tileFillColor : .clear)
                        )
                        .overlay {
                            if isWindowSelected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(
                                        accent.tileBorderColor.opacity(contrast == .increased ? 1.0 : 0.65),
                                        lineWidth: contrast == .increased ? 1.5 : 1
                                    )
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            model.onActivateWindow(window.id)
                        }
                    }
                }
            }
            .frame(maxHeight: CGFloat(min(model.expandedWindows.count, SwitcherLayout.maxVisibleSubmenuRows)) * SwitcherLayout.submenuRowHeight)
        }
    }

    private func candidateView(
        _ candidate: AppCandidate,
        selected: Bool,
        accent: AdaptiveAppAccent,
        layout: SwitcherLayout,
        reservesDotRow: Bool
    ) -> some View {
        let showsInlineLabel = layout.showsInlineLabels
        let badgeScale = max(0.75, min(1.15, layout.iconSize / 68))

        return VStack(spacing: reservesDotRow ? max(4, layout.iconLabelSpacing - 2) : layout.iconLabelSpacing) {
            ZStack {
                Image(nsImage: candidate.icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: layout.iconSize, height: layout.iconSize)
                    .shadow(color: .black.opacity(selected ? 0.24 : 0.16), radius: 5, y: 2)
                    .opacity(candidate.isMinimizedOrHidden ? 0.52 : 1)
            }
            .frame(width: layout.iconSize, height: layout.iconSize)
            .overlay(alignment: .topTrailing) {
                if model.showNotificationBadges,
                   let badge = candidate.badgeLabel,
                   !badge.isEmpty,
                   layout.iconSize >= 32 {
                    Text(badge)
                        .font(.system(size: 10 * badgeScale, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 5 * badgeScale)
                        .padding(.vertical, 1.5 * badgeScale)
                        .background(Capsule(style: .continuous).fill(Color.red))
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .offset(x: 3, y: -2)
                }
            }

            if reservesDotRow {
                windowCountDotsView(
                    count: candidate.windowCount,
                    selected: selected,
                    scale: badgeScale
                )
                .frame(height: 6 * badgeScale)
            }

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
                    .opacity(candidate.isMinimizedOrHidden ? 0.65 : 1)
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
                .fill(selected ? accent.tileFillColor : .white.opacity(0.035))
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: layout.tileCornerRadius, style: .continuous)
                    .strokeBorder(
                        accent.tileBorderColor,
                        lineWidth: contrast == .increased ? 2 : 1.25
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

    @ViewBuilder
    private func windowCountDotsView(count: Int, selected: Bool, scale: CGFloat) -> some View {
        if count > 1 {
            let dotCount = min(count, 4)
            let dotSize = max(3.5, 4.5 * scale)
            let opacity = selected ? 0.90 : 0.55
            HStack(spacing: max(2.5, 3.5 * scale)) {
                ForEach(0..<dotCount, id: \.self) { _ in
                    Circle()
                        .fill(.primary.opacity(opacity))
                        .frame(width: dotSize, height: dotSize)
                }
                if count > 4 {
                    Text("+")
                        .font(.system(size: max(7.5, 8.5 * scale), weight: .bold, design: .rounded))
                        .foregroundStyle(.primary.opacity(opacity))
                        .offset(y: -0.5)
                }
            }
        } else {
            Color.clear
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
