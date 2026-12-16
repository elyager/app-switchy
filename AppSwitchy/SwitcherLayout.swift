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

    static let filterBarHeight: CGFloat = 34
    static let submenuRowHeight: CGFloat = 30
    static let submenuHeaderHeight: CGFloat = 24
    static let maxVisibleSubmenuRows = 6

    let itemScale: CGFloat
    let iconSize: CGFloat
    let itemWidth: CGFloat
    let itemSpacing: CGFloat
    let inlineLabelSize: CGFloat
    let inlineLabelWidth: CGFloat
    let showsSelectedLabel: Bool
    let showsInlineLabels: Bool
    let tileVerticalPadding: CGFloat
    let tileHorizontalPadding: CGFloat
    let tileCornerRadius: CGFloat
    let iconLabelSpacing: CGFloat
    let panelHeight: CGFloat

    init(
        candidateCount: Int,
        containerWidth: CGFloat,
        iconSizePreset: IconSizePreset = .medium,
        labelDisplayMode: LabelDisplayMode = .automatic,
        hasFilterBar: Bool = false,
        submenuRowCount: Int = 0,
        hasWindowCountDots: Bool = false
    ) {
        let targetMaxIcon = iconSizePreset.maxIconSize
        let targetItemWidth = targetMaxIcon + Self.itemHorizontalChrome
        let naturalWidth = Self.contentWidth(candidateCount: candidateCount, iconSizePreset: iconSizePreset)
        let availableWidth = max(containerWidth - Self.horizontalPadding * 2, 0)
        let scale: CGFloat = naturalWidth > 0 ? min(1, availableWidth / naturalWidth) : 1

        let effectiveIconSize = targetMaxIcon * scale
        let effectiveItemWidth = targetItemWidth * scale
        let labelScale = min(1, effectiveItemWidth / Self.baseItemWidth)
        let effectiveInlineLabelSize = Self.inlineLabelSize * labelScale

        let showsSelected: Bool
        let showsInline: Bool
        switch labelDisplayMode {
        case .automatic:
            showsSelected = candidateCount > 0 && effectiveInlineLabelSize < Self.minimumInlineLabelSize
            showsInline = !showsSelected
        case .always:
            showsSelected = false
            showsInline = true
        case .selectedOnly:
            showsSelected = candidateCount > 0
            showsInline = false
        }

        let iconRatio = effectiveIconSize / Self.baseIconSize
        let verticalTilePadding = 10 * min(1.2, max(0, iconRatio))
        let horizontalTilePadding = 6 * scale
        let spacingBetweenIconAndLabel = 7 * labelScale

        let tileHeight: CGFloat
        let bottomLabelExtra: CGFloat
        if candidateCount == 0 {
            tileHeight = 56
            bottomLabelExtra = 0
        } else if !showsInline {
            tileHeight = max(effectiveIconSize + verticalTilePadding * 2, 44)
            bottomLabelExtra = showsSelected ? (8 + ceil(Self.selectedLabelSize * 1.4)) : 0
        } else {
            let labelHeight = ceil(max(effectiveInlineLabelSize, 9) * 1.35)
            tileHeight = effectiveIconSize + spacingBetweenIconAndLabel + labelHeight + verticalTilePadding * 2
            bottomLabelExtra = 0
        }

        let dotsExtra: CGFloat = hasWindowCountDots ? 10 : 0
        let filterExtra: CGFloat = hasFilterBar ? (Self.filterBarHeight + 8) : 0
        let visibleRows = min(submenuRowCount, Self.maxVisibleSubmenuRows)
        let submenuExtra: CGFloat = visibleRows > 0
            ? (10 + Self.submenuHeaderHeight + CGFloat(visibleRows) * Self.submenuRowHeight + 8)
            : 0

        self.itemScale = scale
        self.iconSize = effectiveIconSize
        self.itemWidth = effectiveItemWidth
        self.itemSpacing = Self.itemSpacing * scale
        self.inlineLabelSize = labelDisplayMode == .always
            ? max(effectiveInlineLabelSize, 9)
            : effectiveInlineLabelSize
        self.inlineLabelWidth = max(effectiveItemWidth - horizontalTilePadding * 2, 0)
        self.showsSelectedLabel = showsSelected
        self.showsInlineLabels = showsInline
        self.tileVerticalPadding = verticalTilePadding
        self.tileHorizontalPadding = horizontalTilePadding
        self.tileCornerRadius = min(22, max(0, 18 * iconRatio))
        self.iconLabelSpacing = spacingBetweenIconAndLabel
        self.panelHeight = tileHeight + dotsExtra + bottomLabelExtra + filterExtra + submenuExtra
            + Self.verticalPadding * 2 + Self.borderInset * 2 + 8
    }

    static func contentWidth(candidateCount: Int, iconSizePreset: IconSizePreset = .medium) -> CGFloat {
        let count = max(candidateCount, 0)
        let targetItemWidth = iconSizePreset.maxIconSize + itemHorizontalChrome
        return CGFloat(count) * targetItemWidth + CGFloat(max(count - 1, 0)) * itemSpacing
    }

    static func panelWidth(
        candidateCount: Int,
        displayWidth: CGFloat,
        iconSizePreset: IconSizePreset = .medium,
        hasSubmenu: Bool = false,
        hasFilterBar: Bool = false
    ) -> CGFloat {
        let naturalWidth = contentWidth(candidateCount: candidateCount, iconSizePreset: iconSizePreset)
            + horizontalPadding * 2 + borderInset * 2
        let minWidth: CGFloat = (hasSubmenu || hasFilterBar) ? 340 : 220
        return min(max(naturalWidth, minWidth), max(displayWidth, 0) * maxPanelWidthFraction)
    }

    static func panelSize(
        candidateCount: Int,
        displayWidth: CGFloat,
        iconSizePreset: IconSizePreset = .medium,
        labelDisplayMode: LabelDisplayMode = .automatic,
        hasFilterBar: Bool = false,
        submenuRowCount: Int = 0,
        hasWindowCountDots: Bool = false
    ) -> CGSize {
        let width = panelWidth(
            candidateCount: candidateCount,
            displayWidth: displayWidth,
            iconSizePreset: iconSizePreset,
            hasSubmenu: submenuRowCount > 0,
            hasFilterBar: hasFilterBar
        )
        let layout = SwitcherLayout(
            candidateCount: candidateCount,
            containerWidth: max(width - borderInset * 2, 0),
            iconSizePreset: iconSizePreset,
            labelDisplayMode: labelDisplayMode,
            hasFilterBar: hasFilterBar,
            submenuRowCount: submenuRowCount,
            hasWindowCountDots: hasWindowCountDots
        )
        return CGSize(width: width, height: layout.panelHeight)
    }

    static func panelOrigin(
        size: CGSize,
        screenFrame: CGRect,
        visibleFrame: CGRect,
        position: PanelPosition,
        pointerLocation: NSPoint
    ) -> NSPoint {
        switch position {
        case .center:
            return NSPoint(
                x: screenFrame.midX - size.width / 2,
                y: screenFrame.midY - size.height / 2
            )
        case .nearPointer:
            let margin: CGFloat = 12
            let rawX = pointerLocation.x - size.width / 2
            let rawY = pointerLocation.y - size.height / 2
            let minX = visibleFrame.minX + margin
            let maxX = max(minX, visibleFrame.maxX - size.width - margin)
            let minY = visibleFrame.minY + margin
            let maxY = max(minY, visibleFrame.maxY - size.height - margin)
            return NSPoint(
                x: min(max(rawX, minX), maxX),
                y: min(max(rawY, minY), maxY)
            )
        }
    }
}
