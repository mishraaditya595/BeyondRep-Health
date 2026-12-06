import Foundation

/// When the complication timeline needs an entry, and how relevant each kind
/// is (Smart Stack). No polling: entries only where the content changes by
/// itself (local midnight, the week's end, a session's 6 hour cutoff).
public enum ComplicationRefresh {
    /// `now`, the snapshot's expiry (next local midnight), the next local
    /// Sunday 00:00 and a running session's cutoff (`started + 6 h`); only
    /// dates from `now` on, sorted and unique.
    public static func entryDates(snapshot: ComplicationSnapshot?, now: Date, timeZone: TimeZone) -> [Date] {
        let calendar = LocalDay.calendar(timeZone)
        var dates: [Date] = [now]
        if let expires = snapshot.flatMap({ WatchTimestamp.date($0.expiresAtUtc) }) {
            dates.append(expires)
        }
        if let sunday = calendar.nextDate(
            after: now, matching: DateComponents(hour: 0, minute: 0, second: 0, weekday: 1),
            matchingPolicy: .nextTime)
        {
            dates.append(sunday)
        }
        if let started = snapshot?.session.flatMap({ WatchTimestamp.date($0.startedAtUtc) }) {
            dates.append(started.addingTimeInterval(WatchWidgetContent.sessionLimit))
        }
        return Array(Set(dates.filter { $0 >= now })).sorted()
    }

    /// Next workout: 1.0 while a session runs; 0.8 from 05:00 to 12:00 local
    /// when nothing was logged today (today's `day_counts` entry is 0, or
    /// unknown), else 0.3. Every other kind 0.2.
    public static func relevance(
        _ kind: WatchWidgetKind, snapshot: ComplicationSnapshot?, now: Date, timeZone: TimeZone
    ) -> Float {
        guard kind == .nextWorkout, let snapshot else { return 0.2 }
        if WatchWidgetContent.activeSession(snapshot, now: now) != nil { return 1.0 }
        let calendar = LocalDay.calendar(timeZone)
        let hour = calendar.component(.hour, from: now)
        guard (5..<12).contains(hour) else { return 0.3 }
        let today = LocalDay.string(now, calendar: calendar)
        if let week = WatchWidgetContent.currentWeek(snapshot, today: today),
            let index = WatchWidgetContent.days(from: week.weekStartLocalDate, to: today),
            week.dayCounts.indices.contains(index), week.dayCounts[index] > 0
        {
            return 0.3
        }
        return 0.8
    }
}
