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

    /// The kinds whose timeline differs between the file before (`old`) and after (`new`) a
    /// write, so the app reloads only those: watchOS gives background reloads a daily budget,
    /// and steps change on most background reads. Every kind when there was no earlier file,
    /// the account or the local date differs (another day's file) or the timeline's entry
    /// dates differ (a session started or ended); otherwise the kinds whose content, low band
    /// or relevance differs at any of the entry dates (so a change that only shows from
    /// midnight on counts too).
    public static func changedKinds(
        old: ComplicationSnapshot?, new: ComplicationSnapshot, now: Date, timeZone: TimeZone
    ) -> [WatchWidgetKind] {
        let all = WatchWidgetKind.allCases
        guard let old, !changesEveryKind(old: old, new: new, now: now, timeZone: timeZone) else { return all }
        let dates = entryDates(snapshot: new, now: now, timeZone: timeZone)
        return all.filter { kind in
            dates.contains { date in
                Rendered(kind, snapshot: old, at: date, timeZone: timeZone)
                    != Rendered(kind, snapshot: new, at: date, timeZone: timeZone)
            }
        }
    }

    /// The kinds that may reload in the background at once, past the gate's interval
    /// (`ComplicationReloadGate`), always among `changedKinds`: every kind when `changedKinds`
    /// returns every kind for a new timeline (no earlier file, another account, another local
    /// date, other entry dates: a session started or ended); otherwise the changed kinds that
    /// show a value at `now` while the face's last reload of them showed none (`faceShowsValue`
    /// false, or nil: unknown), so the day's first steps and last night's sleep after waking
    /// show at once. It goes by what the face shows, not by the earlier file: a value that
    /// comes back on a face still showing one (the file between was held back) waits for the
    /// interval, so a value that comes and goes cannot pass it on every other wake.
    public static func urgentKinds(
        old: ComplicationSnapshot?, new: ComplicationSnapshot, now: Date, timeZone: TimeZone,
        gate: ComplicationReloadGate
    ) -> [WatchWidgetKind] {
        guard let old, !changesEveryKind(old: old, new: new, now: now, timeZone: timeZone) else {
            return WatchWidgetKind.allCases
        }
        let shows = showsValue(snapshot: new, now: now, timeZone: timeZone)
        return changedKinds(old: old, new: new, now: now, timeZone: timeZone).filter { kind in
            gate.state(kind).faceShowsValue != true && shows[kind] == true
        }
    }

    /// Whether each kind shows a value at `now` with `snapshot` on file (nil: no file, the
    /// open-app state, no value), as `WatchWidgetContent.showsValue`. The app records it for
    /// the kinds it reloads (`ComplicationReloadGate.KindState.faceShowsValue`).
    public static func showsValue(
        snapshot: ComplicationSnapshot?, now: Date, timeZone: TimeZone
    ) -> [WatchWidgetKind: Bool] {
        Dictionary(uniqueKeysWithValues: WatchWidgetKind.allCases.map { kind -> (WatchWidgetKind, Bool) in
            let content = WatchWidgetContent.content(kind, snapshot: snapshot, now: now, timeZone: timeZone)
            return (kind, WatchWidgetContent.showsValue(kind, content: content))
        })
    }

    /// Another account, another local date or other timeline entry dates: every kind's
    /// timeline is new. The local date is checked on its own because the entry dates can
    /// match across a day: Friday's file on Saturday has its expiry (Saturday 00:00) in the
    /// past, and Saturday's expiry (Sunday 00:00) is the weekly Sunday entry anyway.
    private static func changesEveryKind(
        old: ComplicationSnapshot, new: ComplicationSnapshot, now: Date, timeZone: TimeZone
    ) -> Bool {
        old.accountKey != new.accountKey
            || old.localDate != new.localDate
            || entryDates(snapshot: old, now: now, timeZone: timeZone)
                != entryDates(snapshot: new, now: now, timeZone: timeZone)
    }

    /// What one timeline entry of one kind shows (`ComplicationProvider.entry`).
    private struct Rendered: Equatable {
        let content: ComplicationContent
        let lowBand: Bool
        let relevance: Float

        init(_ kind: WatchWidgetKind, snapshot: ComplicationSnapshot, at date: Date, timeZone: TimeZone) {
            let shown = WatchWidgetContent.content(kind, snapshot: snapshot, now: date, timeZone: timeZone)
            content = shown
            lowBand = WatchWidgetContent.isLowBand(kind, content: shown, snapshot: snapshot)
            relevance = ComplicationRefresh.relevance(kind, snapshot: snapshot, now: date, timeZone: timeZone)
        }
    }
}

/// Which complication kinds reload now. watchOS gives each widget kind a budget of about 40 to
/// 70 reloads a day; reloads asked for while the app is in the background count against it,
/// reloads while it is in the foreground do not. Steps change on most background wakes, so a
/// reload on every write spends the budget by evening and later reloads are dropped (the face
/// freezes until the app is opened). A changed kind becomes pending; in the foreground every
/// pending kind reloads; in the background a pending kind reloads when it is urgent
/// (`ComplicationRefresh.urgentKinds`), never reloaded, or last reloaded at least
/// `minBackgroundInterval` ago (a time in the future, after a clock change, counts as long
/// ago); otherwise it stays pending for a later run. Each reload records whether the face now
/// shows a value, which `urgentKinds` reads. Kept as JSON next to the snapshot
/// (`ComplicationReloadGateStore`); it holds kinds, times and flags only, no health values.
public struct ComplicationReloadGate: Codable, Equatable {
    public struct KindState: Codable, Equatable {
        public var lastReloadAt: Date?
        public var pending: Bool
        /// Whether the face showed a value after the kind's last reload (not the dash or the
        /// open-app state); nil when unknown (never reloaded, or a file from an earlier build),
        /// which counts as no value. Unchanged while a reload is held back.
        public var faceShowsValue: Bool?

        public init(lastReloadAt: Date? = nil, pending: Bool = false, faceShowsValue: Bool? = nil) {
            self.lastReloadAt = lastReloadAt
            self.pending = pending
            self.faceShowsValue = faceShowsValue
        }
    }

    /// At most one background reload per kind in this time, unless urgent: 36 a day, under the
    /// low end (about 40) of watchOS's daily budget.
    public static let minBackgroundInterval: TimeInterval = 40 * 60

    /// By `WatchWidgetKind` raw value; a missing kind never reloaded and is not pending.
    public private(set) var kinds: [String: KindState]

    public init(kinds: [String: KindState] = [:]) {
        self.kinds = kinds
    }

    public func state(_ kind: WatchWidgetKind) -> KindState {
        kinds[kind.rawValue] ?? KindState()
    }

    /// The kinds to reload now, in the contract's order, and the gate after them. `changed`
    /// kinds become pending; `urgent` only matters for a pending kind; `shows` is what the
    /// file the reloaded timelines read shows at `now` (`ComplicationRefresh.showsValue`),
    /// recorded for each kind that reloads (a kind it lacks is recorded as unknown). Every
    /// kind changed and urgent reloads every kind and records each as reloaded now.
    public func decide(
        changed: [WatchWidgetKind], urgent: [WatchWidgetKind], shows: [WatchWidgetKind: Bool], now: Date,
        foreground: Bool
    ) -> (reload: [WatchWidgetKind], next: ComplicationReloadGate) {
        var next = self
        for kind in changed { next.kinds[kind.rawValue, default: KindState()].pending = true }
        let urgentKinds = Set(urgent)
        var reload: [WatchWidgetKind] = []
        for kind in WatchWidgetKind.allCases {
            let current = next.state(kind)
            guard current.pending,
                foreground || urgentKinds.contains(kind) || Self.isLongAgo(current.lastReloadAt, now: now)
            else { continue }
            reload.append(kind)
            next.kinds[kind.rawValue] = KindState(lastReloadAt: now, pending: false, faceShowsValue: shows[kind])
        }
        return (reload, next)
    }

    private static func isLongAgo(_ last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        let elapsed = now.timeIntervalSince(last)
        return elapsed < 0 || elapsed >= minBackgroundInterval
    }
}
