import XCTest
@testable import AppSwitchy

final class SwitcherLayoutTests: XCTestCase {
    func testIconStripFitsSmallAndLargeDisplaysWithoutScrolling() {
        for displayWidth: CGFloat in [640, 1280, 1440, 3840] {
            for count in [0, 1, 10, 20, 50, 200] {
                let width = SwitcherLayout.panelWidth(candidateCount: count, displayWidth: displayWidth)
                let containerWidth = width - SwitcherLayout.borderInset * 2
                let layout = SwitcherLayout(candidateCount: count, containerWidth: containerWidth)
                let availableWidth = max(containerWidth - SwitcherLayout.horizontalPadding * 2, 0)

                XCTAssertLessThanOrEqual(width, displayWidth * 0.8)
                XCTAssertLessThanOrEqual(
                    SwitcherLayout.contentWidth(candidateCount: count) * layout.itemScale,
                    availableWidth + 0.0001
                )
                XCTAssertTrue((0...1).contains(layout.itemScale))
            }
        }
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
        XCTAssertFalse(layout.showsSelectedLabel)
    }

    func testAnInlineLabelIsNeverShownBelowMinimumReadableSize() {
        for count in 1...100 {
            let layout = SwitcherLayout(candidateCount: count, containerWidth: 900)
            if !layout.showsSelectedLabel {
                XCTAssertGreaterThanOrEqual(
                    SwitcherLayout.inlineLabelSize * layout.itemScale,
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
