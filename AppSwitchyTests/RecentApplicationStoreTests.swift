import XCTest
@testable import AppSwitchy

@MainActor
final class RecentApplicationStoreTests: XCTestCase {
    func testRecordsAndMovesIdentityToFront() {
        let suiteName = "RecentApplicationStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = RecentApplicationStore(defaults: defaults, key: "testMRU")

        store.record(identity: "one")
        store.record(identity: "two")
        store.record(identity: "one")

        XCTAssertEqual(store.rank(for: "one"), 0)
        XCTAssertEqual(store.rank(for: "two"), 1)
        XCTAssertEqual(store.rank(for: "missing"), Int.max)
    }
}

