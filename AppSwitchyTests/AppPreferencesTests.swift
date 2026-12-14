import XCTest
@testable import AppSwitchy

@MainActor
final class AppPreferencesTests: XCTestCase {
    func testLegacyOptionTabMigratesAndPersistsCommandTab() {
        withDefaults { defaults in
            defaults.set("optionTab", forKey: "fallbackShortcut")

            let preferences = AppPreferences(defaults: defaults)

            XCTAssertEqual(preferences.fallbackShortcut, .commandTab)
            XCTAssertEqual(defaults.string(forKey: "fallbackShortcut"), "commandTab")
        }
    }

    func testEachSupportedStoredShortcutIsPreserved() {
        withDefaults { defaults in
            for shortcut in FallbackShortcut.allCases {
                defaults.set(shortcut.rawValue, forKey: "fallbackShortcut")
                XCTAssertEqual(AppPreferences(defaults: defaults).fallbackShortcut, shortcut)
            }
        }
    }

    func testInvalidStoredValuesUseDefaults() {
        withDefaults { defaults in
            defaults.set("unknown", forKey: "fallbackShortcut")
            defaults.set("unknown", forKey: "displayScope")

            let preferences = AppPreferences(defaults: defaults)

            XCTAssertEqual(preferences.fallbackShortcut, .commandTab)
            XCTAssertEqual(preferences.displayScope, .allVisible)
        }
    }

    func testChangesPersistAndNotifyOnlyWhenValueChanges() {
        withDefaults { defaults in
            let preferences = AppPreferences(defaults: defaults)
            var changes = 0
            preferences.onChange = { changes += 1 }

            preferences.fallbackShortcut = .commandTab
            preferences.displayScope = .allVisible
            XCTAssertEqual(changes, 0)

            preferences.fallbackShortcut = .controlSpace
            preferences.displayScope = .switcherDisplay
            XCTAssertEqual(changes, 2)
            XCTAssertEqual(defaults.string(forKey: "fallbackShortcut"), "controlSpace")
            XCTAssertEqual(defaults.string(forKey: "displayScope"), "switcherDisplay")

            let reloaded = AppPreferences(defaults: defaults)
            XCTAssertEqual(reloaded.fallbackShortcut, .controlSpace)
            XCTAssertEqual(reloaded.displayScope, .switcherDisplay)
        }
    }

    func testSettingsInstructionsUseConfiguredShortcutInBothModes() {
        withDefaults { defaults in
            let preferences = AppPreferences(defaults: defaults)
            let permissions = PermissionService(
                readAccessibilityTrust: { true },
                readLoginItemStatus: { .notRegistered }
            )
            let model = SettingsViewModel(preferences: preferences, permissions: permissions)

            for shortcut in FallbackShortcut.allCases {
                preferences.fallbackShortcut = shortcut
                permissions.setEventTapHealthy(true)
                XCTAssertTrue(model.shortcutInstructions.hasPrefix("\(shortcut.title) opens"))

                permissions.setEventTapHealthy(false)
                permissions.setFallbackStatus(isRegistered: true, error: nil)
                XCTAssertTrue(model.shortcutInstructions.hasPrefix("\(shortcut.title) opens"))
                XCTAssertTrue(model.shortcutInstructions.contains("basic mode"))
            }
        }
    }

    func testHoldRepeatTimingPersistsClampsAndResets() {
        withDefaults { defaults in
            let preferences = AppPreferences(defaults: defaults)
            XCTAssertEqual(preferences.holdRepeatInitialDelayMs, HoldRepeatTiming.defaultInitialDelayMs)
            XCTAssertEqual(preferences.holdRepeatIntervalMs, HoldRepeatTiming.defaultIntervalMs)

            preferences.holdRepeatInitialDelayMs = 999
            preferences.holdRepeatIntervalMs = 1
            XCTAssertEqual(preferences.holdRepeatInitialDelayMs, HoldRepeatTiming.initialDelayRange.upperBound)
            XCTAssertEqual(preferences.holdRepeatIntervalMs, HoldRepeatTiming.intervalRange.lowerBound)

            preferences.holdRepeatInitialDelayMs = 240
            preferences.holdRepeatIntervalMs = 125
            let reloaded = AppPreferences(defaults: defaults)
            XCTAssertEqual(reloaded.holdRepeatInitialDelayMs, 240)
            XCTAssertEqual(reloaded.holdRepeatIntervalMs, 125)

            reloaded.resetHoldRepeatTiming()
            XCTAssertEqual(reloaded.holdRepeatInitialDelayMs, HoldRepeatTiming.defaultInitialDelayMs)
            XCTAssertEqual(reloaded.holdRepeatIntervalMs, HoldRepeatTiming.defaultIntervalMs)
        }
    }

    func testIgnoredBundleIdentifiersPersistTrimDeduplicateWithoutTriggeringOnChange() {
        withDefaults { defaults in
            let preferences = AppPreferences(defaults: defaults)
            var onChangeCalls = 0
            preferences.onChange = { onChangeCalls += 1 }

            XCTAssertTrue(preferences.ignoredBundleIdentifiers.isEmpty)
            XCTAssertFalse(preferences.addIgnoredBundleIdentifier("   "))
            XCTAssertTrue(preferences.addIgnoredBundleIdentifier("  com.example.Overlay  "))
            XCTAssertFalse(preferences.addIgnoredBundleIdentifier("com.example.Overlay"))
            XCTAssertTrue(preferences.addIgnoredBundleIdentifier("com.example.Helper"))

            // Ignored list mutations must not notify hotkey/scope onChange listeners.
            XCTAssertEqual(onChangeCalls, 0)
            XCTAssertTrue(preferences.isIgnored(bundleIdentifier: "com.example.Overlay"))
            XCTAssertFalse(preferences.isIgnored(bundleIdentifier: nil))
            XCTAssertFalse(preferences.isIgnored(bundleIdentifier: ""))

            let reloaded = AppPreferences(defaults: defaults)
            XCTAssertEqual(
                reloaded.ignoredBundleIdentifiers,
                Set(["com.example.Helper", "com.example.Overlay"])
            )

            reloaded.removeIgnoredBundleIdentifier("  com.example.Overlay ")
            XCTAssertEqual(reloaded.ignoredBundleIdentifiers, Set(["com.example.Helper"]))
        }
    }

    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let suiteName = "AppPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        body(defaults)
    }
}
