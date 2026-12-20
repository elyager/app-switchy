import AppKit
import XCTest
@testable import AppSwitchy

@MainActor
final class WindowDiscoveryServiceTests: XCTestCase {
    func testResolvesEachEligibleOwnerOnceAndSkipsExcludedWindows() {
        withStore { store in
            var lookups: [pid_t] = []
            let service = WindowDiscoveryService(recentStore: store) { window in
                lookups.append(window.ownerPID)
                return self.candidate(window)
            }
            let result = service.candidates(
                from: [window(pid: 2, layer: 1), window(pid: 1), window(pid: 2, rank: 1),
                       window(pid: 2, rank: 2), window(pid: 3, rank: 3)],
                ownPID: 1, displayBounds: [display]
            )
            XCTAssertEqual(lookups, [2, 3])
            XCTAssertEqual(result.map(\.pid), [2, 3])
            XCTAssertEqual(result.first?.frontmostWindowRank, 1)
        }
    }

    func testOrdersByMRUThenWindowRankAndGroupsApplicationIdentities() {
        withStore { store in
            store.record(identity: "3")
            let service = WindowDiscoveryService(recentStore: store) { window in
                self.candidate(window, identity: window.ownerPID == 4 ? "2" : nil)
            }
            let result = service.candidates(
                from: [window(pid: 2, rank: 0), window(pid: 3, rank: 1),
                       window(pid: 4, rank: 2), window(pid: 5, rank: 3)],
                ownPID: 1, displayBounds: [display]
            )
            XCTAssertEqual(result.map(\.id), ["3", "2", "5"])
            XCTAssertEqual(result[1].pid, 2)
        }
    }

    func testUnavailableOwnerDoesNotAppearOrGetResolvedRepeatedly() {
        withStore { store in
            var lookups = 0
            let service = WindowDiscoveryService(recentStore: store) { _ in
                lookups += 1
                return nil
            }
            let result = service.candidates(from: [window(pid: 2), window(pid: 2)],
                                            ownPID: 1, displayBounds: [display])
            XCTAssertTrue(result.isEmpty)
            XCTAssertEqual(lookups, 1)
        }
    }

    func testIgnoredBundleIDsExcludedFromVisibleDiscoveryWithoutBreakingSinglePIDResolution() {
        withStore { store in
            store.record(identity: "com.example.keep")
            var lookups: [pid_t] = []
            let service = WindowDiscoveryService(recentStore: store) { window in
                lookups.append(window.ownerPID)
                let bundleID = window.ownerPID == 2 ? "com.example.ignored" : "com.example.keep"
                return self.candidate(window, identity: bundleID)
            }

            let result = service.candidates(
                from: [
                    window(pid: 2, rank: 0),
                    window(pid: 2, rank: 1),
                    window(pid: 3, rank: 2),
                ],
                ownPID: 1,
                displayBounds: [display],
                ignoredBundleIdentifiers: ["com.example.ignored"]
            )

            XCTAssertEqual(lookups, [2, 3])
            XCTAssertEqual(result.map(\.id), ["com.example.keep"])
        }
    }

    func testFullScreenSpaceFallsBackToOffSpaceApplicationsInMRUOrder() {
        withStore { store in
            store.record(identity: "4")
            store.record(identity: "3")
            store.record(identity: "2")
            var fallbackCalls = 0
            let service = WindowDiscoveryService(
                recentStore: store,
                resolveCandidate: { window in self.candidate(window) },
                isFullScreenWindowProvider: { _ in true }
            )

            let fullScreenWindow = WindowSnapshot(
                ownerPID: 2,
                ownerName: "Browser",
                layer: 0,
                alpha: 1,
                bounds: CGRect(x: 0, y: 33, width: 1440, height: 867),
                isOnScreen: true,
                rank: 0
            )
            let offSpaceWindows = [
                fullScreenWindow,
                WindowSnapshot(ownerPID: 4, ownerName: "Editor", layer: 0, alpha: 1,
                               bounds: CGRect(x: 50, y: 50, width: 900, height: 600), isOnScreen: false, rank: 1),
                WindowSnapshot(ownerPID: 4, ownerName: "Editor", layer: 0, alpha: 1,
                               bounds: CGRect(x: 0, y: 400, width: 500, height: 500), isOnScreen: false, rank: 2),
                WindowSnapshot(ownerPID: 3, ownerName: "Chat", layer: 0, alpha: 1,
                               bounds: CGRect(x: 80, y: 80, width: 900, height: 600), isOnScreen: false, rank: 3),
                WindowSnapshot(ownerPID: 5, ownerName: "Windowless", layer: 0, alpha: 1,
                               bounds: CGRect(x: 0, y: 400, width: 500, height: 500), isOnScreen: false, rank: 4)
            ]

            let result = service.candidates(
                from: [fullScreenWindow],
                ownPID: 1,
                displayBounds: [display],
                allSpaceSnapshots: {
                    fallbackCalls += 1
                    return offSpaceWindows
                }
            )

            XCTAssertEqual(fallbackCalls, 1)
            XCTAssertEqual(result.map(\.id), ["2", "3", "4"])
            XCTAssertTrue(result.allSatisfy { !$0.isMinimizedOrHidden })
            XCTAssertTrue(result.allSatisfy { $0.windowCount == 1 })
        }
    }

    func testElevatedLayerFullScreenVideoFallsBackToOffSpaceApplications() {
        withStore { store in
            store.record(identity: "3")
            var fallbackCalls = 0
            let service = WindowDiscoveryService(recentStore: store) { window in
                self.candidate(window)
            }

            let videoOverlay = WindowSnapshot(
                ownerPID: 2,
                ownerName: "VideoPlayer",
                layer: 1000,
                alpha: 1,
                bounds: display,
                isOnScreen: true,
                rank: 0
            )
            let offSpaceWindows = [
                WindowSnapshot(ownerPID: 3, ownerName: "Editor", layer: 0, alpha: 1,
                               bounds: CGRect(x: 50, y: 50, width: 900, height: 600), isOnScreen: false, rank: 1)
            ]

            let result = service.candidates(
                from: [videoOverlay],
                ownPID: 1,
                displayBounds: [display],
                allSpaceSnapshots: {
                    fallbackCalls += 1
                    return offSpaceWindows
                }
            )

            XCTAssertEqual(fallbackCalls, 1)
            XCTAssertEqual(result.map(\.id), ["3"])
        }
    }

    func testMaximizedDesktopWindowDoesNotPullInOffSpaceApps() {
        withStore { store in
            var fallbackCalls = 0
            let maximizedBelowMenuBar = WindowSnapshot(
                ownerPID: 2,
                ownerName: "Slack",
                layer: 0,
                alpha: 1,
                bounds: CGRect(x: 0, y: 30, width: 1440, height: 870),
                isOnScreen: true,
                rank: 0
            )
            let offSpaceWindow = WindowSnapshot(
                ownerPID: 3,
                ownerName: "Editor",
                layer: 0,
                alpha: 1,
                bounds: CGRect(x: 50, y: 50, width: 900, height: 600),
                isOnScreen: false,
                rank: 1
            )

            // When AX confirms the window is not native full-screen (even if it fills the display).
            let axFalseService = WindowDiscoveryService(
                recentStore: store,
                resolveCandidate: { window in self.candidate(window) },
                isFullScreenWindowProvider: { _ in false }
            )
            let belowMenuResult = axFalseService.candidates(
                from: [maximizedBelowMenuBar],
                ownPID: 1,
                displayBounds: [display],
                allSpaceSnapshots: {
                    fallbackCalls += 1
                    return [offSpaceWindow]
                }
            )
            XCTAssertEqual(belowMenuResult.map(\.id), ["2"])
            XCTAssertEqual(fallbackCalls, 0)

            let autoHiddenMenuBarMaximized = WindowSnapshot(
                ownerPID: 2,
                ownerName: "Slack",
                layer: 0,
                alpha: 1,
                bounds: display,
                isOnScreen: true,
                rank: 0
            )
            let autoHiddenResult = axFalseService.candidates(
                from: [autoHiddenMenuBarMaximized],
                ownPID: 1,
                displayBounds: [display],
                allSpaceSnapshots: {
                    fallbackCalls += 1
                    return [offSpaceWindow]
                }
            )
            XCTAssertEqual(autoHiddenResult.map(\.id), ["2"])
            XCTAssertEqual(fallbackCalls, 0)

            // Even when AX metadata is unavailable, a window inset below the menu bar
            // must not be mistaken for a full-screen Space.
            let axUnavailableService = WindowDiscoveryService(
                recentStore: store,
                resolveCandidate: { window in self.candidate(window) },
                isFullScreenWindowProvider: { _ in nil }
            )
            let axUnavailableResult = axUnavailableService.candidates(
                from: [maximizedBelowMenuBar],
                ownPID: 1,
                displayBounds: [display],
                allSpaceSnapshots: {
                    fallbackCalls += 1
                    return [offSpaceWindow]
                }
            )
            XCTAssertEqual(axUnavailableResult.map(\.id), ["2"])
            XCTAssertEqual(fallbackCalls, 0)
        }
    }

    func testNonFullScreenSingleWindowAndMultiAppSpaceSkipOffSpaceFallback() {
        withStore { store in
            var fallbackCalls = 0
            let service = WindowDiscoveryService(recentStore: store) { window in
                self.candidate(window)
            }

            let singleNormal = service.candidates(
                from: [window(pid: 2, rank: 0)],
                ownPID: 1,
                displayBounds: [display],
                allSpaceSnapshots: {
                    fallbackCalls += 1
                    return [self.window(pid: 3, rank: 1)]
                }
            )
            XCTAssertEqual(singleNormal.map(\.id), ["2"])
            XCTAssertEqual(fallbackCalls, 0)

            let fullScreenWithSecondApp = service.candidates(
                from: [
                    WindowSnapshot(ownerPID: 2, ownerName: nil, layer: 0, alpha: 1,
                                   bounds: display, isOnScreen: true, rank: 0),
                    window(pid: 3, rank: 1)
                ],
                ownPID: 1,
                displayBounds: [display],
                allSpaceSnapshots: {
                    fallbackCalls += 1
                    return [self.window(pid: 4, rank: 2)]
                }
            )
            XCTAssertEqual(fullScreenWithSecondApp.map(\.id), ["2", "3"])
            XCTAssertEqual(fallbackCalls, 0)
        }
    }

    func testSwitcherPanelConfiguresAboveFullScreenWindowLevelAndSpaceBehavior() {
        let controller = SwitcherPanelController()
        XCTAssertGreaterThan(controller.panelWindowLevel.rawValue, NSWindow.Level.screenSaver.rawValue)
        XCTAssertTrue(controller.panelCollectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(controller.panelCollectionBehavior.contains(.fullScreenAuxiliary))
    }

    func testStandardWindowCountExcludesPopupsAndModalsWithoutQueryingSingleWindowApps() {
        withStore { store in
            var queriedPIDs: [pid_t] = []
            let service = WindowDiscoveryService(
                recentStore: store,
                resolveCandidate: { window in self.candidate(window) },
                standardWindowCountProvider: { pid in
                    queriedPIDs.append(pid)
                    // PID 2 has 1 standard window + 1 modal/popup on screen -> 1
                    // PID 3 has 2 standard windows + 1 popup on screen -> 2
                    return pid == 2 ? 1 : 2
                }
            )

            let result = service.candidates(
                from: [
                    window(pid: 2, rank: 0),
                    window(pid: 2, rank: 1),
                    window(pid: 3, rank: 2),
                    window(pid: 3, rank: 3),
                    window(pid: 3, rank: 4),
                    window(pid: 4, rank: 5)
                ],
                ownPID: 1,
                displayBounds: [display]
            )

            // Single-window app (PID 4) is never queried via AX.
            XCTAssertEqual(Set(queriedPIDs), [2, 3])
            let countsByPID = Dictionary(uniqueKeysWithValues: result.map { ($0.pid, $0.windowCount) })
            XCTAssertEqual(countsByPID[2], 1)
            XCTAssertEqual(countsByPID[3], 2)
            XCTAssertEqual(countsByPID[4], 1)
        }
    }

    private var display: CGRect { CGRect(x: 0, y: 0, width: 1440, height: 900) }

    private func window(pid: pid_t, rank: Int = 0, layer: Int = 0) -> WindowSnapshot {
        WindowSnapshot(ownerPID: pid, ownerName: nil, layer: layer, alpha: 1,
                       bounds: CGRect(x: 10, y: 10, width: 500, height: 300), isOnScreen: true, rank: rank)
    }

    private func candidate(_ window: WindowSnapshot, identity: String? = nil) -> AppCandidate {
        let id = identity ?? String(window.ownerPID)
        return AppCandidate(id: id, bundleIdentifier: id, pid: window.ownerPID, name: id,
                            icon: NSImage(size: NSSize(width: 32, height: 32)), frontmostWindowRank: window.rank)
    }

    private func withStore(_ body: (RecentApplicationStore) -> Void) {
        let name = "WindowDiscoveryServiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        body(RecentApplicationStore(defaults: defaults))
    }
}
