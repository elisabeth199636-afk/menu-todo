import Foundation

struct TodoTask: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    let createdAt: Date
    var updatedAt: Date
    var completedAt: Date?
    let sortOrder: Int64
}

struct TaskDocument: Codable, Equatable {
    let schemaVersion: Int
    var tasks: [TodoTask]

    init(tasks: [TodoTask]) {
        schemaVersion = 1
        self.tasks = tasks
    }
}
