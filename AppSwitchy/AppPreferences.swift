import Foundation
import Observation

@MainActor
@Observable
final class AppPreferences {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var onChange: (() -> Void)?

    var fallbackShortcut: FallbackShortcut {
        didSet {
            defaults.set(fallbackShortcut.rawValue, forKey: Keys.fallbackShortcut)
            onChange?()
        }
    }

    var displayScope: DisplayScope {
        didSet {
            defaults.set(displayScope.rawValue, forKey: Keys.displayScope)
            onChange?()
        }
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
    }

    private enum Keys {
        static let fallbackShortcut = "fallbackShortcut"
        static let displayScope = "displayScope"
    }
}
