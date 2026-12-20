import AppKit
import SwiftUI
import XCTest
@testable import AppSwitchy

@MainActor
final class AppIconColorExtractorTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppIconColorExtractor.clearCache()
    }

    func testExtractsDominantHueFromVibrantIcons() {
        let blueIcon = solidIcon(NSColor(srgbRed: 0.12, green: 0.48, blue: 0.96, alpha: 1))
        let blue = AppIconColorExtractor.extractDominantColor(from: blueIcon)
        XCTAssertNotNil(blue)
        if let blue {
            XCTAssertGreaterThan(blue.b, blue.r + 0.4)
            XCTAssertGreaterThan(blue.b, blue.g + 0.2)
        }

        let greenIcon = solidIcon(NSColor(srgbRed: 0.16, green: 0.84, blue: 0.34, alpha: 1))
        let green = AppIconColorExtractor.extractDominantColor(from: greenIcon)
        XCTAssertNotNil(green)
        if let green {
            XCTAssertGreaterThan(green.g, green.r + 0.4)
            XCTAssertGreaterThan(green.g, green.b + 0.3)
        }

        let yellowIcon = solidIcon(NSColor(srgbRed: 0.98, green: 0.82, blue: 0.12, alpha: 1))
        let yellow = AppIconColorExtractor.extractDominantColor(from: yellowIcon)
        XCTAssertNotNil(yellow)
        if let yellow {
            XCTAssertGreaterThan(yellow.r, 0.75)
            XCTAssertGreaterThan(yellow.g, 0.65)
            XCTAssertLessThan(yellow.b, 0.35)
        }
    }

    func testMonochromeAndEmptyIconsReturnNilForGracefulSystemFallback() {
        let greyIcon = solidIcon(NSColor(srgbRed: 0.45, green: 0.45, blue: 0.45, alpha: 1))
        XCTAssertNil(AppIconColorExtractor.extractDominantColor(from: greyIcon))

        let blackIcon = solidIcon(NSColor(srgbRed: 0.08, green: 0.08, blue: 0.08, alpha: 1))
        XCTAssertNil(AppIconColorExtractor.extractDominantColor(from: blackIcon))

        let whiteIcon = solidIcon(NSColor(srgbRed: 0.96, green: 0.96, blue: 0.96, alpha: 1))
        XCTAssertNil(AppIconColorExtractor.extractDominantColor(from: whiteIcon))

        let emptyIcon = NSImage(size: .zero)
        XCTAssertNil(AppIconColorExtractor.extractDominantColor(from: emptyIcon))
    }

    func testAdaptiveAccentMeetsWCAGContrastAcrossExtremeColorsAndModes() {
        let stressColors: [SRGBColor] = [
            SRGBColor(r: 1.0, g: 0.93, b: 0.0),   // Bright yellow (worst-case dark mode text contrast)
            SRGBColor(r: 0.0, g: 1.0, b: 1.0),    // Neon cyan
            SRGBColor(r: 1.0, g: 1.0, b: 1.0),    // Pure white
            SRGBColor(r: 0.0, g: 0.0, b: 0.0),    // Pure black
            SRGBColor(r: 0.03, g: 0.06, b: 0.25), // Deep navy (worst-case light mode text contrast)
            SRGBColor(r: 0.98, g: 0.20, b: 0.32), // Vibrant red/pink
            SRGBColor(r: 0.14, g: 0.86, b: 0.38), // Vibrant green
            SRGBColor(r: 0.56, g: 0.28, b: 0.98), // Vibrant purple
        ]

        for scheme in [ColorScheme.dark, ColorScheme.light] {
            let refs = AppIconColorExtractor.referenceColors(for: scheme)
            for increasedContrast in [false, true] {
                let minTextContrast: Double = increasedContrast ? 7.0 : 4.5
                let minBorderContrast: Double = increasedContrast ? 4.5 : 3.0

                for base in stressColors {
                    let accent = AppIconColorExtractor.adaptiveAccent(
                        from: base,
                        colorScheme: scheme,
                        increasedContrast: increasedContrast
                    )

                    let tileOverNominal = accent.tileFillRGB.composited(
                        alpha: accent.tileFillAlpha,
                        over: refs.nominalBackdrop
                    )
                    let tileOverConservative = accent.tileFillRGB.composited(
                        alpha: accent.tileFillAlpha,
                        over: refs.conservativeBackdrop
                    )

                    XCTAssertGreaterThanOrEqual(
                        tileOverNominal.contrastRatio(with: refs.primaryText),
                        minTextContrast,
                        "Text contrast over nominal backdrop failed for \(base) in \(scheme) increasedContrast=\(increasedContrast)"
                    )
                    XCTAssertGreaterThanOrEqual(
                        tileOverConservative.contrastRatio(with: refs.primaryText),
                        minTextContrast,
                        "Text contrast over conservative backdrop failed for \(base) in \(scheme) increasedContrast=\(increasedContrast)"
                    )

                    let borderOverNominal = accent.tileBorderRGB.composited(
                        alpha: accent.tileBorderAlpha,
                        over: refs.nominalBackdrop
                    )
                    let borderOverConservative = accent.tileBorderRGB.composited(
                        alpha: accent.tileBorderAlpha,
                        over: refs.conservativeBackdrop
                    )

                    XCTAssertGreaterThanOrEqual(
                        borderOverNominal.contrastRatio(with: refs.nominalBackdrop),
                        minBorderContrast,
                        "Border contrast over nominal backdrop failed for \(base) in \(scheme) increasedContrast=\(increasedContrast)"
                    )
                    XCTAssertGreaterThanOrEqual(
                        borderOverConservative.contrastRatio(with: refs.conservativeBackdrop),
                        minBorderContrast,
                        "Border contrast over conservative backdrop failed for \(base) in \(scheme) increasedContrast=\(increasedContrast)"
                    )

                    if increasedContrast {
                        XCTAssertNil(accent.panelTintRGB)
                        XCTAssertEqual(accent.panelTintAlpha, 0)
                    } else {
                        XCTAssertNotNil(accent.panelTintRGB)
                        XCTAssertGreaterThan(accent.panelTintAlpha, 0)
                    }
                }
            }
        }
    }

    private func solidIcon(_ color: NSColor) -> NSImage {
        let size = NSSize(width: 64, height: 64)
        let image = NSImage(size: size)
        image.lockFocus()
        color.setFill()
        NSBezierPath(roundedRect: NSRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4), xRadius: 14, yRadius: 14).fill()
        image.unlockFocus()
        return image
    }
}
