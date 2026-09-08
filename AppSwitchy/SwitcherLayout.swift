import Foundation

struct SwitcherLayout {
    static let itemWidth: CGFloat = 108
    static let itemSpacing: CGFloat = 6
    static let horizontalPadding: CGFloat = 18
    static let borderInset: CGFloat = 1
    static let panelHeight: CGFloat = 154
    static let inlineLabelSize: CGFloat = 12
    static let minimumInlineLabelSize: CGFloat = 10
    static let selectedLabelSize: CGFloat = 13

    let itemScale: CGFloat
    let showsSelectedLabel: Bool

    init(candidateCount: Int, containerWidth: CGFloat) {
        let naturalWidth = Self.contentWidth(candidateCount: candidateCount)
        let availableWidth = max(containerWidth - Self.horizontalPadding * 2, 0)
        itemScale = naturalWidth > 0 ? min(1, availableWidth / naturalWidth) : 1
        showsSelectedLabel = candidateCount > 0
            && Self.inlineLabelSize * itemScale < Self.minimumInlineLabelSize
    }

    static func contentWidth(candidateCount: Int) -> CGFloat {
        let count = max(candidateCount, 0)
        return CGFloat(count) * itemWidth + CGFloat(max(count - 1, 0)) * itemSpacing
    }

    static func panelWidth(candidateCount: Int, displayWidth: CGFloat) -> CGFloat {
        let naturalWidth = contentWidth(candidateCount: candidateCount)
            + horizontalPadding * 2 + borderInset * 2
        return min(max(naturalWidth, 220), max(displayWidth, 0) * 0.8)
    }
}
