import Foundation
import Combine

@MainActor
final class TaskSession: ObservableObject {
    struct Draft: Identifiable {
        enum Target: Equatable { case new, existing(UUID) }
        let id = UUID()
        let target: Target
        var text: String
        let plannedDate: LocalDay
        var groupID: UUID
    }

    let store: TaskStore
    @Published private(set) var today: LocalDay
    @Published private(set) var selectedDate: LocalDay
    @Published var completedExpanded = false
    @Published var unknownExpanded = false
    @Published private(set) var draft: Draft?
    @Published private(set) var validationMessage: String?
    @Published private(set) var pendingDeletion: UUID?
    @Published private(set) var isManagingGroups = false
    var interactionChanged: ((Bool) -> Void)?
    var finalizeInput: (() -> Void)?

    init(store: TaskStore) { self.store = store; today = store.today; selectedDate = store.today }
    var isInteracting: Bool { draft != nil || pendingDeletion != nil || isManagingGroups }

    func beginNew() {
        refreshDate()
        guard !store.isReadOnly, canAdd, finishForClose() else { return }
        draft = Draft(target: .new, text: "", plannedDate: selectedDate, groupID: store.validGroupID(store.lastUsedGroupID))
        changed()
    }

    func beginEditing(_ task: TodoTask) {
        if draft?.target == .existing(task.id) { return }
        guard !store.isReadOnly, canEdit(task), finishForClose() else { return }
        draft = Draft(target: .existing(task.id), text: task.title, plannedDate: task.plannedDate, groupID: task.groupID)
        changed()
    }

    func updateText(_ text: String) {
        guard draft != nil else { return }
        draft?.text = text
        validationMessage = nil
    }

    @discardableResult
    func commit(cancelEmpty: Bool = false) -> Bool {
        finalizeInput?()
        guard let draft else { return true }
        if draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if cancelEmpty { cancel(); return true }
            validationMessage = "请输入任务内容"
            return false
        }
        let saved: Bool
        switch draft.target {
        case .new: saved = store.add(title: draft.text, plannedDate: draft.plannedDate, groupID: draft.groupID)
        case .existing(let id): saved = store.rename(id: id, title: draft.text, groupID: draft.groupID)
        }
        if saved { cancel() }
        return saved
    }

    func cancel() {
        draft = nil
        validationMessage = nil
        changed()
    }

    @discardableResult
    func finishForClose() -> Bool {
        guard !isManagingGroups else { return false }
        guard commit(cancelEmpty: true) else { return false }
        pendingDeletion = nil
        changed()
        return true
    }

    func toggle(_ task: TodoTask) {
        guard canToggle(task), finishForClose() else { return }
        store.toggle(id: task.id)
    }

    func requestDeletion(_ task: TodoTask) {
        guard canEdit(task), finishForClose() else { return }
        pendingDeletion = task.id
        changed()
    }

    func cancelDeletion() {
        pendingDeletion = nil
        changed()
    }

    func confirmDeletion() {
        guard let id = pendingDeletion else { return }
        if store.delete(id: id) { cancelDeletion() }
    }

    func updateGroup(_ id: UUID) { draft?.groupID = store.validGroupID(id) }
    func beginManagingGroups() {
        guard finishForClose() else { return }
        isManagingGroups = true; changed()
    }
    func endManagingGroups() { isManagingGroups = false; changed() }
    func canPin(_ task: TodoTask) -> Bool {
        selectedDate == today && !task.isCompleted && task.plannedDate <= today
    }
    func togglePin(_ task: TodoTask) {
        guard canPin(task), finishForClose() else { return }
        store.togglePin(id: task.id)
    }
    var pinnedTasks: [TodoTask] {
        guard selectedDate == today else { return [] }
        return pendingTasks.filter(\.isPinned).sorted {
            if $0.pinnedAt != $1.pinnedAt { return ($0.pinnedAt ?? .distantPast) < ($1.pinnedAt ?? .distantPast) }
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
    func tasks(in groupID: UUID) -> [TodoTask] {
        pendingTasks.filter { $0.groupID == groupID && (selectedDate != today || !$0.isPinned) }
    }

    var canAdd: Bool { selectedDate >= today }
    func canEdit(_ task: TodoTask) -> Bool {
        !task.isCompleted && selectedDate >= today && (selectedDate == today ? task.plannedDate <= today : task.plannedDate == selectedDate)
    }
    func canToggle(_ task: TodoTask) -> Bool {
        selectedDate == today && task.plannedDate <= today && (!task.isCompleted || task.completedLocalDate == today)
    }
    var pendingTasks: [TodoTask] {
        let tasks = store.sortedTasks.filter { !$0.isCompleted && (selectedDate == today ? $0.plannedDate <= today : $0.plannedDate == selectedDate) }
        guard selectedDate == today else { return tasks }
        return tasks.filter { $0.plannedDate < today } + tasks.filter { $0.plannedDate == today }
    }
    var completedTasks: [TodoTask] {
        store.sortedTasks.filter { $0.isCompleted && (selectedDate == today ? $0.completedLocalDate == selectedDate : ($0.plannedDate == selectedDate || $0.completedLocalDate == selectedDate)) }
    }
    var unknownCompletedTasks: [TodoTask] {
        selectedDate == today ? store.sortedTasks.filter { $0.isCompleted && $0.completedLocalDate == nil } : []
    }
    var dateTitle: String {
        let suffix = selectedDate == today ? " · 今天" : selectedDate == today.adding(days: -1, calendar: store.calendar()) ? " · 昨天" : selectedDate == today.adding(days: 1, calendar: store.calendar()) ? " · 明天" : ""
        return selectedDate.label(relativeTo: today) + suffix
    }
    func annotation(_ task: TodoTask) -> String? {
        if task.isCompleted {
            guard let day = task.completedLocalDate else { return "完成日期未知" }
            if day != selectedDate { return "于 \(day.label(relativeTo: today))完成" }
        } else if selectedDate < today { return "已顺延" }
        else if task.plannedDate < today && selectedDate == today {
            return task.plannedDate == today.adding(days: -1, calendar: store.calendar()) ? "昨天" : task.plannedDate.label(relativeTo: today)
        }
        return task.plannedDateIsMigrationDefault ? "计划日期为迁移默认值" : nil
    }
    func refreshDate() {
        guard !isInteracting else { return }
        let newToday = store.today
        guard newToday != today else { return }
        if selectedDate == today { selectedDate = newToday }
        today = newToday
    }
    func panelOpened() {
        refreshDate(); selectedDate = today
    }
    func navigate(days: Int) {
        interactionChanged?(true)
        defer { changed() }
        guard finishForClose() else { return }
        refreshDate()
        selectedDate = selectedDate.adding(days: days, calendar: store.calendar())
    }
    func returnToToday() {
        guard finishForClose() else { return }
        refreshDate(); selectedDate = today
    }
    private func changed() {
        if !isInteracting { refreshDate() }
        interactionChanged?(isInteracting)
    }
}
