import AppKit
import CoreGraphics
import XCTest
@testable import AppSwitchy

@MainActor
final class EnhancementFeatureTests: XCTestCase {
    // MARK: - Preferences

    func testNewAppearanceAndBehaviorPreferencesPersist() {
        let suiteName = "EnhancementFeatureTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = AppPreferences(defaults: defaults)
        XCTAssertTrue(prefs.showWindowCountBadges)
        XCTAssertTrue(prefs.showNotificationBadges)
        XCTAssertTrue(prefs.enableWindowSubmenu)
        XCTAssertFalse(prefs.includeMinimizedAndHidden)
        XCTAssertEqual(prefs.iconSizePreset, .medium)
        XCTAssertEqual(prefs.labelDisplayMode, .automatic)
        XCTAssertEqual(prefs.panelPosition, .center)
        XCTAssertFalse(prefs.hasCompletedOnboarding)
        XCTAssertTrue(prefs.automaticallyCheckForUpdates)

        prefs.showWindowCountBadges = false
        prefs.showNotificationBadges = false
        prefs.enableWindowSubmenu = false
        prefs.includeMinimizedAndHidden = true
        prefs.iconSizePreset = .large
        prefs.labelDisplayMode = .selectedOnly
        prefs.panelPosition = .nearPointer
        prefs.hasCompletedOnboarding = true
        prefs.automaticallyCheckForUpdates = false

        let reloaded = AppPreferences(defaults: defaults)
        XCTAssertFalse(reloaded.showWindowCountBadges)
        XCTAssertFalse(reloaded.showNotificationBadges)
        XCTAssertFalse(reloaded.enableWindowSubmenu)
        XCTAssertTrue(reloaded.includeMinimizedAndHidden)
        XCTAssertEqual(reloaded.iconSizePreset, .large)
        XCTAssertEqual(reloaded.labelDisplayMode, .selectedOnly)
        XCTAssertEqual(reloaded.panelPosition, .nearPointer)
        XCTAssertTrue(reloaded.hasCompletedOnboarding)
        XCTAssertFalse(reloaded.automaticallyCheckForUpdates)
    }

    // MARK: - Window Count, Badges, and Minimized/Hidden Discovery

    func testDiscoveryCountsMultipleWindowsAttachesBadgesAndIncludesDimmedApps() {
        let suiteName = "EnhancementFeatureTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = RecentApplicationStore(defaults: defaults)

        let badgeProvider = StubBadgeProvider(badges: ["com.example.mail": "5", "HiddenApp": "•"])
        let hiddenApp = AppCandidate(
            id: "com.example.hidden",
            bundleIdentifier: "com.example.hidden",
            pid: 99,
            name: "HiddenApp",
            icon: NSImage(size: NSSize(width: 32, height: 32)),
            frontmostWindowRank: Int.max,
            windowCount: 0,
            isMinimizedOrHidden: true
        )

        let service = WindowDiscoveryService(
            recentStore: store,
            badgeProvider: badgeProvider,
            resolveCandidate: { window in
                let id = window.ownerPID == 2 ? "com.example.mail" : "com.example.safari"
                let name = window.ownerPID == 2 ? "Mail" : "Safari"
                return AppCandidate(
                    id: id,
                    bundleIdentifier: id,
                    pid: window.ownerPID,
                    name: name,
                    icon: NSImage(size: NSSize(width: 32, height: 32)),
                    frontmostWindowRank: window.rank
                )
            },
            hiddenOrMinimizedAppsProvider: { _, _ in [hiddenApp] }
        )

        let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let snapshots = [
            WindowSnapshot(ownerPID: 2, ownerName: "Mail", layer: 0, alpha: 1, bounds: CGRect(x: 10, y: 10, width: 400, height: 300), isOnScreen: true, rank: 0),
            WindowSnapshot(ownerPID: 2, ownerName: "Mail", layer: 0, alpha: 1, bounds: CGRect(x: 50, y: 50, width: 400, height: 300), isOnScreen: true, rank: 1),
            WindowSnapshot(ownerPID: 3, ownerName: "Safari", layer: 0, alpha: 1, bounds: CGRect(x: 10, y: 10, width: 400, height: 300), isOnScreen: true, rank: 2)
        ]

        let result = service.candidates(
            from: snapshots,
            ownPID: 1,
            displayBounds: [display],
            badges: badgeProvider.badgeLabelsByBundleIDAndName(),
            includeMinimizedAndHidden: true
        )

        XCTAssertEqual(result.map(\.id), ["com.example.mail", "com.example.safari", "com.example.hidden"])
        XCTAssertEqual(result[0].windowCount, 2)
        XCTAssertEqual(result[0].badgeLabel, "5")
        XCTAssertFalse(result[0].isMinimizedOrHidden)
        XCTAssertEqual(result[1].windowCount, 1)
        XCTAssertNil(result[1].badgeLabel)
        XCTAssertTrue(result[2].isMinimizedOrHidden)
        XCTAssertEqual(result[2].badgeLabel, "•")
    }

    // MARK: - Keyboard Quick-Jump, Filter, and Submenu Actions

    func testInterpreterHandlesFilterAndSubmenuKeysWhileActive() {
        var interpreter = KeyboardGestureInterpreter(fallbackShortcut: .commandTab)

        // Start gesture with Cmd+Tab
        XCTAssertEqual(
            interpreter.handle(KeyboardInput(type: .keyDown, keyCode: 48, flags: .maskCommand)),
            .cycle(.forward)
        )
        XCTAssertEqual(
            interpreter.handle(KeyboardInput(type: .keyUp, keyCode: 48, flags: .maskCommand)),
            .suppress
        )

        // Letter 's' (keyCode 1) & Backspace (keyCode 51)
        XCTAssertEqual(
            interpreter.handle(KeyboardInput(type: .keyDown, keyCode: 1, flags: .maskCommand, character: "S")),
            .filterCharacter("s")
        )
        XCTAssertEqual(
            interpreter.handle(KeyboardInput(type: .keyDown, keyCode: 51, flags: .maskCommand)),
            .filterBackspace
        )

        // Down / Up / Left / Right arrows
        XCTAssertEqual(
            interpreter.handle(KeyboardInput(type: .keyDown, keyCode: 125, flags: .maskCommand)),
            .submenuDown
        )
        XCTAssertEqual(
            interpreter.handle(KeyboardInput(type: .keyDown, keyCode: 126, flags: .maskCommand)),
            .submenuUp
        )
        XCTAssertEqual(
            interpreter.handle(KeyboardInput(type: .keyDown, keyCode: 123, flags: .maskCommand)),
            .cycle(.backward)
        )
        XCTAssertEqual(
            interpreter.handle(KeyboardInput(type: .keyDown, keyCode: 124, flags: .maskCommand)),
            .cycle(.forward)
        )
    }

    // MARK: - State Machine Filtering & Submenu

    func testStateMachineFiltersByPrefixSubstringAndFuzzyAndResetsOnBackspace() {
        let state = SwitcherStateMachine()
        let apps = [
            makeCandidate("xcode", name: "Xcode", pid: 10),
            makeCandidate("safari", name: "Safari", pid: 11),
            makeCandidate("slack", name: "Slack", pid: 12),
            makeCandidate("messages", name: "Messages", pid: 13)
        ]

        XCTAssertTrue(state.begin(candidates: apps, currentApplicationID: "xcode", direction: .forward))
        XCTAssertEqual(state.selectedCandidate?.id, "safari")

        state.appendFilterCharacter("s")
        XCTAssertEqual(state.candidates.map(\.id), ["safari", "slack", "messages"])

        state.appendFilterCharacter("l")
        XCTAssertEqual(state.candidates.map(\.id), ["slack"])
        XCTAssertEqual(state.selectedCandidate?.id, "slack")

        state.backspaceFilter()
        XCTAssertEqual(state.candidates.map(\.id), ["safari", "slack", "messages"])

        state.backspaceFilter()
        XCTAssertEqual(state.candidates.count, 4)
    }

    func testCoordinatorWindowSubmenuRaise() {
        let apps = [
            makeCandidate("one", name: "One", pid: 100),
            makeCandidate("two", name: "Two", pid: 101),
            makeCandidate("three", name: "Three", pid: 102)
        ]
        let discovery = StubDiscovery(result: apps)
        let activation = StubActivation()
        let panel = StubPanel()
        let windowService = StubWindowMenuService(windows: [
            AppWindowInfo(id: "101:0", pid: 101, index: 0, title: "Docs", isMinimized: false),
            AppWindowInfo(id: "101:1", pid: 101, index: 1, title: "Settings", isMinimized: false)
        ])

        let coordinator = SwitcherCoordinator(
            discovery: discovery,
            activation: activation,
            presentation: panel,
            windowListing: windowService,
            windowRaising: windowService,
            currentApplicationID: { "one" },
            cancelInput: {}
        )

        // Open submenu on "two", move down to second window, commit -> raises window
        coordinator.cycle(.forward, scope: .allVisible, screen: nil)
        coordinator.navigateSubmenu(.forward, enabled: true)
        XCTAssertEqual(panel.expandedWindows.count, 2)
        XCTAssertEqual(panel.selectedWindowIndex, 0)

        coordinator.navigateSubmenu(.forward, enabled: true)
        XCTAssertEqual(panel.selectedWindowIndex, 1)

        coordinator.commit()
        XCTAssertEqual(windowService.raisedWindows.map(\.id), ["101:1"])
        XCTAssertFalse(panel.visible)
    }

    // MARK: - Layout Presets & Positioning

    func testLayoutSupportsPresetsLabelModesAndNearPointerClamping() {
        let small = SwitcherLayout(candidateCount: 3, containerWidth: 800, iconSizePreset: .small)
        let large = SwitcherLayout(candidateCount: 3, containerWidth: 800, iconSizePreset: .large)
        XCTAssertLessThan(small.iconSize, large.iconSize)

        let selectedOnly = SwitcherLayout(candidateCount: 3, containerWidth: 800, labelDisplayMode: .selectedOnly)
        XCTAssertTrue(selectedOnly.showsSelectedLabel)
        XCTAssertFalse(selectedOnly.showsInlineLabels)

        let always = SwitcherLayout(candidateCount: 20, containerWidth: 800, labelDisplayMode: .always)
        XCTAssertFalse(always.showsSelectedLabel)
        XCTAssertTrue(always.showsInlineLabels)

        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = SwitcherLayout.panelOrigin(
            size: CGSize(width: 400, height: 180),
            screenFrame: screenFrame,
            visibleFrame: screenFrame,
            position: .nearPointer,
            pointerLocation: NSPoint(x: 1435, y: 895)
        )
        XCTAssertLessThanOrEqual(origin.x + 400, screenFrame.maxX)
        XCTAssertLessThanOrEqual(origin.y + 180, screenFrame.maxY)
    }

    // MARK: - Sparkle Appcast Updater

    func testUpdateServiceParsesSparkleAppcastAndDetectsNewerVersion() async {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
          <channel>
            <item>
              <sparkle:shortVersionString>1.2.0</sparkle:shortVersionString>
              <sparkle:version>12</sparkle:version>
              <sparkle:releaseNotesLink>https://example.com/notes</sparkle:releaseNotesLink>
              <enclosure url="https://example.com/App-Switchy-1.2.0.dmg" type="application/octet-stream" />
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let service = UpdateService(
            feedURL: URL(string: "https://example.com/appcast.xml")!,
            currentVersion: "1.0.0",
            fetchData: { _ in data },
            openURL: { _ in }
        )

        await service.checkForUpdates(userInitiated: true)
        XCTAssertEqual(
            service.state,
            .available(
                AppUpdateInfo(
                    version: "1.2.0",
                    build: "12",
                    downloadURL: URL(string: "https://example.com/App-Switchy-1.2.0.dmg")!,
                    releaseNotesURL: URL(string: "https://example.com/notes")!
                )
            )
        )

        let upToDateService = UpdateService(
            feedURL: URL(string: "https://example.com/appcast.xml")!,
            currentVersion: "1.2.0",
            fetchData: { _ in data },
            openURL: { _ in }
        )
        await upToDateService.checkForUpdates(userInitiated: true)
        XCTAssertEqual(upToDateService.state, .upToDate(currentVersion: "1.2.0"))
    }

    func testRepositoryAppcastFeedParsesValidLatestItem() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let appcastURL = repoRoot.appendingPathComponent("docs/appcast.xml")
        let data = try Data(contentsOf: appcastURL)
        let items = SparkleAppcastParser.parse(data)

        let latest = try XCTUnwrap(items.first)
        XCTAssertFalse(latest.version.isEmpty)
        let build = try XCTUnwrap(latest.build)
        XCTAssertNotNil(Int(build))
        XCTAssertEqual(
            latest.downloadURL.absoluteString,
            "https://github.com/elyager/app-switchy/releases/download/v\(latest.version)/App-Switchy-\(latest.version).dmg"
        )
    }

    func testIgnoredVisibleAndHiddenAppsDoNotLeakIntoDimmedCandidates() {
        let suiteName = "EnhancementFeatureTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = RecentApplicationStore(defaults: defaults)

        let visibleIgnored = makeCandidate("com.example.overlay", name: "Overlay", pid: 2)
        let hiddenIgnored = AppCandidate(
            id: "com.example.helper",
            bundleIdentifier: "com.example.helper",
            pid: 98,
            name: "Helper",
            icon: NSImage(size: NSSize(width: 32, height: 32)),
            frontmostWindowRank: Int.max,
            isMinimizedOrHidden: true
        )
        let hiddenAllowed = AppCandidate(
            id: "com.example.notes",
            bundleIdentifier: "com.example.notes",
            pid: 99,
            name: "Notes",
            icon: NSImage(size: NSSize(width: 32, height: 32)),
            frontmostWindowRank: Int.max,
            isMinimizedOrHidden: true
        )

        var capturedExcludedIDs: Set<String> = []
        let service = WindowDiscoveryService(
            recentStore: store,
            resolveCandidate: { window in
                if window.ownerPID == 2 { return visibleIgnored }
                return self.makeCandidate("com.example.mail", name: "Mail", pid: window.ownerPID)
            },
            hiddenOrMinimizedAppsProvider: { excludedIDs, _ in
                capturedExcludedIDs = excludedIDs
                // Even if the provider stubbornly returns visibleIgnored and hiddenIgnored,
                // WindowDiscoveryService must filter both out.
                return [visibleIgnored, hiddenIgnored, hiddenAllowed]
            }
        )

        let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let snapshots = [
            WindowSnapshot(ownerPID: 2, ownerName: "Overlay", layer: 0, alpha: 1, bounds: CGRect(x: 10, y: 10, width: 400, height: 300), isOnScreen: true, rank: 0),
            WindowSnapshot(ownerPID: 3, ownerName: "Mail", layer: 0, alpha: 1, bounds: CGRect(x: 10, y: 10, width: 400, height: 300), isOnScreen: true, rank: 1),
        ]

        let result = service.candidates(
            from: snapshots,
            ownPID: 1,
            displayBounds: [display],
            includeMinimizedAndHidden: true,
            ignoredBundleIdentifiers: ["com.example.overlay", "com.example.helper"]
        )

        XCTAssertTrue(capturedExcludedIDs.contains("com.example.overlay"))
        XCTAssertTrue(capturedExcludedIDs.contains("com.example.helper"))
        XCTAssertEqual(result.map(\.id), ["com.example.mail", "com.example.notes"])
    }

    // MARK: - Test Doubles

    private func makeCandidate(_ id: String, name: String, pid: pid_t) -> AppCandidate {
        AppCandidate(
            id: id,
            bundleIdentifier: id,
            pid: pid,
            name: name,
            icon: NSImage(size: NSSize(width: 32, height: 32)),
            frontmostWindowRank: 0
        )
    }

    private final class StubBadgeProvider: DockBadgeProviding {
        let badges: [String: String]
        init(badges: [String: String]) { self.badges = badges }
        func badgeLabelsByBundleIDAndName() -> [String: String] { badges }
    }

    private final class StubDiscovery: WindowDiscovering {
        let result: [AppCandidate]
        init(result: [AppCandidate]) { self.result = result }
        func candidates(scope: DisplayScope, switcherScreen: NSScreen?) -> [AppCandidate] { result }
    }

    private final class StubActivation: ApplicationActivating {
        var requests: [String] = []
        func activate(_ candidate: AppCandidate) -> Bool {
            requests.append(candidate.id)
            return true
        }
    }

    private final class StubPanel: SwitcherPresenting {
        var visible = false
        var expandedWindows: [AppWindowInfo] = []
        var selectedWindowIndex: Int?
        func show(candidates: [AppCandidate], selectedIndex: Int, on screen: NSScreen?) -> Bool {
            visible = true
            return true
        }
        func update(candidates: [AppCandidate], selectedIndex: Int) {}
        func update(
            candidates: [AppCandidate],
            selectedIndex: Int,
            filterQuery: String,
            expandedWindows: [AppWindowInfo],
            selectedWindowIndex: Int?
        ) {
            self.expandedWindows = expandedWindows
            self.selectedWindowIndex = selectedWindowIndex
        }
        func hide() { visible = false }
    }

    private final class StubWindowMenuService: AppWindowListing, AppWindowRaising {
        let windows: [AppWindowInfo]
        var raisedWindows: [AppWindowInfo] = []
        init(windows: [AppWindowInfo]) { self.windows = windows }
        func windows(for candidate: AppCandidate) -> [AppWindowInfo] { windows }
        func raiseWindow(_ window: AppWindowInfo) -> Bool {
            raisedWindows.append(window)
            return true
        }
    }
}
