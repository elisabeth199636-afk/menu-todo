import Foundation

/// Stable Gregorian date keys; day arithmetic always uses the current local time zone.
struct LocalDay: Codable, Hashable, Comparable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int
    static var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = .autoupdatingCurrent
        return result
    }
    init(_ date: Date, calendar: Calendar = Self.calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year!; month = parts.month!; day = parts.day!
    }
    var description: String { String(format: "%04d-%02d-%02d", year, month, day) }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.description < rhs.description }
    func adding(days: Int, calendar: Calendar = Self.calendar) -> Self {
        let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        return Self(calendar.date(byAdding: .day, value: days, to: noon)!, calendar: calendar)
    }
    func label(relativeTo today: Self) -> String {
        year == today.year ? "\(month)月\(day)日" : "\(year)年\(month)月\(day)日"
    }
    static func nextMidnight(after date: Date, calendar: Calendar = Self.calendar) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))!
    }
    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        let string = try box.decode(String.self)
        let parts = string.split(separator: "-").compactMap { Int($0) }
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(secondsFromGMT: 0)!
        guard parts.count == 3, (1...9999).contains(parts[0]),
              let date = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              utc.component(.year, from: date) == parts[0], utc.component(.month, from: date) == parts[1],
              utc.component(.day, from: date) == parts[2] else {
            throw DecodingError.dataCorruptedError(in: box, debugDescription: "Invalid local day")
        }
        year = parts[0]; month = parts[1]; day = parts[2]
        guard description == string else { throw DecodingError.dataCorruptedError(in: box, debugDescription: "Noncanonical local day") }
    }
    func encode(to encoder: Encoder) throws { var box = encoder.singleValueContainer(); try box.encode(description) }
}
