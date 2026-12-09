import XCTest
@testable import AppSwitchy

final class SwitcherLayoutTests: XCTestCase {
    func testIconStripFitsSmallAndLargeDisplaysWithoutScrolling() {
        for displayWidth: CGFloat in [640, 1280, 1440, 3840] {
            for count in [0, 1, 10, 20, 50, 200] {
                let size = SwitcherLayout.panelSize(candidateCount: count, displayWidth: displayWidth)
                let containerWidth = max(size.width - SwitcherLayout.borderInset * 2, 0)
                let layout = SwitcherLayout(candidateCount: count, containerWidth: containerWidth)
                let availableWidth = max(containerWidth - SwitcherLayout.horizontalPadding * 2, 0)

                XCTAssertLessThanOrEqual(size.width, displayWidth * SwitcherLayout.maxPanelWidthFraction)
                XCTAssertLessThanOrEqual(
                    SwitcherLayout.contentWidth(candidateCount: count) * layout.itemScale,
                    availableWidth + 0.0001
                )
                XCTAssertTrue((0...1).contains(layout.itemScale))
                XCTAssertLessThanOrEqual(layout.iconSize, SwitcherLayout.maxIconSize + 0.0001)
                XCTAssertGreaterThan(size.height, 0)
            }
        }
    }

    func testIconsStayAtMaximumSizeUntilStripExceedsDisplayWidth() {
        let displayWidth: CGFloat = 1440

        let fittingWidth = SwitcherLayout.panelWidth(candidateCount: 4, displayWidth: displayWidth)
        let fittingLayout = SwitcherLayout(
            candidateCount: 4,
            containerWidth: fittingWidth - SwitcherLayout.borderInset * 2
        )
        XCTAssertEqual(fittingLayout.itemScale, 1)
        XCTAssertEqual(fittingLayout.iconSize, SwitcherLayout.maxIconSize)
        XCTAssertFalse(fittingLayout.showsSelectedLabel)

        let crowdedWidth = SwitcherLayout.panelWidth(candidateCount: 15, displayWidth: displayWidth)
        let crowdedLayout = SwitcherLayout(
            candidateCount: 15,
            containerWidth: crowdedWidth - SwitcherLayout.borderInset * 2
        )
        XCTAssertLessThan(crowdedLayout.itemScale, 1)
        XCTAssertLessThan(crowdedLayout.iconSize, SwitcherLayout.maxIconSize)
    }

    func testCrowdedStripUsesReadableUnscaledSelectedAppLabel() {
        for count in [20, 30, 50] {
            let width = SwitcherLayout.panelWidth(candidateCount: count, displayWidth: 1440)
            let layout = SwitcherLayout(candidateCount: count, containerWidth: width - 2)

            XCTAssertTrue(layout.showsSelectedLabel)
            XCTAssertGreaterThanOrEqual(SwitcherLayout.selectedLabelSize, 12)
        }
    }

    func testUncrowdedStripKeepsInlineLabelsAtFullSize() {
        let width = SwitcherLayout.panelWidth(candidateCount: 3, displayWidth: 1440)
        let layout = SwitcherLayout(candidateCount: 3, containerWidth: width - 2)

        XCTAssertEqual(layout.itemScale, 1)
        XCTAssertEqual(layout.iconSize, SwitcherLayout.maxIconSize)
        XCTAssertEqual(layout.inlineLabelSize, SwitcherLayout.inlineLabelSize)
        XCTAssertFalse(layout.showsSelectedLabel)
    }

    func testAnInlineLabelIsNeverShownBelowMinimumReadableSize() {
        for count in 1...100 {
            let layout = SwitcherLayout(candidateCount: count, containerWidth: 900)
            if !layout.showsSelectedLabel {
                XCTAssertGreaterThanOrEqual(
                    layout.inlineLabelSize,
                    SwitcherLayout.minimumInlineLabelSize
                )
            }
        }
    }

    func testEmptyOrZeroWidthLayoutStaysFinite() {
        let empty = SwitcherLayout(candidateCount: 0, containerWidth: 0)
        let crowded = SwitcherLayout(candidateCount: 3, containerWidth: 0)

        XCTAssertEqual(empty.itemScale, 1)
        XCTAssertFalse(empty.showsSelectedLabel)
        XCTAssertEqual(crowded.itemScale, 0)
        XCTAssertTrue(crowded.showsSelectedLabel)
    }
}
