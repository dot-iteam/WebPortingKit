/// Converts between IMF-fixdate and whole Unix seconds using the Gregorian calendar.
/// Years 1601 through 9999 are supported. Time zones other than GMT are rejected.
public enum HTTPDate {
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private static let monthStarts = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365]
    private static let epoch = daysBeforeYear(1970)

    /// Parses an HTTP date into whole seconds since 1970-01-01T00:00:00Z.
    public static func unixSeconds(from value: String) -> Int64? {
        let bytes = Array(value.utf8)
        guard bytes.count == 29, bytes[3...4].elementsEqual([44, 32]),
              bytes[7] == 32, bytes[11] == 32, bytes[16] == 32, bytes[19] == 58, bytes[22] == 58,
              bytes[25...28].elementsEqual(" GMT".utf8),
              let month = months.firstIndex(of: String(decoding: bytes[8...10], as: UTF8.self)),
              let year = decimal(bytes[12...15]), (1601...9999).contains(year),
              let day = decimal(bytes[5...6]), (1...daysInMonth(month, year: year)).contains(day),
              let hour = decimal(bytes[17...18]), hour < 24,
              let minute = decimal(bytes[20...21]), minute < 60,
              let second = decimal(bytes[23...24]), second < 60 else { return nil }
        let days = daysBeforeYear(year) + monthStart(month, year: year) + day - 1 - epoch
        guard bytes[0...2].elementsEqual(weekdays[weekday(days)].utf8) else { return nil }
        return Int64(days) * 86_400 + Int64(hour * 3600 + minute * 60 + second)
    }

    /// Formats whole Unix seconds as an HTTP date, or returns nil outside the supported years.
    public static func string(unixSeconds: Int64) -> String? {
        var (days, seconds) = unixSeconds.quotientAndRemainder(dividingBy: 86_400)
        if seconds < 0 { days -= 1; seconds += 86_400 }
        let absolute = days + Int64(epoch)
        guard absolute >= Int64(daysBeforeYear(1601)), absolute < Int64(daysBeforeYear(10_000)),
              let absoluteDay = Int(exactly: absolute) else { return nil }
        var lower = 1601
        var upper = 10_000
        while upper - lower > 1 {
            let candidate = (lower + upper) / 2
            if daysBeforeYear(candidate) <= absoluteDay { lower = candidate }
            else { upper = candidate }
        }
        let year = lower
        let dayOfYear = absoluteDay - daysBeforeYear(year)
        var month = 0
        while month < 11, monthStart(month + 1, year: year) <= dayOfYear { month += 1 }
        let day = dayOfYear - monthStart(month, year: year) + 1
        let hour = twoDigits(Int(seconds / 3600))
        let minute = twoDigits(Int(seconds / 60 % 60))
        let second = twoDigits(Int(seconds % 60))
        return "\(weekdays[weekday(Int(days))]), \(twoDigits(day)) \(months[month]) \(year) \(hour):\(minute):\(second) GMT"
    }

    private static func decimal(_ bytes: ArraySlice<UInt8>) -> Int? {
        var value = 0
        for byte in bytes {
            guard (48...57).contains(byte) else { return nil }
            value = value * 10 + Int(byte - 48)
        }
        return value
    }

    private static func twoDigits(_ value: Int) -> String { value < 10 ? "0\(value)" : String(value) }

    private static func daysBeforeYear(_ year: Int) -> Int {
        let previous = year - 1
        return 365 * previous + previous / 4 - previous / 100 + previous / 400
    }

    private static func monthStart(_ month: Int, year: Int) -> Int {
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        return monthStarts[month] + (leap && month >= 2 ? 1 : 0)
    }

    private static func daysInMonth(_ month: Int, year: Int) -> Int {
        monthStart(month + 1, year: year) - monthStart(month, year: year)
    }

    private static func weekday(_ daysSinceEpoch: Int) -> Int { (daysSinceEpoch % 7 + 11) % 7 }
}
