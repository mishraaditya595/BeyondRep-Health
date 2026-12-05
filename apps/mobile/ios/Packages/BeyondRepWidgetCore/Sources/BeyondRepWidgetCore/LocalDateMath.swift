import Foundation

extension LocalDate {
    /// Days since 1970-01-01 in the proleptic Gregorian calendar (Hinnant's days_from_civil).
    var epochDay: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = month > 2 ? month - 3 : month + 9
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    /// The calendar date of `at` on a wall clock in `zone`.
    static func of(_ at: Date, zone: TimeZone) -> LocalDate {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.year, .month, .day], from: at)
        return LocalDate(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// "Dec 3" style text, month abbreviation by `locale`.
    func monthDay(locale: Locale) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? cal.timeZone
        guard let date = cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else {
            return Format.missing
        }
        let f = DateFormatter()
        f.locale = locale
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.dateFormat = "MMM d"
        return f.string(from: date)
    }
}
