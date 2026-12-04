import XCTest
import Combine

@MainActor
final class DateRefreshCoordinatorTests: XCTestCase {
    private func store(clock: @escaping () -> Date) throws -> TaskStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return TaskStore(repository: JSONTaskRepository(fileURL: dir.appendingPathComponent("tasks.json")), now: clock, calendar: { calendar })
    }

    func testBackgroundMidnightNotificationsAndTimerRefreshStayOnMainThread() async throws {
        var clock = ISO8601DateFormatter().date(from: "2026-12-03T15:59:00Z")!
        let session = TaskSession(store: try store(clock: { clock }))
        let center = NotificationCenter()
        let names: [Notification.Name] = [.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange]
        let updated = expectation(description: "main-actor midnight refresh")
        let timerFired = expectation(description: "main timer also fired")
        var calls = 0
        let subscription = session.objectWillChange.sink { XCTAssertTrue(Thread.isMainThread) }
        let coordinator = DateRefreshCoordinator(sources: names.map { (center, $0) }) {
            XCTAssertTrue(Thread.isMainThread)
            calls += 1
            session.refreshDate()
            if calls == 1 { updated.fulfill() }
        }
        clock = ISO8601DateFormatter().date(from: "2026-12-04T00:01:00Z")!
        let timer = Timer.scheduledTimer(withTimeInterval: 0.001, repeats: false) { _ in
            MainActor.assumeIsolated { coordinator.requestRefresh(); timerFired.fulfill() }
        }
        await Task.detached {
            XCTAssertFalse(Thread.isMainThread)
            for _ in 0..<100 {
                for name in names { center.post(name: name, object: nil) }
                usleep(100)
            }
        }.value
        await fulfillment(of: [updated, timerFired], timeout: 3)
        XCTAssertEqual(session.today.description, "2026-12-04")
        XCTAssertEqual(session.selectedDate, session.today)
        coordinator.stop(); timer.invalidate()
        withExtendedLifetime(subscription) {}
    }

    func testSameDayRefreshDoesNotPublishAndEditingDefersMidnight() async throws {
        var clock = ISO8601DateFormatter().date(from: "2026-12-03T15:59:00Z")!
        let session = TaskSession(store: try store(clock: { clock }))
        var changes = 0
        let subscription = session.objectWillChange.sink { changes += 1 }
        for _ in 0..<100 { session.refreshDate() }
        XCTAssertEqual(changes, 0)
        session.beginNew(); session.updateText("跨午夜保留的草稿")
        clock = ISO8601DateFormatter().date(from: "2026-12-04T00:01:00Z")!
        for _ in 0..<100 { session.refreshDate() }
        XCTAssertEqual(session.today.description, "2026-12-03")
        XCTAssertEqual(session.draft?.text, "跨午夜保留的草稿")
        XCTAssertTrue(session.commit())
        XCTAssertEqual(session.today.description, "2026-12-04")
        XCTAssertEqual(session.store.tasks[0].plannedDate.description, "2026-12-03")
        withExtendedLifetime(subscription) {}
    }

    func testStopCancelsQueuedAndFutureNotificationRefreshes() async {
        let center = NotificationCenter()
        var calls = 0
        let coordinator = DateRefreshCoordinator(sources: [(center, .NSCalendarDayChanged)]) { calls += 1 }
        coordinator.requestRefresh()
        coordinator.stop()
        await Task.detached { center.post(name: .NSCalendarDayChanged, object: nil) }.value
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { drained.fulfill() }
        await fulfillment(of: [drained], timeout: 3)
        XCTAssertEqual(calls, 0)
    }
}
