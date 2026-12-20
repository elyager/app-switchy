import AppKit
import SwiftUI

struct SRGBColor: Equatable, Sendable {
    let r: Double
    let g: Double
    let b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = min(max(r, 0), 1)
        self.g = min(max(g, 0), 1)
        self.b = min(max(b, 0), 1)
    }

    init?(nsColor: NSColor) {
        guard let converted = nsColor.usingColorSpace(.sRGB) else { return nil }
        self.init(
            r: Double(converted.redComponent),
            g: Double(converted.greenComponent),
            b: Double(converted.blueComponent)
        )
    }

    var color: Color {
        Color(red: r, green: g, blue: b)
    }

    func nsColor(alpha: Double = 1.0) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: min(max(alpha, 0), 1))
    }

    /// WCAG 2.1 relative luminance in sRGB.
    var relativeLuminance: Double {
        0.2126 * Self.linearize(r) + 0.7152 * Self.linearize(g) + 0.0722 * Self.linearize(b)
    }

    /// WCAG 2.1 contrast ratio between two opaque colors (range 1.0...21.0).
    func contrastRatio(with other: SRGBColor) -> Double {
        let l1 = max(relativeLuminance, other.relativeLuminance)
        let l2 = min(relativeLuminance, other.relativeLuminance)
        return (l1 + 0.05) / (l2 + 0.05)
    }

    /// Standard alpha compositing (`self` at `alpha` over opaque `background`).
    func composited(alpha: Double, over background: SRGBColor) -> SRGBColor {
        let a = min(max(alpha, 0), 1)
        return SRGBColor(
            r: r * a + background.r * (1 - a),
            g: g * a + background.g * (1 - a),
            b: b * a + background.b * (1 - a)
        )
    }

    func blended(toward target: SRGBColor, amount: Double) -> SRGBColor {
        let t = min(max(amount, 0), 1)
        return SRGBColor(
            r: r + (target.r - r) * t,
            g: g + (target.g - g) * t,
            b: b + (target.b - b) * t
        )
    }

    private static func linearize(_ channel: Double) -> Double {
        channel <= 0.04045 ? (channel / 12.92) : pow((channel + 0.055) / 1.055, 2.4)
    }
}

/// Accessibility-safe color palette derived from an application icon for a specific
/// color scheme and contrast setting.
struct AdaptiveAppAccent: Equatable, Sendable {
    let tileFillRGB: SRGBColor
    let tileFillAlpha: Double
    let tileBorderRGB: SRGBColor
    let tileBorderAlpha: Double
    let panelTintRGB: SRGBColor?
    let panelTintAlpha: Double
    let panelBorderRGB: SRGBColor

    var tileFillColor: Color {
        tileFillRGB.color.opacity(tileFillAlpha)
    }

    var tileBorderColor: Color {
        tileBorderRGB.color.opacity(tileBorderAlpha)
    }

    var panelTintNSColor: NSColor? {
        guard let panelTintRGB, panelTintAlpha > 0 else { return nil }
        return panelTintRGB.nsColor(alpha: panelTintAlpha)
    }

    var panelBorderColor: Color {
        panelBorderRGB.color
    }
}

@MainActor
enum AppIconColorExtractor {
    private static var cache: [String: SRGBColor] = [:]
    private static let maxCacheEntries = 128

    /// Reference panel surfaces and primary text colors used to enforce WCAG contrast.
    static func referenceColors(for colorScheme: ColorScheme) -> (
        nominalBackdrop: SRGBColor,
        conservativeBackdrop: SRGBColor,
        primaryText: SRGBColor
    ) {
        switch colorScheme {
        case .dark:
            return (
                nominalBackdrop: SRGBColor(r: 0.13, g: 0.13, b: 0.15),
                conservativeBackdrop: SRGBColor(r: 0.20, g: 0.20, b: 0.22),
                primaryText: SRGBColor(r: 0.96, g: 0.96, b: 0.98)
            )
        case .light:
            return (
                nominalBackdrop: SRGBColor(r: 0.93, g: 0.93, b: 0.95),
                conservativeBackdrop: SRGBColor(r: 0.85, g: 0.85, b: 0.88),
                primaryText: SRGBColor(r: 0.08, g: 0.08, b: 0.10)
            )
        @unknown default:
            return (
                nominalBackdrop: SRGBColor(r: 0.13, g: 0.13, b: 0.15),
                conservativeBackdrop: SRGBColor(r: 0.20, g: 0.20, b: 0.22),
                primaryText: SRGBColor(r: 0.96, g: 0.96, b: 0.98)
            )
        }
    }

    /// Returns a cached dominant vibrant RGB color for the candidate's icon,
    /// falling back to the system control accent color for monochrome/empty icons.
    static func dominantColor(for candidate: AppCandidate) -> SRGBColor {
        if let cached = cache[candidate.id] {
            return cached
        }
        let extracted = extractDominantColor(from: candidate.icon) ?? systemFallbackAccent()
        if cache.count >= maxCacheEntries {
            cache.removeAll(keepingCapacity: true)
        }
        cache[candidate.id] = extracted
        return extracted
    }

    static func clearCache() {
        cache.removeAll(keepingCapacity: true)
    }

    /// Samples a `16×16` sRGB bitmap of `image` and computes a vibrancy-weighted
    /// average of the dominant chromatic color. Returns `nil` for monochrome/blank icons.
    static func extractDominantColor(from image: NSImage) -> SRGBColor? {
        let dimension = 16
        guard image.size.width > 0, image.size.height > 0,
              let rep = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: dimension,
                  pixelsHigh: dimension,
                  bitsPerSample: 8,
                  samplesPerPixel: 4,
                  hasAlpha: true,
                  isPlanar: false,
                  colorSpaceName: .calibratedRGB,
                  bytesPerRow: dimension * 4,
                  bitsPerPixel: 32
              ) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current = context
        context?.imageInterpolation = .high
        image.draw(
            in: NSRect(x: 0, y: 0, width: dimension, height: dimension),
            from: .zero,
            operation: .copy,
            fraction: 1.0
        )
        NSGraphicsContext.restoreGraphicsState()

        // Bucket chromatic pixels into 12 hue sectors so multi-colored icons pick
        // their true dominant hue instead of averaging opposite hues into muddy grey.
        struct HueBucket {
            var rSum: Double = 0
            var gSum: Double = 0
            var bSum: Double = 0
            var weightSum: Double = 0
        }

        let bucketCount = 12
        var buckets = Array(repeating: HueBucket(), count: bucketCount)

        for y in 1..<(dimension - 1) {
            for x in 1..<(dimension - 1) {
                guard let nsColor = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let alpha = Double(nsColor.alphaComponent)
                guard alpha >= 0.65 else { continue }

                let r = Double(nsColor.redComponent)
                let g = Double(nsColor.greenComponent)
                let b = Double(nsColor.blueComponent)
                let maxC = max(r, g, b)
                let minC = min(r, g, b)
                let delta = maxC - minC
                let saturation = maxC > 0 ? (delta / maxC) : 0
                let brightness = maxC

                // Skip near-neutral greys, pure whites, and near-blacks.
                guard saturation >= 0.22, brightness >= 0.16 else { continue }
                // Skip washed-out near-white pastels unless moderately saturated.
                if brightness > 0.94 && saturation < 0.30 { continue }

                var hue: Double = 0
                if delta > 0 {
                    if maxC == r {
                        hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
                    } else if maxC == g {
                        hue = ((b - r) / delta) + 2
                    } else {
                        hue = ((r - g) / delta) + 4
                    }
                    hue /= 6.0
                    if hue < 0 { hue += 1.0 }
                }

                let vibrancyWeight = saturation * saturation * (0.4 + 0.6 * brightness) * alpha
                let index = min(Int(hue * Double(bucketCount)), bucketCount - 1)
                buckets[index].rSum += r * vibrancyWeight
                buckets[index].gSum += g * vibrancyWeight
                buckets[index].bSum += b * vibrancyWeight
                buckets[index].weightSum += vibrancyWeight
            }
        }

        guard let winner = buckets.max(by: { $0.weightSum < $1.weightSum }),
              winner.weightSum >= 0.35 else {
            return nil
        }

        return SRGBColor(
            r: winner.rSum / winner.weightSum,
            g: winner.gSum / winner.weightSum,
            b: winner.bSum / winner.weightSum
        )
    }

    /// Builds an accessibility-safe `AdaptiveAppAccent` from a base RGB color,
    /// guaranteeing WCAG contrast ratios for both selected-tile text and UI borders
    /// across light/dark modes and standard/increased contrast.
    static func adaptiveAccent(
        from base: SRGBColor,
        colorScheme: ColorScheme,
        increasedContrast: Bool,
        reduceTransparency: Bool = false
    ) -> AdaptiveAppAccent {
        let refs = referenceColors(for: colorScheme)
        let isDark = (colorScheme == .dark)

        // 1. Selected tile fill: must keep primary text >= 4.5:1 (AA) in standard mode
        //    and >= 7.0:1 (AAA) in Increased Contrast, even on conservative glass backdrops.
        let minTextContrast: Double = increasedContrast ? 7.2 : 5.2
        let tileAlpha: Double
        if increasedContrast {
            tileAlpha = isDark ? 0.34 : 0.24
        } else if reduceTransparency {
            tileAlpha = isDark ? 0.30 : 0.20
        } else {
            tileAlpha = isDark ? 0.28 : 0.19
        }

        let safeAnchor = isDark ? SRGBColor(r: 0.04, g: 0.04, b: 0.06) : SRGBColor(r: 0.98, g: 0.98, b: 1.0)
        var adjustedFill = base
        for step in 0...20 {
            let candidate = base.blended(toward: safeAnchor, amount: Double(step) * 0.05)
            let overNominal = candidate.composited(alpha: tileAlpha, over: refs.nominalBackdrop)
            let overConservative = candidate.composited(alpha: tileAlpha, over: refs.conservativeBackdrop)
            let nominalRatio = overNominal.contrastRatio(with: refs.primaryText)
            let conservativeRatio = overConservative.contrastRatio(with: refs.primaryText)
            if nominalRatio >= minTextContrast && conservativeRatio >= (increasedContrast ? 7.0 : 4.5) {
                adjustedFill = candidate
                break
            }
            adjustedFill = candidate
        }

        // 2. Selected tile border: WCAG 1.4.11 non-text contrast >= 3.0:1 (standard)
        //    and >= 4.5:1 (increased contrast) against the panel backdrop.
        let minBorderContrast: Double = increasedContrast ? 4.8 : 3.2
        let borderTarget = isDark ? SRGBColor(r: 1.0, g: 1.0, b: 1.0) : SRGBColor(r: 0.05, g: 0.05, b: 0.08)
        let borderAlpha: Double = increasedContrast ? 0.95 : 0.85
        var adjustedBorder = base
        for step in 0...20 {
            let candidate = base.blended(toward: borderTarget, amount: Double(step) * 0.05)
            let overNominal = candidate.composited(alpha: borderAlpha, over: refs.nominalBackdrop)
            let overConservative = candidate.composited(alpha: borderAlpha, over: refs.conservativeBackdrop)
            if overNominal.contrastRatio(with: refs.nominalBackdrop) >= minBorderContrast
                && overConservative.contrastRatio(with: refs.conservativeBackdrop) >= (increasedContrast ? 4.5 : 3.0) {
                adjustedBorder = candidate
                break
            }
            adjustedBorder = candidate
        }

        // 3. Subtle panel glass tint: gentle atmospheric tint in standard mode;
        //    omitted in Increased Contrast so high-contrast boundaries stay crisp.
        let panelTintRGB: SRGBColor? = increasedContrast ? nil : adjustedFill
        let panelTintAlpha: Double = increasedContrast ? 0.0 : (isDark ? 0.11 : 0.08)

        return AdaptiveAppAccent(
            tileFillRGB: adjustedFill,
            tileFillAlpha: tileAlpha,
            tileBorderRGB: adjustedBorder,
            tileBorderAlpha: borderAlpha,
            panelTintRGB: panelTintRGB,
            panelTintAlpha: panelTintAlpha,
            panelBorderRGB: adjustedBorder
        )
    }

    static func systemFallbackAccent() -> SRGBColor {
        SRGBColor(nsColor: .controlAccentColor) ?? SRGBColor(r: 0.22, g: 0.52, b: 0.98)
    }
}
