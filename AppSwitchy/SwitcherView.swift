import AppKit
import SwiftUI

@MainActor
@Observable
final class SwitcherViewModel {
    var candidates: [AppCandidate] = []
    var selectedIndex = 0
    var onHoverCandidate: (String) -> Void = { _ in }
    var onActivateCandidate: (String) -> Void = { _ in }

    var selectedCandidate: AppCandidate? {
        candidates.indices.contains(selectedIndex) ? candidates[selectedIndex] : nil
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
            let itemScale = layout.itemScale

            VStack(spacing: 8) {
                HStack(spacing: SwitcherLayout.itemSpacing * itemScale) {
                    ForEach(Array(model.candidates.enumerated()), id: \.element.id) { index, candidate in
                        let candidateID = candidate.id
                        let isSelected = index == model.selectedIndex

                        candidateView(
                            candidate,
                            selected: isSelected,
                            scale: itemScale,
                            showsInlineLabel: !layout.showsSelectedLabel
                        )
                        .contentShape(
                            RoundedRectangle(cornerRadius: 18 * itemScale, style: .continuous)
                        )
                        .onHover { isHovering in
                            if isHovering {
                                model.onHoverCandidate(candidateID)
                            }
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
            .padding(.vertical, 16)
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
        scale: CGFloat,
        showsInlineLabel: Bool
    ) -> some View {
        VStack(spacing: 7 * scale) {
            Image(nsImage: candidate.icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 68 * scale, height: 68 * scale)
                .shadow(color: .black.opacity(selected ? 0.24 : 0.16), radius: 5, y: 2)

            if showsInlineLabel {
                Text(candidate.name)
                    .font(
                        .system(
                            size: SwitcherLayout.inlineLabelSize * scale,
                            weight: selected ? .semibold : .medium,
                            design: .rounded
                        )
                    )
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: 96 * scale)
            }
        }
        .padding(.vertical, 10 * scale)
        .padding(.horizontal, 6 * scale)
        .frame(width: SwitcherLayout.itemWidth * scale)
        .frame(minHeight: showsInlineLabel ? nil : 44)
        .background {
            if selected {
                TahoeGlassSurface(
                    cornerRadius: 18 * scale,
                    tintColor: NSColor.controlAccentColor.withAlphaComponent(contrast == .increased ? 0.35 : 0.22)
                )
            } else {
                RoundedRectangle(cornerRadius: 18 * scale, style: .continuous)
                    .fill(.white.opacity(0.035))
            }
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 18 * scale, style: .continuous)
                    .strokeBorder(
                        contrast == .increased ? Color.primary : .white.opacity(0.28),
                        lineWidth: contrast == .increased ? 2 : 1
                    )
            }
        }
        .background(PointingHandCursorView())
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

private struct PointingHandCursorView: NSViewRepresentable {
    func makeNSView(context: Context) -> CursorView {
        CursorView()
    }

    func updateNSView(_ nsView: CursorView, context: Context) {}

    final class CursorView: NSView {
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .pointingHand)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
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
            glassView.cornerRadius = cornerRadius
            glassView.tintColor = tintColor
            glassView.style = .regular
        } else if let effectView = nsView as? NSVisualEffectView {
            effectView.material = .hudWindow
            effectView.blendingMode = .behindWindow
            effectView.state = .active
            effectView.layer?.cornerRadius = cornerRadius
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
