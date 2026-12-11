import Foundation
import Combine

@MainActor
final class TaskStore: ObservableObject {
    @Published private(set) var tasks: [TodoTask] = []
    @Published private(set) var storageError: String?
    @Published private(set) var isReadOnly = false
    @Published private(set) var groups = TaskGroup.defaults
    @Published private(set) var collapsedGroupIDs: Set<UUID> = []
    @Published private(set) var lastUsedGroupID = TaskGroup.uncategorizedID
    private var metadata: [String: JSONValue] = [:]
    private let repository: TaskRepository
    private let now: () -> Date
    let calendar: () -> Calendar

    init(repository: TaskRepository, now: @escaping () -> Date = Date.init, calendar: @escaping () -> Calendar = { LocalDay.calendar }) {
        self.repository = repository
        self.now = now
        self.calendar = calendar
        reload()
    }

    var today: LocalDay { LocalDay(now(), calendar: calendar()) }

    var sortedTasks: [TodoTask] {
        tasks.sorted {
            if $0.isCompleted != $1.isCompleted { return !$0.isCompleted }
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            if $0.createdAt != $1.createdAt { return ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    func reload() {
        do {
            let loaded = try repository.loadState()
            tasks = loaded.tasks; groups = loaded.groups
            collapsedGroupIDs = loaded.collapsedGroupIDs; lastUsedGroupID = loaded.lastUsedGroupID
            metadata = loaded.metadata
            storageError = nil
            isReadOnly = false
        } catch {
            storageError = "无法读取任务：\(error.localizedDescription)"
            isReadOnly = true
        }
    }

    @discardableResult
    func add(title: String, plannedDate: LocalDay? = nil, groupID: UUID? = nil) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        let highest = tasks.map(\.sortOrder).max() ?? -1
        guard highest < Int64.max else { storageError = "任务排序值已达到上限，暂时无法添加。"; return false }
        let date = now()
        var task = TodoTask(id: UUID(), title: title, isCompleted: false, createdAt: date,
                            updatedAt: date, completedAt: nil, sortOrder: highest + 1, plannedDate: plannedDate ?? LocalDay(date, calendar: calendar()))
        task.groupID = validGroupID(groupID ?? lastUsedGroupID)
        var state = currentState; state.tasks.append(task); state.lastUsedGroupID = task.groupID
        return persist(state)
    }

    @discardableResult
    func rename(id: UUID, title: String, groupID: UUID? = nil) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = tasks.firstIndex(where: { $0.id == id }) else { return false }
        let group = validGroupID(groupID ?? tasks[index].groupID)
        if tasks[index].title == title && tasks[index].groupID == group { return !isReadOnly }
        var candidate = tasks
        candidate[index].title = title
        candidate[index].groupID = group
        candidate[index].updatedAt = now()
        return persist(candidate)
    }

    @discardableResult
    func toggle(id: UUID) -> Bool {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return false }
        guard tasks[index].plannedDate <= today, !tasks[index].isCompleted || tasks[index].completedLocalDate == today else { return false }
        var candidate = tasks
        let date = now()
        candidate[index].isCompleted.toggle()
        candidate[index].isPinned = false; candidate[index].pinnedAt = nil
        candidate[index].completedAt = candidate[index].isCompleted ? date : nil
        candidate[index].updatedAt = date
        candidate[index].completedLocalDate = candidate[index].isCompleted ? LocalDay(date, calendar: calendar()) : nil
        return persist(candidate)
    }

    @discardableResult
    func delete(id: UUID) -> Bool {
        guard tasks.contains(where: { $0.id == id }) else { return false }
        return persist(tasks.filter { $0.id != id })
    }

    var orderedGroups: [TaskGroup] {
        groups.sorted { $0.sortOrder == $1.sortOrder ? $0.id.uuidString < $1.id.uuidString : $0.sortOrder < $1.sortOrder }
    }
    func group(for id: UUID) -> TaskGroup {
        groups.first { $0.id == id } ?? groups.first { $0.isUncategorized } ?? TaskGroup.defaults[4]
    }
    func validGroupID(_ id: UUID) -> UUID { groups.contains { $0.id == id } ? id : TaskGroup.uncategorizedID }
    private var currentState: TaskDocument {
        var state = TaskDocument(tasks: tasks, metadata: metadata)
        state.groups = groups; state.collapsedGroupIDs = collapsedGroupIDs; state.lastUsedGroupID = lastUsedGroupID
        return state
    }
    @discardableResult
    func togglePin(id: UUID) -> Bool {
        guard let index = tasks.firstIndex(where: { $0.id == id }),
              !tasks[index].isCompleted, tasks[index].plannedDate <= today else { return false }
        var candidate = tasks
        candidate[index].isPinned.toggle()
        candidate[index].pinnedAt = candidate[index].isPinned ? now() : nil
        return persist(candidate)
    }
    @discardableResult
    func setGroupExpanded(_ id: UUID, expanded: Bool) -> Bool {
        guard groups.contains(where: { $0.id == id }) else { return false }
        var state = currentState
        if expanded { state.collapsedGroupIDs.remove(id) } else { state.collapsedGroupIDs.insert(id) }
        return persist(state)
    }
    @discardableResult
    func saveGroup(id: UUID?, name: String, color: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { storageError = "请输入分组名称。"; return false }
        guard !groups.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }),
              name != "未分类" || id == TaskGroup.uncategorizedID else {
            storageError = "分组名称已存在或属于系统保留名称。"; return false
        }
        guard TaskGroup.validColor(color) else { storageError = "请选择有效的分组颜色。"; return false }
        var state = currentState
        if let id {
            guard let index = state.groups.firstIndex(where: { $0.id == id }) else { return false }
            // The fallback keeps its reserved name; its color and position remain editable.
            guard id != TaskGroup.uncategorizedID || name == "未分类" else {
                storageError = "未分类是系统保留名称。"; return false
            }
            state.groups[index].name = name; state.groups[index].color = color.uppercased()
        } else {
            let highest = state.groups.map(\.sortOrder).max() ?? -1
            guard highest < Int64.max else { storageError = "分组排序已达到上限。"; return false }
            state.groups.append(TaskGroup(id: UUID(), name: name, color: color.uppercased(), sortOrder: highest + 1))
        }
        return persist(state)
    }
    @discardableResult
    func moveGroup(id: UUID, offset: Int) -> Bool {
        var ordered = orderedGroups
        guard let index = ordered.firstIndex(where: { $0.id == id }), ordered.indices.contains(index + offset) else { return false }
        ordered.swapAt(index, index + offset)
        for index in ordered.indices { ordered[index].sortOrder = Int64(index) }
        var state = currentState; state.groups = ordered
        return persist(state)
    }
    @discardableResult
    func deleteGroup(id: UUID) -> Bool {
        guard id != TaskGroup.uncategorizedID, groups.contains(where: { $0.id == id }) else { return false }
        var state = currentState
        state.groups.removeAll { $0.id == id }; state.collapsedGroupIDs.remove(id)
        if state.lastUsedGroupID == id { state.lastUsedGroupID = TaskGroup.uncategorizedID }
        for index in state.tasks.indices where state.tasks[index].groupID == id {
            state.tasks[index].groupID = TaskGroup.uncategorizedID
        }
        return persist(state)
    }
    private func persist(_ candidate: [TodoTask]) -> Bool {
        var state = currentState; state.tasks = candidate
        return persist(state)
    }
    private func persist(_ state: TaskDocument) -> Bool {
        guard !isReadOnly else { return false }
        do {
            try repository.saveState(state)
            tasks = state.tasks; groups = state.groups
            collapsedGroupIDs = state.collapsedGroupIDs; lastUsedGroupID = state.lastUsedGroupID
            storageError = nil
            return true
        } catch {
            storageError = "任务未保存：\(error.localizedDescription)"
            return false
        }
    }
}
