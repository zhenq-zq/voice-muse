import Foundation

/// Which session folders are older than the chosen number of days.
public enum Retention {
    /// Folder names are the time a session started. Anything else is left alone.
    public static func expired(_ names: [String], days: Int, now: Date) -> [String] {
        guard days > 0 else { return [] }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        return names.filter { name in
            guard name.count == 19, let date = formatter.date(from: name) else { return false }
            return date < limit
        }
    }
}
