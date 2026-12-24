import Foundation

enum MySchoolDateHelper {
    private static let lock = NSLock()

    static var calendar: Calendar {
        var cal = Calendar(identifier: .iso8601)
        cal.firstWeekday = 2 // Понедельник
        cal.timeZone = TimeZone.current
        return cal
    }

    private static let dateTimeFormatters: [DateFormatter] = {
        let formats = [
            "yyyy-MM-dd HH:mm:ss.SSS",
            "yyyy-MM-dd HH:mm:ss.S",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd"
        ]
        return formats.map { format in
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone.current
            df.dateFormat = format
            return df
        }
    }()

    private static let dayOnlyFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone.current
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    private static let timeOnlyFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone.current
        df.dateFormat = "HH:mm"
        return df
    }()

    /// Формирует 6-значный interval_id формата WWYYYY (например, "522026")
    static func weekIntervalId(for date: Date) -> String {
        let cal = calendar
        let week = cal.component(.weekOfYear, from: date)
        let year = cal.component(.yearForWeekOfYear, from: date)
        return String(format: "%02d%04d", week, year)
    }

    /// Возвращает список уникальных interval_id вокруг указанной даты (включая пограничный переход года)
    static func weekIntervalIds(around date: Date, weeksBack: Int, weeksForward: Int) -> [String] {
        let cal = calendar
        var seen = Set<String>()
        var result: [String] = []

        for offset in (-weeksBack)...weeksForward {
            guard let targetDate = cal.date(byAdding: .weekOfYear, value: offset, to: date) else {
                continue
            }
            let week = cal.component(.weekOfYear, from: targetDate)
            let year = cal.component(.yearForWeekOfYear, from: targetDate)
            let primary = String(format: "%02d%04d", week, year)

            if seen.insert(primary).inserted {
                result.append(primary)
            }

            // На стыке года Госуслуги иногда кладут 53-ю неделю в 01 следующего года
            if week >= 52 {
                let nextYearFirst = String(format: "01%04d", year + 1)
                if seen.insert(nextYearFirst).inserted {
                    result.append(nextYearFirst)
                }
            }
        }
        return result
    }

    static func parseDateTime(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        lock.lock()
        defer { lock.unlock() }

        for formatter in dateTimeFormatters {
            if let parsed = formatter.date(from: trimmed) {
                return parsed
            }
        }
        return nil
    }

    static func parseDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let datePrefix = String(trimmed.prefix(10))
        lock.lock()
        let direct = dayOnlyFormatter.date(from: datePrefix)
        lock.unlock()

        return direct ?? parseDateTime(trimmed)
    }

    static func dayKey(for date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        return dayOnlyFormatter.string(from: date)
    }

    static func timeString(for date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        return timeOnlyFormatter.string(from: date)
    }

    static func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }
}