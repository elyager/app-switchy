import XCTest
@testable import AppSwitchy

@MainActor
final class ShortcutRepeatSchedulerTests: XCTestCase {
    func testStartingAnActiveRepeatDoesNotAddImmediateCycles() {
        let scheduler = ShortcutRepeatScheduler()
        var directions: [CycleDirection] = []
        scheduler.start(.forward) { directions.append($0) }
        scheduler.start(.backward) { directions.append($0) }
        XCTAssertEqual(directions, [.forward])
        scheduler.stop()
        scheduler.start(.backward) { directions.append($0) }
        XCTAssertEqual(directions, [.forward, .backward])
        scheduler.stop()
    }

    func testImmediateCallbackCanCancelTheScheduledRepeat() async throws {
        let scheduler = ShortcutRepeatScheduler()
        var count = 0
        scheduler.start(.forward) { _ in
            count += 1
            scheduler.stop()
        }
        try await Task.sleep(for: HoldRepeatTiming.initialDelay + HoldRepeatTiming.interval)
        XCTAssertEqual(count, 1)
    }
}
