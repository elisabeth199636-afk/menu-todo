import Foundation
import Combine

@MainActor
final class TaskStore: ObservableObject {
    @Published private(set) var tasks: [TodoTask] = []
    @Published private(set) var storageError: String?
    @Published private(set) var isReadOnly = false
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
            let loaded = try repository.load()
            tasks = loaded
            storageError = nil
            isReadOnly = false
        } catch {
            storageError = "无法读取任务：\(error.localizedDescription)"
            isReadOnly = true
        }
    }

    @discardableResult
    func add(title: String, plannedDate: LocalDay? = nil) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        let highest = tasks.map(\.sortOrder).max() ?? -1
        guard highest < Int64.max else { storageError = "任务排序值已达到上限，暂时无法添加。"; return false }
        let date = now()
        let task = TodoTask(id: UUID(), title: title, isCompleted: false, createdAt: date,
                            updatedAt: date, completedAt: nil, sortOrder: highest + 1, plannedDate: plannedDate ?? LocalDay(date, calendar: calendar()))
        return persist(tasks + [task])
    }

    @discardableResult
    func rename(id: UUID, title: String) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = tasks.firstIndex(where: { $0.id == id }) else { return false }
        if tasks[index].title == title { return !isReadOnly }
        var candidate = tasks
        candidate[index].title = title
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

    private func persist(_ candidate: [TodoTask]) -> Bool {
        guard !isReadOnly else { return false }
        do {
            // Publish only after the atomic write succeeds. A failed edit retains its draft.
            try repository.save(candidate)
            tasks = candidate
            storageError = nil
            return true
        } catch {
            storageError = "任务未保存：\(error.localizedDescription)"
            return false
        }
    }
}
