import XCTest
import CryptoKit

@MainActor
final class GroupPinTests: XCTestCase {
    func file() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("tasks.json")
    }
    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    func calendar() -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }
    func legacy() throws -> Data {
        let tasks: [[String: Any]] = [
            ["id": UUID().uuidString, "title": "旧未完成", "isCompleted": false, "createdAt": "2026-12-01T03:00:00.123456Z", "updatedAt": "2026-12-02T03:00:00Z", "plannedDate": "2026-12-02", "sortOrder": 3, "history": ["keep": true]],
            ["id": UUID().uuidString, "title": "旧完成", "isCompleted": true, "createdAt": "2026-11-30T03:00:00Z", "completedAt": "2026-12-04T03:00:00Z", "completedLocalDate": "2026-12-04", "plannedDate": "2026-12-01", "sortOrder": 4],
            ["id": UUID().uuidString, "title": "未知完成日期", "isCompleted": true, "plannedDate": "2026-12-01", "sortOrder": 5]
        ]
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": 2, "tasks": tasks, "extension": ["keep": "exact"]], options: .sortedKeys)
    }
    func testV2MigrationPreservesEveryFieldAndIsIdempotent() async throws {
        let url = try file(), original = try legacy(); try original.write(to: url)
        let repo = JSONTaskRepository(fileURL: url)
        let state = try repo.loadState(), after = try Data(contentsOf: url)
        XCTAssertEqual(state.schemaVersion, 3); XCTAssertEqual(state.groups, TaskGroup.defaults)
        XCTAssertEqual(state.groups.map(\.color), ["#8DA9F5", "#BCA0EA", "#8BC9B3", "#E9B17E", "#999999"])
        XCTAssertTrue(state.tasks.allSatisfy { $0.groupID == TaskGroup.uncategorizedID && !$0.isPinned && $0.pinnedAt == nil })
        let old = try JSONSerialization.jsonObject(with: original) as! [String: Any]
        let new = try JSONSerialization.jsonObject(with: after) as! [String: Any]
        for (left, right) in zip(old["tasks"] as! [[String: Any]], new["tasks"] as! [[String: Any]]) {
            for (key, value) in left { XCTAssertEqual(NSDictionary(dictionary: [key: value]), NSDictionary(dictionary: [key: right[key] as Any])) }
        }
        XCTAssertEqual(try repo.loadState(), state); XCTAssertEqual(try Data(contentsOf: url), after)
        try repo.saveState(state)
        let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        XCTAssertNotNil(saved["extension"])
        XCTAssertEqual((saved["tasks"] as! [[String: Any]])[0]["createdAt"] as? String, "2026-12-01T03:00:00.123456Z")
        let backups = try FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains("schema2-backup") }
        XCTAssertEqual(backups.count, 1); XCTAssertEqual(try Data(contentsOf: backups[0]), original)
    }
    func testV2MigrationFailureAndInvalidV3NeverOverwrite() async throws {
        let url = try file(), original = try legacy(); try original.write(to: url)
        var failing = JSONTaskRepository(fileURL: url); failing.writeData = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        XCTAssertThrowsError(try failing.loadState()); XCTAssertEqual(try Data(contentsOf: url), original)
        XCTAssertEqual(try JSONTaskRepository(fileURL: url).loadState().tasks.count, 3)
        var bad = try JSONTaskRepository(fileURL: url).loadState(); bad.tasks[0].groupID = UUID()
        XCTAssertThrowsError(try JSONTaskRepository(fileURL: url).saveState(bad))
        let good = try Data(contentsOf: url)
        bad.groups.removeAll(); let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let broken = try encoder.encode(bad); try broken.write(to: url)
        let store = TaskStore(repository: JSONTaskRepository(fileURL: url))
        XCTAssertTrue(store.isReadOnly); XCTAssertFalse(store.add(title: "不可覆盖")); XCTAssertEqual(try Data(contentsOf: url), broken)
        XCTAssertNotEqual(good, broken)
    }
    func testGroupsRenameReorderAndDeleteKeepAllTasksAndDates() async throws {
        let url = try file(); let store = TaskStore(repository: JSONTaskRepository(fileURL: url), now: { self.date("2026-12-11T03:00:00Z") })
        let group = store.groups[0].id
        store.add(title: "置顶任务", groupID: group); store.togglePin(id: store.tasks[0].id)
        store.add(title: "已完成任务", groupID: group); store.toggle(id: store.tasks[1].id)
        store.add(title: "未来任务", plannedDate: store.today.adding(days: 3), groupID: group)
        let before = store.tasks
        XCTAssertTrue(store.saveGroup(id: group, name: "客户工作", color: "#123456"))
        XCTAssertEqual(store.tasks, before); XCTAssertEqual(store.group(for: group).name, "客户工作")
        XCTAssertTrue(store.moveGroup(id: group, offset: 1)); XCTAssertEqual(store.orderedGroups[1].id, group)
        store.setGroupExpanded(group, expanded: false)
        XCTAssertTrue(store.deleteGroup(id: group)); XCTAssertEqual(store.tasks.count, 3)
        for (old, new) in zip(before, store.tasks) { var expected = old; expected.groupID = TaskGroup.uncategorizedID; XCTAssertEqual(new, expected) }
        XCTAssertEqual(store.lastUsedGroupID, TaskGroup.uncategorizedID); XCTAssertFalse(store.collapsedGroupIDs.contains(group))
        XCTAssertFalse(store.deleteGroup(id: TaskGroup.uncategorizedID))
        XCTAssertEqual(TaskStore(repository: JSONTaskRepository(fileURL: url)).tasks, store.tasks)
    }
    func testCollapseAndLastSuccessfulGroupPersistAcrossRelaunch() async throws {
        let url = try file(); let store = TaskStore(repository: JSONTaskRepository(fileURL: url))
        let a = store.groups[0].id, b = store.groups[1].id
        XCTAssertTrue(store.setGroupExpanded(a, expanded: false)); XCTAssertFalse(store.collapsedGroupIDs.contains(b))
        XCTAssertTrue(store.add(title: "已保存", groupID: b))
        let session = TaskSession(store: store); session.beginNew(); XCTAssertEqual(session.draft?.groupID, b)
        session.updateGroup(a); session.updateText("取消的草稿"); session.cancel()
        let reopened = TaskStore(repository: JSONTaskRepository(fileURL: url))
        XCTAssertEqual(reopened.lastUsedGroupID, b); XCTAssertEqual(reopened.collapsedGroupIDs, [a])
        store.deleteGroup(id: b); session.beginNew(); XCTAssertEqual(session.draft?.groupID, TaskGroup.uncategorizedID)
    }
    func testPinPartitionCountsOriginalOrderAndReadOnlyDates() async throws {
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try file()))
        let a = store.groups[0].id, b = store.groups[1].id
        for n in 0..<6 { store.add(title: "任务\(n)", groupID: n.isMultiple(of: 2) ? a : b) }
        let ids = store.tasks.map(\.id), session = TaskSession(store: store)
        session.togglePin(store.tasks[0]); session.togglePin(store.tasks[3])
        XCTAssertEqual(session.pinnedTasks.map(\.id), [ids[0], ids[3]])
        let ordinary = store.groups.flatMap { session.tasks(in: $0.id) }
        XCTAssertEqual(session.pendingTasks.count, session.pinnedTasks.count + ordinary.count)
        XCTAssertEqual(Set((ordinary + session.pinnedTasks).map(\.id)).count, 6)
        store.setGroupExpanded(a, expanded: false); session.togglePin(store.tasks[0])
        XCTAssertTrue(store.collapsedGroupIDs.contains(a)); XCTAssertEqual(session.tasks(in: a).map(\.id), [ids[0],ids[2],ids[4]])
        session.navigate(days: -1); XCTAssertTrue(session.pinnedTasks.isEmpty)
        XCTAssertFalse(session.canPin(store.tasks[3])); session.togglePin(store.tasks[3]); XCTAssertTrue(store.tasks[3].isPinned)
        session.returnToToday(); session.navigate(days: 1); XCTAssertFalse(session.canPin(store.tasks[3])); XCTAssertTrue(session.pinnedTasks.isEmpty)
    }
    func testSubsecondPinOrderSurvivesRelaunch() async throws {
        let url = try file(); var clock = date("2026-12-11T03:00:00Z")
        let store = TaskStore(repository: JSONTaskRepository(fileURL: url), now: { clock })
        store.add(title: "原序一"); store.add(title: "原序二")
        store.togglePin(id: store.tasks[1].id); clock.addTimeInterval(0.2)
        store.togglePin(id: store.tasks[0].id)
        let reopened = TaskSession(store: TaskStore(repository: JSONTaskRepository(fileURL: url), now: { clock }))
        XCTAssertEqual(reopened.pinnedTasks.map(\.title), ["原序二", "原序一"])
    }
    func testCompletionClearsPinAndRestoreKeepsOriginalGroup() async throws {
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try file())), group = TaskGroup.defaults[2].id
        store.add(title: "专注", groupID: group); let session = TaskSession(store: store)
        session.togglePin(store.tasks[0]); XCTAssertNotNil(store.tasks[0].pinnedAt)
        session.toggle(store.tasks[0]); XCTAssertFalse(store.tasks[0].isPinned); XCTAssertNil(store.tasks[0].pinnedAt)
        XCTAssertEqual(session.completedTasks.count, 1); XCTAssertTrue(session.pinnedTasks.isEmpty)
        session.toggle(store.tasks[0]); XCTAssertFalse(store.tasks[0].isPinned); XCTAssertEqual(session.tasks(in: group).count, 1)
        XCTAssertEqual(store.tasks[0].groupID, group); XCTAssertFalse(session.completedExpanded)
    }
    func testRolloverKeepsGroupPinAndOriginalDatesAcrossRelaunch() async throws {
        let url = try file(); var clock = date("2026-12-10T15:59:00Z")
        let store = TaskStore(repository: JSONTaskRepository(fileURL: url), now: { clock }, calendar: { self.calendar() })
        store.add(title: "顺延", groupID: store.groups[1].id); store.togglePin(id: store.tasks[0].id)
        let before = store.tasks[0]; clock = date("2026-12-20T03:00:00Z")
        let reopened = TaskStore(repository: JSONTaskRepository(fileURL: url), now: { clock }, calendar: { self.calendar() })
        let session = TaskSession(store: reopened)
        XCTAssertEqual(session.pinnedTasks, [before]); XCTAssertEqual(reopened.tasks, [before]); XCTAssertEqual(session.pendingTasks.count, 1)
    }
    func testFailedGroupDeletionIsAtomicAndLastGroupDoesNotChange() async throws {
        let url = try file(); let repo = JSONTaskRepository(fileURL: url); let good = TaskStore(repository: repo)
        good.add(title: "保留", groupID: good.groups[0].id); good.setGroupExpanded(good.groups[0].id, expanded: false)
        let bytes = try Data(contentsOf: url), old = try repo.loadState()
        var failing = repo; failing.writeData = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        let store = TaskStore(repository: failing)
        XCTAssertFalse(store.deleteGroup(id: old.groups[0].id)); XCTAssertEqual(store.tasks, old.tasks); XCTAssertEqual(store.groups, old.groups)
        XCTAssertEqual(store.collapsedGroupIDs, old.collapsedGroupIDs)
        XCTAssertFalse(store.add(title: "失败新增", groupID: old.groups[1].id)); XCTAssertEqual(store.lastUsedGroupID, old.lastUsedGroupID)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
    }
    func testGroupValidationAndManagementInteractionLock() async throws {
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try file()))
        XCTAssertFalse(store.saveGroup(id: nil, name: "工作", color: "#123456"))
        XCTAssertFalse(store.saveGroup(id: nil, name: "未分类", color: "#123456"))
        XCTAssertFalse(store.saveGroup(id: nil, name: " ", color: "#123456"))
        XCTAssertFalse(store.saveGroup(id: nil, name: "新分组", color: "invalid"))
        XCTAssertTrue(store.saveGroup(id: nil, name: "新分组", color: "#abcdef"))
        let session = TaskSession(store: store); session.beginManagingGroups()
        XCTAssertTrue(session.isInteracting); XCTAssertFalse(session.finishForClose())
        session.endManagingGroups(); XCTAssertFalse(session.isInteracting)
        session.beginNew(); session.updateText("编辑分类"); session.updateGroup(store.groups[1].id); XCTAssertTrue(session.commit())
        session.beginEditing(store.tasks[0]); session.updateGroup(store.groups[2].id); XCTAssertTrue(session.commit())
        XCTAssertEqual(store.tasks[0].groupID, store.groups[2].id)
    }
}
