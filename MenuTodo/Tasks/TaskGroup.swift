import Foundation

struct TaskGroup: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var color: String
    var sortOrder: Int64
    var isUncategorized: Bool { id == Self.uncategorizedID }
    static let uncategorizedID = UUID(uuidString: "00000000-0000-0000-0000-000000000005")!
    static let defaults: [TaskGroup] = zip(["工作", "个人项目", "学习", "生活", "未分类"],
                                           ["#8DA9F5", "#BCA0EA", "#8BC9B3", "#E9B17E", "#999999"])
        .enumerated().map { index, item in
            TaskGroup(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 1))!,
                      name: item.0, color: item.1, sortOrder: Int64(index))
        }
    static func validColor(_ value: String) -> Bool {
        value.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil
    }
}
