import Foundation

struct SwitcherLayout {
    static let maxIconSize: CGFloat = 120
    static let baseIconSize: CGFloat = 68
    static let baseItemWidth: CGFloat = 108
    static let itemHorizontalChrome: CGFloat = 40
    static let itemWidth: CGFloat = maxIconSize + itemHorizontalChrome
    static let itemSpacing: CGFloat = 6
    static let horizontalPadding: CGFloat = 18
    static let verticalPadding: CGFloat = 16
    static let borderInset: CGFloat = 1
    static let maxPanelWidthFraction: CGFloat = 0.8
    static let inlineLabelSize: CGFloat = 12
    static let minimumInlineLabelSize: CGFloat = 10
    static let selectedLabelSize: CGFloat = 13

    let itemScale: CGFloat
    let iconSize: CGFloat
    let itemWidth: CGFloat
    let itemSpacing: CGFloat
    let inlineLabelSize: CGFloat
    let inlineLabelWidth: CGFloat
    let showsSelectedLabel: Bool
    let tileVerticalPadding: CGFloat
    let tileHorizontalPadding: CGFloat
    let tileCornerRadius: CGFloat
    let iconLabelSpacing: CGFloat
    let panelHeight: CGFloat

    init(candidateCount: Int, containerWidth: CGFloat) {
        let naturalWidth = Self.contentWidth(candidateCount: candidateCount)
        let availableWidth = max(containerWidth - Self.horizontalPadding * 2, 0)
        let scale: CGFloat = naturalWidth > 0 ? min(1, availableWidth / naturalWidth) : 1

        let effectiveIconSize = Self.maxIconSize * scale
        let effectiveItemWidth = Self.itemWidth * scale
        let labelScale = min(1, effectiveItemWidth / Self.baseItemWidth)
        let effectiveInlineLabelSize = Self.inlineLabelSize * labelScale
        let showsSelected = candidateCount > 0 && effectiveInlineLabelSize < Self.minimumInlineLabelSize
        let iconRatio = effectiveIconSize / Self.baseIconSize
        let verticalTilePadding = 10 * min(1.2, max(0, iconRatio))
        let horizontalTilePadding = 6 * scale
        let spacingBetweenIconAndLabel = 7 * labelScale

        let tileHeight: CGFloat
        let bottomLabelExtra: CGFloat
        if showsSelected {
            tileHeight = max(effectiveIconSize + verticalTilePadding * 2, 44)
            bottomLabelExtra = 8 + ceil(Self.selectedLabelSize * 1.4)
        } else {
            let labelHeight = ceil(effectiveInlineLabelSize * 1.35)
            tileHeight = effectiveIconSize + spacingBetweenIconAndLabel + labelHeight + verticalTilePadding * 2
            bottomLabelExtra = 0
        }

        self.itemScale = scale
        self.iconSize = effectiveIconSize
        self.itemWidth = effectiveItemWidth
        self.itemSpacing = Self.itemSpacing * scale
        self.inlineLabelSize = effectiveInlineLabelSize
        self.inlineLabelWidth = max(effectiveItemWidth - horizontalTilePadding * 2, 0)
        self.showsSelectedLabel = showsSelected
        self.tileVerticalPadding = verticalTilePadding
        self.tileHorizontalPadding = horizontalTilePadding
        self.tileCornerRadius = min(22, max(0, 18 * iconRatio))
        self.iconLabelSpacing = spacingBetweenIconAndLabel
        self.panelHeight = tileHeight + bottomLabelExtra + Self.verticalPadding * 2 + Self.borderInset * 2 + 8
    }

    static func contentWidth(candidateCount: Int) -> CGFloat {
        let count = max(candidateCount, 0)
        return CGFloat(count) * itemWidth + CGFloat(max(count - 1, 0)) * itemSpacing
    }

    static func panelWidth(candidateCount: Int, displayWidth: CGFloat) -> CGFloat {
        let naturalWidth = contentWidth(candidateCount: candidateCount)
            + horizontalPadding * 2 + borderInset * 2
        return min(max(naturalWidth, 220), max(displayWidth, 0) * maxPanelWidthFraction)
    }

    static func panelSize(candidateCount: Int, displayWidth: CGFloat) -> CGSize {
        let width = panelWidth(candidateCount: candidateCount, displayWidth: displayWidth)
        let layout = SwitcherLayout(
            candidateCount: candidateCount,
            containerWidth: max(width - borderInset * 2, 0)
        )
        return CGSize(width: width, height: layout.panelHeight)
    }
}
