import XCTest
import CryptoKit

@MainActor
final class DailyTaskTests: XCTestCase {
    func calendar(_ zone: String = "Asia/Shanghai") -> Calendar {
        var result = Calendar(identifier: .gregorian); result.timeZone = TimeZone(identifier: zone)!; return result
    }
    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    func file() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("tasks.json")
    }
    func legacy() throws -> Data {
        let common: [String: Any] = ["id": UUID().uuidString, "title": "旧任务", "isCompleted": false,
                                    "createdAt": "2026-12-01T03:00:00Z", "updatedAt": "2026-12-01T03:10:00Z", "sortOrder": 0]
        var completed = common; completed["id"] = UUID().uuidString; completed["sortOrder"] = 1
        completed["isCompleted"] = true; completed["completedAt"] = "2026-12-02T16:30:00Z"
        var unknown = common; unknown["id"] = UUID().uuidString; unknown["sortOrder"] = 2
        unknown["isCompleted"] = true; unknown.removeValue(forKey: "createdAt")
        unknown["extraHistory"] = [["note": "preserve me"]]
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "tasks": [common, completed, unknown], "extension": ["keep": true]], options: .sortedKeys)
    }
    func testLosslessIdempotentMigrationAndUnknownDates() async throws {
        let url = try file(), original = try legacy(); try original.write(to: url)
        let today = date("2026-12-03T02:00:00Z")
        var writes = 0
        var repo = JSONTaskRepository(fileURL: url, now: { today }, calendar: { self.calendar() })
        repo.writeData = { bytes, path in writes += 1; try bytes.write(to: path, options: .atomic) }
        let tasks = try repo.load(); let first = try Data(contentsOf: url)
        XCTAssertEqual(tasks.count, 3)
        XCTAssertEqual(tasks[0].plannedDate.description, "2026-12-01")
        XCTAssertEqual(tasks[1].completedLocalDate?.description, "2026-12-03")
        XCTAssertNil(tasks[2].createdAt); XCTAssertNil(tasks[2].completedAt); XCTAssertNil(tasks[2].completedLocalDate)
        XCTAssertTrue(tasks[2].plannedDateIsMigrationDefault)
        XCTAssertEqual(tasks[2].plannedDate.description, "2026-12-03")
        XCTAssertEqual(try repo.load(), tasks); XCTAssertEqual(writes, 1)
        XCTAssertEqual(try Data(contentsOf: url), first)
        let old = try JSONSerialization.jsonObject(with: original) as! [String: Any]
        let after = try JSONSerialization.jsonObject(with: first) as! [String: Any]
        for (left, right) in zip(old["tasks"] as! [[String: Any]], after["tasks"] as! [[String: Any]]) {
            for (key, value) in left { XCTAssertEqual(NSDictionary(dictionary: [key: value]), NSDictionary(dictionary: [key: right[key] as Any])) }
        }
        try repo.save(tasks)
        let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        XCTAssertNotNil(saved["extension"])
        XCTAssertNotNil((saved["tasks"] as! [[String: Any]])[2]["extraHistory"])
        let backups = try FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains("schema1-backup") }
        XCTAssertEqual(backups.count, 1); XCTAssertEqual(try Data(contentsOf: backups[0]), original)
    }
    func testMigrationFailureRetainsOriginalAndCanRetry() async throws {
        let url = try file(), original = try legacy(); try original.write(to: url)
        var repo = JSONTaskRepository(fileURL: url)
        repo.writeData = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        XCTAssertThrowsError(try repo.load())
        XCTAssertEqual(try Data(contentsOf: url), original)
        XCTAssertTrue(TaskStore(repository: repo).isReadOnly)
        XCTAssertEqual(try JSONTaskRepository(fileURL: url).load().count, 3)
    }
    func testBackupFailureDoesNotTouchOriginal() async throws {
        let url = try file(), original = try legacy(); try original.write(to: url)
        let hash = SHA256.hash(data: original).map { String(format: "%02x", $0) }.joined()
        let path = url.deletingLastPathComponent().appendingPathComponent("tasks.schema1-backup-\(hash).json")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        XCTAssertThrowsError(try JSONTaskRepository(fileURL: url).load())
        XCTAssertEqual(try Data(contentsOf: url), original)
    }
    func testRolloverDoesNotCopyOrChangeOriginalDatesAndFutureHidden() async throws {
        var clock = date("2026-12-01T03:00:00Z")
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try file()), now: { clock }, calendar: { self.calendar() })
        store.add(title: "旧任务")
        let first = store.tasks[0]
        clock = date("2026-12-03T03:00:00Z")
        store.add(title: "今日任务")
        let session = TaskSession(store: store)
        session.navigate(days: 3); session.beginNew(); session.updateText("未来任务"); session.commit()
        XCTAssertEqual(store.tasks.last?.plannedDate.description, "2026-12-06")
        session.returnToToday()
        XCTAssertEqual(session.pendingTasks.map(\.title), ["旧任务", "今日任务"])
        XCTAssertEqual(session.annotation(first), "12月1日")
        for day in 4...12 {
            clock = date(String(format: "2026-12-%02dT03:00:00Z", day)); session.refreshDate()
            XCTAssertEqual(Set(session.pendingTasks.map(\.id)).count, session.pendingTasks.count)
        }
        XCTAssertEqual(store.tasks.count, 3); XCTAssertEqual(store.tasks[0], first)
        XCTAssertEqual(session.pendingTasks.count, 3)
    }
    func testCompletedHistoryOriginalDayAndActualDayDeduplicate() async throws {
        var clock = date("2026-12-01T03:00:00Z")
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try file()), now: { clock }, calendar: { self.calendar() })
        store.add(title: "跨日完成")
        let id = store.tasks[0].id
        clock = date("2026-12-05T03:00:00Z")
        let session = TaskSession(store: store); session.toggle(store.tasks[0])
        XCTAssertEqual(session.completedTasks.map(\.id), [id]); XCTAssertTrue(session.pendingTasks.isEmpty)
        session.navigate(days: -4)
        XCTAssertEqual(session.completedTasks.map(\.id), [id])
        XCTAssertEqual(session.annotation(store.tasks[0]), "于 12月5日完成")
        XCTAssertFalse(session.canAdd); XCTAssertFalse(session.canToggle(store.tasks[0]))
        session.returnToToday(); session.toggle(store.tasks[0])
        XCTAssertNil(store.tasks[0].completedAt); XCTAssertNil(store.tasks[0].completedLocalDate)
        XCTAssertEqual(session.pendingTasks.map(\.id), [id])
        session.toggle(store.tasks[0]); clock = date("2026-12-06T03:00:00Z"); session.refreshDate()
        XCTAssertTrue(session.pendingTasks.isEmpty); XCTAssertTrue(session.completedTasks.isEmpty)
        session.navigate(days: -1); XCTAssertEqual(session.completedTasks.count, 1)
    }
    func testHistoryReadOnlyAndFutureCannotComplete() async throws {
        let clock = date("2026-12-03T03:00:00Z")
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try file()), now: { clock }, calendar: { self.calendar() })
        store.add(title: "昨日任务", plannedDate: LocalDay(date("2026-12-02T03:00:00Z"), calendar: calendar()))
        let session = TaskSession(store: store); session.navigate(days: -1)
        session.beginNew(); session.beginEditing(store.tasks[0]); session.toggle(store.tasks[0]); session.requestDeletion(store.tasks[0])
        XCTAssertNil(session.draft); XCTAssertNil(session.pendingDeletion); XCTAssertFalse(store.tasks[0].isCompleted)
        XCTAssertEqual(session.annotation(store.tasks[0]), "已顺延")
        session.returnToToday(); session.navigate(days: 1); session.beginNew(); session.updateText("明日"); session.commit()
        let future = store.tasks[1]
        session.toggle(future); XCTAssertFalse(store.toggle(id: future.id))
        session.beginEditing(future); XCTAssertNotNil(session.draft); session.cancel()
        session.panelOpened(); XCTAssertEqual(session.selectedDate, session.today)
    }
    func testMidnightDeferredWhileEditingAndBrowsingDatePreserved() async throws {
        var clock = date("2026-12-03T15:59:00Z")
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try file()), now: { clock }, calendar: { self.calendar() })
        let session = TaskSession(store: store); session.beginNew(); session.updateText("午夜草稿")
        clock = date("2026-12-06T01:00:00Z"); session.refreshDate()
        XCTAssertEqual(session.draft?.text, "午夜草稿"); XCTAssertEqual(session.today.description, "2026-12-03")
        session.commit()
        XCTAssertEqual(store.tasks[0].plannedDate.description, "2026-12-03")
        XCTAssertEqual(session.today.description, "2026-12-06"); XCTAssertEqual(session.pendingTasks.count, 1)
        session.navigate(days: -2); let browsing = session.selectedDate
        clock = date("2026-12-07T01:00:00Z"); session.refreshDate()
        XCTAssertEqual(session.selectedDate, browsing)
    }
    func testDSTCrossMonthYearAndStableCompletionAfterTimezoneChange() async throws {
        let ny = calendar("America/New_York")
        let march = date("2026-03-08T05:00:00Z"), november = date("2026-11-01T04:00:00Z")
        XCTAssertEqual(LocalDay.nextMidnight(after: march, calendar: ny).timeIntervalSince(march), 23 * 3600)
        XCTAssertEqual(LocalDay.nextMidnight(after: november, calendar: ny).timeIntervalSince(november), 25 * 3600)
        let last = LocalDay(date("2026-12-31T04:00:00Z"), calendar: calendar())
        XCTAssertEqual(last.adding(days: 1, calendar: calendar()).description, "2027-01-01")
        XCTAssertEqual(last.adding(days: 1, calendar: calendar()).adding(days: -1, calendar: calendar()), last)
        let clock = date("2026-12-03T17:00:00Z"); var zone = calendar()
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try file()), now: { clock }, calendar: { zone })
        store.add(title: "固定完成日"); store.toggle(id: store.tasks[0].id)
        XCTAssertEqual(store.tasks[0].completedLocalDate?.description, "2026-12-04")
        zone = ny
        XCTAssertEqual(store.today.description, "2026-12-03")
        XCTAssertEqual(store.tasks[0].completedLocalDate?.description, "2026-12-04")
        XCTAssertFalse(store.toggle(id: store.tasks[0].id))
    }
    func testUnknownLegacyRecordsRemainAccessibleOnLaterToday() async throws {
        let url = try file(); try legacy().write(to: url)
        var clock = date("2026-12-03T03:00:00Z")
        let store = TaskStore(repository: JSONTaskRepository(fileURL: url), now: { clock }, calendar: { self.calendar() })
        let session = TaskSession(store: store)
        XCTAssertEqual(session.unknownCompletedTasks.count, 1)
        XCTAssertEqual(session.completedTasks.count, 1)
        clock = date("2026-12-10T03:00:00Z"); session.refreshDate()
        XCTAssertEqual(session.unknownCompletedTasks.count, 1); XCTAssertTrue(session.completedTasks.isEmpty)
    }
    func testMigrationDateFallbackNeverMovesOnLaterLoad() async throws {
        let url = try file(); try legacy().write(to: url)
        var repo = JSONTaskRepository(fileURL: url, now: { self.date("2026-12-03T03:00:00Z") }, calendar: { self.calendar() })
        let first = try repo.load()
        repo.now = { self.date("2027-01-10T03:00:00Z") }; repo.calendar = { self.calendar("America/New_York") }
        XCTAssertEqual(try repo.load(), first)
    }
    func testNavigationSaveFailureRetainsDateAndDraft() async throws {
        let url = try file()
        var repo = JSONTaskRepository(fileURL: url)
        repo.writeData = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        let session = TaskSession(store: TaskStore(repository: repo))
        session.beginNew(); session.updateText("不能丢失的草稿")
        let selected = session.selectedDate
        session.navigate(days: 1)
        XCTAssertEqual(session.selectedDate, selected)
        XCTAssertEqual(session.draft?.text, "不能丢失的草稿")
    }
    func testRealAtomicSaveFailureKeepsExistingFile() async throws {
        let url = try file(); let good = JSONTaskRepository(fileURL: url)
        let first = TaskStore(repository: good); first.add(title: "已保存")
        let original = try Data(contentsOf: url)
        var failing = good; failing.writeData = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        let store = TaskStore(repository: failing)
        XCTAssertFalse(store.add(title: "不能保存"))
        XCTAssertEqual(try Data(contentsOf: url), original)
        XCTAssertEqual(store.tasks.count, 1)
    }
    func testLeapDayAndInvalidLocalDayRejected() async throws {
        let leap = LocalDay(date("2028-02-28T03:00:00Z"), calendar: calendar())
        XCTAssertEqual(leap.adding(days: 1, calendar: calendar()).description, "2028-02-29")
        XCTAssertEqual(leap.adding(days: 2, calendar: calendar()).description, "2028-03-01")
        XCTAssertThrowsError(try JSONDecoder().decode(LocalDay.self, from: Data("\"2026-02-30\"".utf8)))
    }

    func testSavingAnotherTaskPreservesLegacyTimestampPrecision() async throws {
        let url = try file()
        let original = String(data: try legacy(), encoding: .utf8)!.replacingOccurrences(of: "2026-12-01T03:00:00Z", with: "2026-12-01T03:00:00.123456Z")
        try Data(original.utf8).write(to: url)
        let repository = JSONTaskRepository(fileURL: url)
        let store = TaskStore(repository: repository)
        XCTAssertTrue(store.add(title: "保存其他任务"))
        let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        XCTAssertEqual((saved["tasks"] as! [[String: Any]])[0]["createdAt"] as? String, "2026-12-01T03:00:00.123456Z")
    }

}
