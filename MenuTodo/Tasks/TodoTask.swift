import Foundation

struct TodoTask: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    let createdAt: Date?
    var updatedAt: Date?
    var completedAt: Date?
    let sortOrder: Int64
    let plannedDate: LocalDay
    var completedLocalDate: LocalDay?
    let plannedDateIsMigrationDefault: Bool
    var groupID: UUID = TaskGroup.uncategorizedID
    var isPinned = false
    var pinnedAt: Date?
    var metadata: [String: JSONValue] = [:]
    private var originalDateStrings: [String: String] = [:]
    private var originalDateValues: [String: Date] = [:]

    init(id: UUID, title: String, isCompleted: Bool, createdAt: Date?, updatedAt: Date?,
         completedAt: Date?, sortOrder: Int64, plannedDate: LocalDay,
         completedLocalDate: LocalDay? = nil, plannedDateIsMigrationDefault: Bool = false) {
        self.id = id; self.title = title; self.isCompleted = isCompleted
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.completedAt = completedAt
        self.sortOrder = sortOrder; self.plannedDate = plannedDate
        self.completedLocalDate = completedLocalDate; self.plannedDateIsMigrationDefault = plannedDateIsMigrationDefault
    }
    private enum Keys: String, CodingKey, CaseIterable {
        case id, title, isCompleted, createdAt, updatedAt, completedAt, sortOrder
        case plannedDate, completedLocalDate, plannedDateIsMigrationDefault, groupID, isPinned, pinnedAt
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(UUID.self, forKey: .id); title = try c.decode(String.self, forKey: .title)
        isCompleted = try c.decode(Bool.self, forKey: .isCompleted)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        sortOrder = try c.decode(Int64.self, forKey: .sortOrder)
        plannedDate = try c.decode(LocalDay.self, forKey: .plannedDate)
        completedLocalDate = try c.decodeIfPresent(LocalDay.self, forKey: .completedLocalDate)
        plannedDateIsMigrationDefault = try c.decodeIfPresent(Bool.self, forKey: .plannedDateIsMigrationDefault) ?? false
        groupID = try c.decode(UUID.self, forKey: .groupID)
        isPinned = try c.decode(Bool.self, forKey: .isPinned)
        pinnedAt = try c.decodeIfPresent(Date.self, forKey: .pinnedAt)
        metadata = try decodeMetadata(decoder, excluding: Keys.allCases.map(\.rawValue))
        for (key, value) in [(Keys.createdAt, createdAt), (.updatedAt, updatedAt), (.completedAt, completedAt)] {
            if let value, let string = try c.decodeIfPresent(String.self, forKey: key) {
                originalDateStrings[key.rawValue] = string
                originalDateValues[key.rawValue] = value
            }
        }
    }
    func encode(to encoder: Encoder) throws {
        try encodeMetadata(metadata, encoder)
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id); try c.encode(title, forKey: .title)
        try c.encode(isCompleted, forKey: .isCompleted)
        // Keep exact legacy ISO strings (including fractional precision) for unchanged times.
        for (key, value) in [(Keys.createdAt, createdAt), (.updatedAt, updatedAt), (.completedAt, completedAt)] {
            if let value, value == originalDateValues[key.rawValue], let original = originalDateStrings[key.rawValue] {
                try c.encode(original, forKey: key)
            } else { try c.encodeIfPresent(value, forKey: key) }
        }
        try c.encode(sortOrder, forKey: .sortOrder); try c.encode(plannedDate, forKey: .plannedDate)
        try c.encodeIfPresent(completedLocalDate, forKey: .completedLocalDate)
        try c.encode(plannedDateIsMigrationDefault, forKey: .plannedDateIsMigrationDefault)
        try c.encode(groupID, forKey: .groupID); try c.encode(isPinned, forKey: .isPinned)
        try c.encodeIfPresent(pinnedAt, forKey: .pinnedAt)
    }
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.isCompleted == rhs.isCompleted
        && lhs.createdAt == rhs.createdAt && lhs.updatedAt == rhs.updatedAt && lhs.completedAt == rhs.completedAt
        && lhs.sortOrder == rhs.sortOrder && lhs.plannedDate == rhs.plannedDate
        && lhs.completedLocalDate == rhs.completedLocalDate
        && lhs.plannedDateIsMigrationDefault == rhs.plannedDateIsMigrationDefault && lhs.metadata == rhs.metadata
        && lhs.groupID == rhs.groupID && lhs.isPinned == rhs.isPinned && lhs.pinnedAt == rhs.pinnedAt
    }
}

struct TaskDocument: Codable, Equatable {
    var schemaVersion = 3
    var tasks: [TodoTask]
    var groups: [TaskGroup] = TaskGroup.defaults
    var collapsedGroupIDs: Set<UUID> = []
    var lastUsedGroupID = TaskGroup.uncategorizedID
    var metadata: [String: JSONValue]
    init(tasks: [TodoTask], metadata: [String: JSONValue] = [:]) {
        self.tasks = tasks; self.metadata = metadata
    }
    enum Keys: String, CodingKey, CaseIterable {
        case schemaVersion, tasks, groups, collapsedGroupIDs, lastUsedGroupID
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        tasks = try c.decode([TodoTask].self, forKey: .tasks)
        groups = try c.decode([TaskGroup].self, forKey: .groups)
        collapsedGroupIDs = try c.decode(Set<UUID>.self, forKey: .collapsedGroupIDs)
        lastUsedGroupID = try c.decode(UUID.self, forKey: .lastUsedGroupID)
        metadata = try decodeMetadata(decoder, excluding: Keys.allCases.map(\.rawValue))
    }
    func encode(to encoder: Encoder) throws {
        try encodeMetadata(metadata, encoder)
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion); try c.encode(tasks, forKey: .tasks)
        try c.encode(groups, forKey: .groups)
        try c.encode(collapsedGroupIDs.sorted { $0.uuidString < $1.uuidString }, forKey: .collapsedGroupIDs)
        try c.encode(lastUsedGroupID, forKey: .lastUsedGroupID)
    }
}

/// Preserve pre-existing extension metadata as well as the known task fields.
indirect enum JSONValue: Codable, Equatable {
    case object([String: JSONValue]), array([JSONValue]), string(String), bool(Bool), number(Decimal), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(Bool.self) { self = .bool(value) }
        else if let value = try? c.decode(String.self) { self = .string(value) }
        else if let value = try? c.decode(Decimal.self) { self = .number(value) }
        else if let value = try? c.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }
}
private struct MetadataKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}
private func decodeMetadata(_ decoder: Decoder, excluding keys: [String]) throws -> [String: JSONValue] {
    let c = try decoder.container(keyedBy: MetadataKey.self)
    return try Dictionary(uniqueKeysWithValues: c.allKeys.filter { !keys.contains($0.stringValue) }.map {
        ($0.stringValue, try c.decode(JSONValue.self, forKey: $0))
    })
}
private func encodeMetadata(_ values: [String: JSONValue], _ encoder: Encoder) throws {
    var c = encoder.container(keyedBy: MetadataKey.self)
    for (key, value) in values { try c.encode(value, forKey: MetadataKey(stringValue: key)) }
}
