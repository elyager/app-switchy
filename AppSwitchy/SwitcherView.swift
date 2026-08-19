import AppKit
import SwiftUI

@MainActor
@Observable
final class SwitcherViewModel {
    var candidates: [AppCandidate] = []
    var selectedIndex = 0
    var itemScale: CGFloat = 1
    var onHoverCandidate: (String) -> Void = { _ in }
    var onActivateCandidate: (String) -> Void = { _ in }

    var selectedID: String? {
        candidates.indices.contains(selectedIndex) ? candidates[selectedIndex].id : nil
    }
}

struct SwitcherView: View {
    @Bindable var model: SwitcherViewModel

    private let panelCornerRadius: CGFloat = 26

    var body: some View {
        GeometryReader { proxy in
            let candidateCount = model.candidates.count
            let naturalContentWidth = CGFloat(candidateCount) * 108
                + CGFloat(max(candidateCount - 1, 0)) * 6
            let availableContentWidth = max(proxy.size.width - 36, 0)
            let geometryScale = naturalContentWidth > 0
                ? min(1, availableContentWidth / naturalContentWidth)
                : 1
            let itemScale = min(model.itemScale, geometryScale)

            HStack(spacing: 6 * itemScale) {
                ForEach(Array(model.candidates.enumerated()), id: \.element.id) { index, candidate in
                    candidateView(
                        candidate,
                        selected: index == model.selectedIndex,
                        scale: itemScale
                    )
                        .contentShape(
                            RoundedRectangle(cornerRadius: 18 * itemScale, style: .continuous)
                        )
                        .onHover { isHovering in
                            if isHovering {
                                model.onHoverCandidate(candidate.id)
                            }
                        }
                        .onTapGesture {
                            model.onActivateCandidate(candidate.id)
                        }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
        .background {
            TahoeGlassSurface(cornerRadius: panelCornerRadius)
        }
        .overlay {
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
        .clipShape(RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous))
        .padding(1)
    }

    private func candidateView(
        _ candidate: AppCandidate,
        selected: Bool,
        scale: CGFloat
    ) -> some View {
        VStack(spacing: 7 * scale) {
            Image(nsImage: candidate.icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 68 * scale, height: 68 * scale)
                .shadow(color: .black.opacity(selected ? 0.24 : 0.16), radius: 5, y: 2)

            Text(candidate.name)
                .font(
                    .system(
                        size: 12 * scale,
                        weight: selected ? .semibold : .medium,
                        design: .rounded
                    )
                )
                .foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 96 * scale)
        }
        .padding(.vertical, 10 * scale)
        .padding(.horizontal, 6 * scale)
        .frame(width: 108 * scale)
        .background {
            if selected {
                TahoeGlassSurface(
                    cornerRadius: 18 * scale,
                    tintColor: NSColor.controlAccentColor.withAlphaComponent(0.22)
                )
            } else {
                RoundedRectangle(cornerRadius: 18 * scale, style: .continuous)
                    .fill(.white.opacity(0.035))
            }
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 18 * scale, style: .continuous)
                    .strokeBorder(.white.opacity(0.28), lineWidth: 1)
            }
        }
        .scaleEffect(selected ? 1 : 0.96)
        .animation(.snappy(duration: 0.2), value: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(candidate.name)
        .accessibilityValue(selected ? "Selected" : "")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityAction {
            model.onActivateCandidate(candidate.id)
        }
    }
}

private struct TahoeGlassSurface: NSViewRepresentable {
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
