import XCTest

@MainActor
final class TaskStoreTests: XCTestCase {
    private func temporaryURL() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("tasks.json")
    }

    func testTenTasksEditCompleteRestoreDeleteAndRelaunch() async throws {
        let url = try temporaryURL()
        let repository = JSONTaskRepository(fileURL: url)
        let clock = Date(timeIntervalSince1970: 1_798_000_000)
        let store = TaskStore(repository: repository, now: { clock })
        XCTAssertTrue(store.tasks.isEmpty)
        for index in 1...10 { XCTAssertTrue(store.add(title: "任务 \(index)")) }
        let ids = store.tasks.map(\.id)
        XCTAssertTrue(store.rename(id: ids[0], title: "修改后的中文任务"))
        XCTAssertTrue(store.toggle(id: ids[0]))
        XCTAssertTrue(store.toggle(id: ids[1]))
        XCTAssertTrue(store.toggle(id: ids[1]))
        XCTAssertEqual(store.tasks[0].completedAt, clock)
        XCTAssertNil(store.tasks[1].completedAt)
        XCTAssertEqual(store.sortedTasks.map(\.id), Array(ids.dropFirst()) + [ids[0]])
        XCTAssertTrue(store.delete(id: ids[9]))
        let reopened = TaskStore(repository: JSONTaskRepository(fileURL: url))
        XCTAssertEqual(reopened.tasks, store.tasks)
        XCTAssertEqual(reopened.tasks.count, 9)
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, 3)
    }

    func testWhitespaceCannotCreateOrEraseTask() async throws {
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try temporaryURL()))
        XCTAssertFalse(store.add(title: " \n\t "))
        XCTAssertTrue(store.add(title: "  保留任务  "))
        XCTAssertEqual(store.tasks[0].title, "保留任务")
        XCTAssertFalse(store.rename(id: store.tasks[0].id, title: "\n "))
        XCTAssertEqual(store.tasks[0].title, "保留任务")
    }

    func testPastCompletionCannotBeRestoredOnAnotherDay() async throws {
        var clock = Date(timeIntervalSince1970: 1_798_000_000)
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try temporaryURL()), now: { clock })
        for name in ["一", "二", "三"] { store.add(title: name) }
        let id = store.tasks[1].id
        store.toggle(id: id)
        XCTAssertEqual(store.sortedTasks.map(\.title), ["一", "三", "二"])
        clock.addTimeInterval(86_400 * 3)
        XCTAssertFalse(store.toggle(id: id))
        XCTAssertEqual(store.sortedTasks.map(\.title), ["一", "三", "二"])
        XCTAssertEqual(store.tasks[1].createdAt, Date(timeIntervalSince1970: 1_798_000_000))
        XCTAssertEqual(store.tasks[1].updatedAt, Date(timeIntervalSince1970: 1_798_000_000))
    }

    func testCorruptFileAndFutureSchemaAreNeverOverwritten() async throws {
        for text in ["{broken", "{\"schemaVersion\":99,\"tasks\":[]}"] {
            let url = try temporaryURL()
            let bytes = Data(text.utf8)
            try bytes.write(to: url)
            let store = TaskStore(repository: JSONTaskRepository(fileURL: url))
            XCTAssertTrue(store.isReadOnly)
            XCTAssertNotNil(store.storageError)
            XCTAssertFalse(store.add(title: "不能覆盖"))
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }
    }

    func testWriteFailureLeavesLastSavedStateAndDraft() async throws {
        let repository = FailingRepository()
        let store = TaskStore(repository: repository)
        XCTAssertTrue(store.add(title: "原任务"))
        let before = store.tasks
        repository.failWrites = true
        let session = TaskSession(store: store)
        session.beginEditing(store.tasks[0])
        session.updateText("未保存的修改")
        XCTAssertFalse(session.commit())
        XCTAssertEqual(store.tasks, before)
        XCTAssertEqual(session.draft?.text, "未保存的修改")
        XCTAssertNotNil(store.storageError)
        XCTAssertFalse(store.toggle(id: before[0].id))
        XCTAssertFalse(store.delete(id: before[0].id))
        repository.failWrites = false
        XCTAssertTrue(session.commit())
        XCTAssertNil(session.draft)
        XCTAssertEqual(store.tasks[0].title, "未保存的修改")
    }

    func testSessionCancelOutsideSaveAndDeleteConfirmation() async throws {
        let store = TaskStore(repository: JSONTaskRepository(fileURL: try temporaryURL()))
        let session = TaskSession(store: store)
        session.beginNew()
        session.updateText("取消的新任务")
        session.cancel()
        XCTAssertTrue(store.tasks.isEmpty)
        session.beginNew()
        XCTAssertFalse(session.commit())
        XCTAssertNotNil(session.validationMessage)
        XCTAssertTrue(session.finishForClose()) // Empty new draft is explicitly cancelled.
        XCTAssertTrue(store.tasks.isEmpty)
        session.beginNew()
        session.updateText("外部点击保存")
        XCTAssertTrue(session.finishForClose())
        let task = try XCTUnwrap(store.tasks.first)
        session.beginEditing(task)
        session.updateText("取消修改")
        session.cancel()
        XCTAssertEqual(store.tasks[0].title, task.title)
        session.requestDeletion(task)
        XCTAssertEqual(store.tasks.count, 1)
        session.cancelDeletion()
        XCTAssertEqual(store.tasks.count, 1)
        session.requestDeletion(task)
        session.confirmDeletion()
        XCTAssertTrue(store.tasks.isEmpty)
    }

    func testEditingAndDeleteConfirmationSuspendHoverClose() async throws {
        var hover = HoverState()
        hover.toggle()
        let session = TaskSession(store: TaskStore(repository: JSONTaskRepository(fileURL: try temporaryURL())))
        session.interactionChanged = { hover.setInteractionLocked($0) }
        session.beginNew()
        hover.leaveRegion(at: 0)
        hover.advance(to: 10, insideIcon: false, insidePanel: false)
        XCTAssertTrue(hover.isVisible)
        XCTAssertNil(hover.pending)
        session.updateText("确认删除前保持打开")
        session.commit()
        session.requestDeletion(session.store.tasks[0])
        hover.leaveRegion(at: 20)
        hover.advance(to: 30, insideIcon: false, insidePanel: false)
        XCTAssertTrue(hover.isVisible)
        session.cancelDeletion()
        hover.leaveRegion(at: 30)
        hover.advance(to: 31, insideIcon: false, insidePanel: false)
        XCTAssertFalse(hover.isVisible)
    }

    func testLongMultilineUnicodePersistsWithoutTruncation() async throws {
        let url = try temporaryURL()
        let title = String(repeating: "中文 👩🏽‍💻 长任务\n第二行 ", count: 30)
        let store = TaskStore(repository: JSONTaskRepository(fileURL: url))
        store.add(title: title)
        XCTAssertEqual(TaskStore(repository: JSONTaskRepository(fileURL: url)).tasks[0].title,
                       title.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

private final class FailingRepository: TaskRepository {
    var saved: [TodoTask] = []
    var failWrites = false
    func load() throws -> [TodoTask] { saved }
    func save(_ tasks: [TodoTask]) throws {
        if failWrites { throw CocoaError(.fileWriteNoPermission) }
        saved = tasks
    }
}
