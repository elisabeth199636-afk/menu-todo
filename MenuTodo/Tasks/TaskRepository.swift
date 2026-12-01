import Foundation

protocol TaskRepository {
    func load() throws -> [TodoTask]
    func save(_ tasks: [TodoTask]) throws
}

enum TaskFileError: LocalizedError {
    case unsupportedVersion(Int)
    case invalidContents

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): return "任务文件版本（\(version)）暂不支持，原文件未被覆盖。"
        case .invalidContents: return "任务文件内容不完整，原文件未被覆盖。"
        }
    }
}

struct JSONTaskRepository: TaskRepository {
    let fileURL: URL

    static func applicationRepository() -> JSONTaskRepository {
        #if DEBUG
        if let directory = ProcessInfo.processInfo.environment["MENUTODO_TEST_DATA_DIR"] {
            return JSONTaskRepository(fileURL: URL(fileURLWithPath: directory).appendingPathComponent("tasks.json"))
        }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return JSONTaskRepository(fileURL: support.appendingPathComponent("MenuTodo", isDirectory: true)
            .appendingPathComponent("tasks.json"))
    }

    func load() throws -> [TodoTask] {
        let data: Data
        do { data = try Data(contentsOf: fileURL) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return []
        }
        // Inspect the version before decoding task fields from a future schema.
        struct Header: Decodable { let schemaVersion: Int }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let version = try decoder.decode(Header.self, from: data).schemaVersion
        guard version == 1 else { throw TaskFileError.unsupportedVersion(version) }
        let document = try decoder.decode(TaskDocument.self, from: data)
        guard Set(document.tasks.map(\.id)).count == document.tasks.count,
              document.tasks.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  && $0.sortOrder >= 0 && ($0.isCompleted == ($0.completedAt != nil)) }) else {
            throw TaskFileError.invalidContents
        }
        return document.tasks
    }

    func save(_ tasks: [TodoTask]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(TaskDocument(tasks: tasks))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}
