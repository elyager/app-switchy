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

    private enum Keys {
        static let fallbackShortcut = "fallbackShortcut"
        static let displayScope = "displayScope"
        static let holdRepeatInitialDelayMs = "holdRepeatInitialDelayMs"
        static let holdRepeatIntervalMs = "holdRepeatIntervalMs"
    }
}
