import Foundation
import Combine

@MainActor
final class TaskSession: ObservableObject {
    struct Draft: Identifiable {
        enum Target: Equatable { case new, existing(UUID) }
        let id = UUID()
        let target: Target
        var text: String
    }

    let store: TaskStore
    @Published private(set) var draft: Draft?
    @Published private(set) var validationMessage: String?
    @Published private(set) var pendingDeletion: UUID?
    var interactionChanged: ((Bool) -> Void)?
    var finalizeInput: (() -> Void)?

    init(store: TaskStore) { self.store = store }
    var isInteracting: Bool { draft != nil || pendingDeletion != nil }

    func beginNew() {
        guard !store.isReadOnly, finishForClose() else { return }
        draft = Draft(target: .new, text: "")
        changed()
    }

    func beginEditing(_ task: TodoTask) {
        if draft?.target == .existing(task.id) { return }
        guard !store.isReadOnly, finishForClose() else { return }
        draft = Draft(target: .existing(task.id), text: task.title)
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
        case .new: saved = store.add(title: draft.text)
        case .existing(let id): saved = store.rename(id: id, title: draft.text)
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
        guard commit(cancelEmpty: true) else { return false }
        pendingDeletion = nil
        changed()
        return true
    }

    func toggle(_ task: TodoTask) {
        guard finishForClose() else { return }
        store.toggle(id: task.id)
    }

    func requestDeletion(_ task: TodoTask) {
        guard finishForClose() else { return }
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

    private func changed() { interactionChanged?(isInteracting) }
}
