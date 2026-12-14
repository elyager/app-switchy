import Foundation
import Observation

@MainActor
@Observable
final class AppPreferences {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var onChange: (() -> Void)?

    var fallbackShortcut: FallbackShortcut {
        didSet {
            guard fallbackShortcut != oldValue else { return }
            defaults.set(fallbackShortcut.rawValue, forKey: Keys.fallbackShortcut)
            onChange?()
        }
    }

    var displayScope: DisplayScope {
        didSet {
            guard displayScope != oldValue else { return }
            defaults.set(displayScope.rawValue, forKey: Keys.displayScope)
            onChange?()
        }
    }

    var showWindowCountBadges: Bool {
        didSet {
            guard showWindowCountBadges != oldValue else { return }
            defaults.set(showWindowCountBadges, forKey: Keys.showWindowCountBadges)
        }
    }

    var showNotificationBadges: Bool {
        didSet {
            guard showNotificationBadges != oldValue else { return }
            defaults.set(showNotificationBadges, forKey: Keys.showNotificationBadges)
        }
    }

    var enableWindowSubmenu: Bool {
        didSet {
            guard enableWindowSubmenu != oldValue else { return }
            defaults.set(enableWindowSubmenu, forKey: Keys.enableWindowSubmenu)
        }
    }

    var includeMinimizedAndHidden: Bool {
        didSet {
            guard includeMinimizedAndHidden != oldValue else { return }
            defaults.set(includeMinimizedAndHidden, forKey: Keys.includeMinimizedAndHidden)
        }
    }

    var iconSizePreset: IconSizePreset {
        didSet {
            guard iconSizePreset != oldValue else { return }
            defaults.set(iconSizePreset.rawValue, forKey: Keys.iconSizePreset)
        }
    }

    var labelDisplayMode: LabelDisplayMode {
        didSet {
            guard labelDisplayMode != oldValue else { return }
            defaults.set(labelDisplayMode.rawValue, forKey: Keys.labelDisplayMode)
        }
    }

    var panelPosition: PanelPosition {
        didSet {
            guard panelPosition != oldValue else { return }
            defaults.set(panelPosition.rawValue, forKey: Keys.panelPosition)
        }
    }

    var hasCompletedOnboarding: Bool {
        didSet {
            guard hasCompletedOnboarding != oldValue else { return }
            defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding)
        }
    }

    var automaticallyCheckForUpdates: Bool {
        didSet {
            guard automaticallyCheckForUpdates != oldValue else { return }
            defaults.set(automaticallyCheckForUpdates, forKey: Keys.automaticallyCheckForUpdates)
        }
    }

    var ignoredBundleIdentifiers: Set<String> {
        didSet {
            let normalized = Self.normalizeBundleIdentifiers(ignoredBundleIdentifiers)
            if normalized != ignoredBundleIdentifiers {
                ignoredBundleIdentifiers = normalized
                return
            }
            guard ignoredBundleIdentifiers != oldValue else { return }
            defaults.set(ignoredBundleIdentifiers.sorted(), forKey: Keys.ignoredBundleIdentifiers)
        }
    }

    var sortedIgnoredBundleIdentifiers: [String] {
        ignoredBundleIdentifiers.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    @discardableResult
    func addIgnoredBundleIdentifier(_ rawIdentifier: String) -> Bool {
        guard let normalized = Self.normalizeBundleIdentifier(rawIdentifier) else {
            return false
        }
        return ignoredBundleIdentifiers.insert(normalized).inserted
    }

    func removeIgnoredBundleIdentifier(_ identifier: String) {
        if let normalized = Self.normalizeBundleIdentifier(identifier) {
            ignoredBundleIdentifiers.remove(normalized)
        } else {
            ignoredBundleIdentifiers.remove(identifier)
        }
    }

    func isIgnored(bundleIdentifier: String?) -> Bool {
        guard let normalized = Self.normalizeBundleIdentifier(bundleIdentifier) else {
            return false
        }
        return ignoredBundleIdentifiers.contains(normalized)
    }

    var holdRepeatInitialDelayMs: Double {
        didSet {
            let clamped = Self.clamp(holdRepeatInitialDelayMs, to: HoldRepeatTiming.initialDelayRange)
            if clamped != holdRepeatInitialDelayMs {
                holdRepeatInitialDelayMs = clamped
                return
            }
            guard holdRepeatInitialDelayMs != oldValue else { return }
            defaults.set(holdRepeatInitialDelayMs, forKey: Keys.holdRepeatInitialDelayMs)
        }
    }

    var holdRepeatIntervalMs: Double {
        didSet {
            let clamped = Self.clamp(holdRepeatIntervalMs, to: HoldRepeatTiming.intervalRange)
            if clamped != holdRepeatIntervalMs {
                holdRepeatIntervalMs = clamped
                return
            }
            guard holdRepeatIntervalMs != oldValue else { return }
            defaults.set(holdRepeatIntervalMs, forKey: Keys.holdRepeatIntervalMs)
        }
    }

    var holdRepeatTiming: (initialDelay: Duration, interval: Duration) {
        (
            initialDelay: .milliseconds(Int(holdRepeatInitialDelayMs.rounded())),
            interval: .milliseconds(Int(holdRepeatIntervalMs.rounded()))
        )
    }

    func resetHoldRepeatTiming() {
        holdRepeatInitialDelayMs = HoldRepeatTiming.defaultInitialDelayMs
        holdRepeatIntervalMs = HoldRepeatTiming.defaultIntervalMs
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedShortcut = defaults.string(forKey: Keys.fallbackShortcut)
        fallbackShortcut = storedShortcut == "optionTab"
            ? .commandTab
            : FallbackShortcut(rawValue: storedShortcut ?? "") ?? .commandTab
        displayScope = DisplayScope(
            rawValue: defaults.string(forKey: Keys.displayScope) ?? ""
        ) ?? .allVisible
        showWindowCountBadges = defaults.object(forKey: Keys.showWindowCountBadges) as? Bool ?? true
        showNotificationBadges = defaults.object(forKey: Keys.showNotificationBadges) as? Bool ?? true
        enableWindowSubmenu = defaults.object(forKey: Keys.enableWindowSubmenu) as? Bool ?? true
        includeMinimizedAndHidden = defaults.object(forKey: Keys.includeMinimizedAndHidden) as? Bool ?? false
        iconSizePreset = IconSizePreset(
            rawValue: defaults.string(forKey: Keys.iconSizePreset) ?? ""
        ) ?? .medium
        labelDisplayMode = LabelDisplayMode(
            rawValue: defaults.string(forKey: Keys.labelDisplayMode) ?? ""
        ) ?? .automatic
        panelPosition = PanelPosition(
            rawValue: defaults.string(forKey: Keys.panelPosition) ?? ""
        ) ?? .center
        hasCompletedOnboarding = defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
        automaticallyCheckForUpdates = defaults.object(forKey: Keys.automaticallyCheckForUpdates) as? Bool ?? true
        ignoredBundleIdentifiers = Self.normalizeBundleIdentifiers(
            defaults.stringArray(forKey: Keys.ignoredBundleIdentifiers) ?? []
        )
        let storedInitialDelay = defaults.object(forKey: Keys.holdRepeatInitialDelayMs) as? Double
        holdRepeatInitialDelayMs = Self.clamp(
            storedInitialDelay ?? HoldRepeatTiming.defaultInitialDelayMs,
            to: HoldRepeatTiming.initialDelayRange
        )
        let storedInterval = defaults.object(forKey: Keys.holdRepeatIntervalMs) as? Double
        holdRepeatIntervalMs = Self.clamp(
            storedInterval ?? HoldRepeatTiming.defaultIntervalMs,
            to: HoldRepeatTiming.intervalRange
        )
        if storedShortcut == "optionTab" {
            defaults.set(fallbackShortcut.rawValue, forKey: Keys.fallbackShortcut)
        }
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private static func normalizeBundleIdentifier(_ rawIdentifier: String?) -> String? {
        guard let rawIdentifier else { return nil }
        let trimmed = rawIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalizeBundleIdentifiers<S: Sequence>(_ rawIdentifiers: S) -> Set<String> where S.Element == String {
        Set(rawIdentifiers.compactMap(normalizeBundleIdentifier))
    }

    private enum Keys {
        static let fallbackShortcut = "fallbackShortcut"
        static let displayScope = "displayScope"
        static let holdRepeatInitialDelayMs = "holdRepeatInitialDelayMs"
        static let holdRepeatIntervalMs = "holdRepeatIntervalMs"
        static let showWindowCountBadges = "showWindowCountBadges"
        static let showNotificationBadges = "showNotificationBadges"
        static let enableWindowSubmenu = "enableWindowSubmenu"
        static let includeMinimizedAndHidden = "includeMinimizedAndHidden"
        static let iconSizePreset = "iconSizePreset"
        static let labelDisplayMode = "labelDisplayMode"
        static let panelPosition = "panelPosition"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let automaticallyCheckForUpdates = "automaticallyCheckForUpdates"
        static let ignoredBundleIdentifiers = "ignoredBundleIdentifiers"
    }
}
