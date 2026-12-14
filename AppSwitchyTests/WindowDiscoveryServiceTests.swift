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
