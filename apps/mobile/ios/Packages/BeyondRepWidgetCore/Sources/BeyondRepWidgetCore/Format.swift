import Foundation

/// Display formatting for widget values. Missing input is always `missing`, never zero.
public enum Format {
    public static let missing = "—"
    private static let lbPerKg = 2.20462

    public static func duration(minutes: Int?) -> String {
        guard let minutes else { return missing }
        let h = minutes / 60
        let m = minutes % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }

    public static func count(_ n: Int?, locale: Locale = .current) -> String {
        guard let n else { return missing }
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: n)) ?? missing
    }

    public static func weight(kg: Double?, unit: LoadUnit, locale: Locale = .current) -> String {
        guard let kg else { return missing }
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        switch unit {
        case .kg: return (f.string(from: NSNumber(value: kg)) ?? missing) + " kg"
        case .lb: return (f.string(from: NSNumber(value: kg * lbPerKg)) ?? missing) + " lb"
        }
    }

    public static func volume(_ v: Int64?, unit: LoadUnit, locale: Locale = .current) -> String {
        guard let v else { return missing }
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        let text = f.string(from: NSNumber(value: v)) ?? missing
        return text + (unit == .lb ? " lb" : " kg")
    }

    /// 12-hour "8:42 AM" or 24-hour "08:42", always with US digits and AM/PM symbols.
    public static func clock(_ at: Date, zone: TimeZone, uses24h: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = zone
        f.dateFormat = uses24h ? "HH:mm" : "h:mm a"
        return f.string(from: at)
    }
}
