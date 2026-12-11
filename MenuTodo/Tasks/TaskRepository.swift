import Foundation
import CryptoKit

protocol TaskRepository {
    func load() throws -> [TodoTask]
    func save(_ tasks: [TodoTask]) throws
    func loadState() throws -> TaskDocument
    func saveState(_ state: TaskDocument) throws
}
extension TaskRepository {
    func loadState() throws -> TaskDocument { TaskDocument(tasks: try load()) }
    func saveState(_ state: TaskDocument) throws { try save(state.tasks) }
}

enum TaskFileError: LocalizedError {
    case unsupportedVersion(Int), invalidContents
    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): return "任务文件版本（\(version)）暂不支持，原文件未被覆盖。"
        case .invalidContents: return "任务文件内容不完整，原文件未被覆盖。"
        }
    }
}

enum TaskMigration {
    static func timestamp(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: string)
    }
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer(); let value = try c.decode(String.self)
            guard let date = timestamp(value) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid timestamp") }
            return date
        }
        return decoder
    }
    static func migrate(_ data: Data, at now: Date, calendar: Calendar) throws -> Data {
        guard var document = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = document["schemaVersion"] as? Int else { throw TaskFileError.invalidContents }
        guard (1...3).contains(version) else { throw TaskFileError.unsupportedVersion(version) }
        if version == 3 { return data }
        guard var tasks = document["tasks"] as? [[String: Any]] else { throw TaskFileError.invalidContents }
        // Only schema 1 lacks daily fields. Never recalculate existing schema 2 dates.
        if version == 1 {
            tasks = tasks.map { original in
                var task = original
                if task["plannedDate"] == nil || task["plannedDate"] is NSNull {
                    let created = (task["createdAt"] as? String).flatMap(timestamp)
                    task["plannedDate"] = LocalDay(created ?? now, calendar: calendar).description
                    task["plannedDateIsMigrationDefault"] = created == nil
                }
                if task["isCompleted"] as? Bool == true,
                   task["completedLocalDate"] == nil || task["completedLocalDate"] is NSNull,
                   let time = (task["completedAt"] as? String).flatMap(timestamp) {
                    task["completedLocalDate"] = LocalDay(time, calendar: calendar).description
                }
                return task
            }
        }
        document["tasks"] = tasks.map { original in
            var task = original
            task["groupID"] = TaskGroup.uncategorizedID.uuidString
            task["isPinned"] = false; task.removeValue(forKey: "pinnedAt")
            return task
        }
        document["groups"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TaskGroup.defaults))
        document["collapsedGroupIDs"] = [String]()
        document["lastUsedGroupID"] = TaskGroup.uncategorizedID.uuidString
        document["schemaVersion"] = 3
        let result = try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
        try validate(decoder().decode(TaskDocument.self, from: result))
        return result
    }
    static func validate(_ document: TaskDocument) throws {
        let groupIDs = Set(document.groups.map(\.id))
        let names = document.groups.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard document.schemaVersion == 3,
              groupIDs.count == document.groups.count, groupIDs.contains(TaskGroup.uncategorizedID),
              Set(names).count == names.count, document.groups.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && TaskGroup.validColor($0.color) && $0.sortOrder >= 0 }),
              document.collapsedGroupIDs.isSubset(of: groupIDs), groupIDs.contains(document.lastUsedGroupID), Set(document.tasks.map(\.id)).count == document.tasks.count,
              document.tasks.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.sortOrder >= 0 && groupIDs.contains($0.groupID) && ($0.isPinned ? (!$0.isCompleted && $0.pinnedAt != nil) : $0.pinnedAt == nil) }) else {
            throw TaskFileError.invalidContents
        }
    }
}

struct JSONTaskRepository: TaskRepository {
    let fileURL: URL
    var now: () -> Date = Date.init
    var calendar: () -> Calendar = { LocalDay.calendar }
    var writeData: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }

    static func applicationRepository() -> JSONTaskRepository {
        #if DEBUG
        if let directory = ProcessInfo.processInfo.environment["MENUTODO_TEST_DATA_DIR"] {
            return JSONTaskRepository(fileURL: URL(fileURLWithPath: directory).appendingPathComponent("tasks.json"))
        }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return JSONTaskRepository(fileURL: support.appendingPathComponent("MenuTodo", isDirectory: true).appendingPathComponent("tasks.json"))
    }
    func load() throws -> [TodoTask] { try loadState().tasks }
    func loadState() throws -> TaskDocument { try readDocument() ?? TaskDocument(tasks: []) }
    private func readDocument() throws -> TaskDocument? {
        let data: Data
        do { data = try Data(contentsOf: fileURL) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { return nil }
        struct Header: Decodable { let schemaVersion: Int }
        let version = try JSONDecoder().decode(Header.self, from: data).schemaVersion
        guard (1...3).contains(version) else { throw TaskFileError.unsupportedVersion(version) }
        let migrated = try TaskMigration.migrate(data, at: now(), calendar: calendar())
        let document = try TaskMigration.decoder().decode(TaskDocument.self, from: migrated)
        try TaskMigration.validate(document)
        if version < 3 {
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let backup = fileURL.deletingLastPathComponent().appendingPathComponent("tasks.schema\(version)-backup-\(hash).json")
            if FileManager.default.fileExists(atPath: backup.path) {
                guard try Data(contentsOf: backup) == data else { throw TaskFileError.invalidContents }
            } else { try data.write(to: backup, options: .withoutOverwriting) }
            // A backup is durable before the only mutation, an atomic replacement.
            try writeData(migrated, fileURL)
        }
        return document
    }
    func save(_ tasks: [TodoTask]) throws {
        var document = try loadState()
        document.tasks = tasks
        try saveState(document)
    }
    func saveState(_ document: TaskDocument) throws {
        try TaskMigration.validate(document)
        _ = try readDocument() // Never overwrite corrupt or newer-version files.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(document)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writeData(data, fileURL)
    }
}
