import Foundation

/// When widgets must re-render on their own: snapshot expiry and the Sunday week rollover. Pure.
public enum RefreshTime {
    /// `now`, then the future ones of the snapshot's `expiresAt` and the next local Sunday 00:00
    /// (strictly after `now`), sorted and without duplicates. Just `[now]` without a snapshot.
    public static func entryDates(snapshot: Snapshot?, now: Date, zone: TimeZone) -> [Date] {
        guard let snapshot else { return [now] }
        var dates = [now]
        if snapshot.expiresAt > now { dates.append(snapshot.expiresAt) }
        if let sunday = nextSunday(after: now, zone: zone), sunday > now { dates.append(sunday) }
        var seen = Set<Date>()
        return dates.sorted().filter { seen.insert($0).inserted }
    }

    static func nextSunday(after now: Date, zone: TimeZone) -> Date? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let weekday = cal.component(.weekday, from: now)  // 1 is Sunday
        let ahead = (8 - weekday) % 7 == 0 ? 7 : (8 - weekday) % 7
        guard let day = cal.date(byAdding: .day, value: ahead, to: cal.startOfDay(for: now)) else { return nil }
        return cal.startOfDay(for: day)
    }
}
