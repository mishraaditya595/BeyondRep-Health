import Foundation

/// Today's sleep, HRV and resting heart rate from raw HealthKit samples, with
/// the phone's day rules: a port of `buildNights` and `mergedSleepMinutes`
/// (`sleep_nights.dart`), `hrvDailyOf` (`health_overview.dart`) and
/// `reduceDaily(.latest)` (`daily_series.dart`). The golden cases in
/// `contracts/watch_link/v1/cases/health/` run through both, so the two give
/// the same numbers. `week` gives the detail screens the nights of the last 7
/// days and last night's stages (cases in `cases/health_week/`). In-bed time
/// and the sleep score stay on the phone.
public enum WatchHealthDerivation {
    private static let sessionGap: TimeInterval = 60 * 60
    private static let asleepStages: Set<SleepStage> = [.light, .deep, .rem, .asleepUnspecified]

    /// Steps arrive already summed by HealthKit; 0 (or a non-finite or
    /// negative total) is missing, as on the phone's iOS reads.
    /// [stepsBaseline] is the watch's total from local midnight to the phone's
    /// `as_of_utc` (read up to `stepsBaselineEnd`); there 0 is a real total.
    public static func today(
        sleep: [SleepSample], hrv: [ValueSample], restingHr: [ValueSample], steps: Double?, now: Date,
        timeZone: TimeZone, stepsBaseline: (phoneAsOfUtc: String, steps: Double)? = nil
    ) -> WatchHealth {
        let calendar = LocalDay.calendar(timeZone)
        let today = LocalDay.string(now, calendar: calendar)
        let nights = buildNights(sleep, calendar: calendar)
        return WatchHealth(
            localDate: today,
            asleepMinutes: nights[today]?.asleep.nonZero,
            restingHrBpm: latest(restingHr, on: today, calendar: calendar).flatMap(rounded),
            hrvMs: hrvOf(hrv, on: today, nights: nights, calendar: calendar).flatMap(rounded),
            steps: steps.flatMap(rounded).flatMap { $0 > 0 ? $0 : nil },
            stepsBaseline: stepsBaseline.flatMap { baseline in
                rounded(baseline.steps).flatMap {
                    $0 >= 0 ? StepsBaseline(phoneAsOfUtc: baseline.phoneAsOfUtc, steps: $0) : nil
                }
            })
    }

    /// How far the phone's clock may run ahead of the watch's for its count to
    /// still get a baseline (measured to `now`).
    static let phoneClockAheadLimit: TimeInterval = 5 * 60

    /// Where the steps baseline is measured to: the phone's `as_of_utc` when
    /// it parses and lies in today so far (local midnight to `now`); `now`
    /// when it is ahead of `now` by at most 5 minutes (a phone clock slightly
    /// ahead of the watch's); nil otherwise, so no baseline is read for
    /// another day's count or a time that has not come yet.
    public static func stepsBaselineEnd(phoneAsOfUtc: String?, now: Date, timeZone: TimeZone) -> Date? {
        guard let asOf = phoneAsOfUtc.flatMap(WatchTimestamp.date) else { return nil }
        let midnight = LocalDay.calendar(timeZone).startOfDay(for: now)
        guard asOf >= midnight else { return nil }
        if asOf <= now { return asOf }
        return asOf.timeIntervalSince(now) <= phoneClockAheadLimit ? now : nil
    }

    /// Dart's `.round()`: half away from zero.
    private static func rounded(_ value: Double) -> Int? {
        value.isFinite ? Int(value.rounded(.toNearestOrAwayFromZero)) : nil
    }

    // MARK: Sleep

    /// One source's main sleep, keyed by the local date it ended on.
    private struct Night {
        let start: Date
        let end: Date
        let date: String
        let asleep: Int
        let deep: Int
        let light: Int
        let rem: Int
        let awake: Int
        /// Merged deep + rem + light minutes.
        var staged: Int { deep + rem + light }
    }

    /// Whole minutes covered by the segments, counting overlaps once.
    static func mergedMinutes(_ segments: [(from: Date, to: Date)]) -> Int {
        var total: TimeInterval = 0
        var start: Date?
        var end: Date?
        for s in segments.sorted(by: { $0.from < $1.from }) {
            if s.to <= s.from { continue }
            if let currentEnd = end, s.from <= currentEnd {
                if s.to > currentEnd { end = s.to }
            } else {
                if let start, let end { total += end.timeIntervalSince(start) }
                start = s.from
                end = s.to
            }
        }
        if let start, let end { total += end.timeIntervalSince(start) }
        return Int(total / 60)
    }

    /// A run of asleep segments with no gap over 60 minutes, with the awake
    /// and in-bed segments near it (`other`), which never change the asleep
    /// minutes.
    private struct Session {
        var start: Date
        var end: Date
        var asleep: [SleepSample]
        var other: [SleepSample] = []
    }

    private static func splitSessions(_ samples: [SleepSample]) -> [Session] {
        let sorted = samples.sorted(by: { $0.from < $1.from })
        var sessions: [Session] = []
        for s in sorted.filter({ asleepStages.contains($0.stage) }) {
            if var current = sessions.last, s.from.timeIntervalSince(current.end) <= sessionGap {
                current.asleep.append(s)
                if s.to > current.end { current.end = s.to }
                sessions[sessions.count - 1] = current
            } else {
                sessions.append(Session(start: s.from, end: s.to, asleep: [s]))
            }
        }
        // Awake and in-bed attach to the first session whose window, padded
        // by 60 minutes on each side, they overlap.
        for s in sorted where !asleepStages.contains(s.stage) {
            if let i = sessions.firstIndex(where: {
                s.from < $0.end.addingTimeInterval(sessionGap) && s.to > $0.start.addingTimeInterval(-sessionGap)
            }) {
                sessions[i].other.append(s)
            }
        }
        return sessions
    }

    /// A session ending before 03:00 is a nap or a late-evening start unless
    /// it crosses a date.
    private static func isMainSleepCandidate(_ s: Session, calendar: Calendar) -> Bool {
        calendar.component(.hour, from: s.end) >= 3
            || LocalDay.string(s.end, calendar: calendar) > LocalDay.string(s.start, calendar: calendar)
    }

    private static func night(_ s: Session, calendar: Calendar) -> Night {
        let all = s.asleep + s.other
        func minutes(_ stage: SleepStage) -> Int {
            mergedMinutes(all.filter { $0.stage == stage }.map { (from: $0.from, to: $0.to) })
        }
        return Night(
            start: s.start, end: s.end, date: LocalDay.string(s.end, calendar: calendar),
            asleep: mergedMinutes(s.asleep.map { (from: $0.from, to: $0.to) }),
            deep: minutes(.deep), light: minutes(.light), rem: minutes(.rem), awake: minutes(.awake))
    }

    /// At most one night per local date. Per source the longest candidate of
    /// a date wins (the first on a tie); across sources the one with most
    /// deep + rem + light, then most asleep, then the smaller source key.
    private static func buildNights(_ samples: [SleepSample], calendar: Calendar) -> [String: Night] {
        var bySource: [String: [SleepSample]] = [:]
        for s in samples { bySource[s.sourceKey, default: []].append(s) }
        var byDate: [String: (key: String, night: Night)] = [:]
        for key in bySource.keys.sorted() {
            var perDate: [String: Night] = [:]
            for session in splitSessions(bySource[key] ?? []) where isMainSleepCandidate(session, calendar: calendar) {
                let n = night(session, calendar: calendar)
                if let kept = perDate[n.date], n.asleep <= kept.asleep { continue }
                perDate[n.date] = n
            }
            for n in perDate.values {
                if let kept = byDate[n.date], !beats(n, key, kept.night, kept.key) { continue }
                byDate[n.date] = (key, n)
            }
        }
        return byDate.mapValues { $0.night }
    }

    private static func beats(_ a: Night, _ aKey: String, _ b: Night, _ bKey: String) -> Bool {
        if a.staged != b.staged { return a.staged > b.staged }
        if a.asleep != b.asleep { return a.asleep > b.asleep }
        return aKey < bKey
    }

    // MARK: Week

    /// The detail screens' week from the watch's own samples: the nights of
    /// the 7 local days ending today (by `buildNights`, so the same night the
    /// phone picks), last night's stages when it has deep or REM sleep, and
    /// the steps of the 6 days before today. A 0 total is missing. With
    /// [earliest] (HealthKit's `earliestPermittedSampleDate`), a day whose
    /// read could start before it is left out: a night whose window (from
    /// noon the day before) or a steps day that begins earlier may be partial.
    public static func week(
        sleep: [SleepSample], dailySteps: [DaySteps], now: Date, timeZone: TimeZone, earliest: Date? = nil
    ) -> WatchWeek {
        let calendar = LocalDay.calendar(timeZone)
        let midnight = calendar.startOfDay(for: now)
        let today = LocalDay.string(now, calendar: calendar)
        // Local date -> how many days before today, for the 7 days ending today.
        var back: [String: Int] = [:]
        var readable: Set<String> = []
        for days in 0...6 {
            guard let start = calendar.date(byAdding: .day, value: -days, to: midnight) else { continue }
            let key = LocalDay.string(start, calendar: calendar)
            back[key] = days
            let dayBefore = calendar.date(byAdding: .day, value: -1, to: start) ?? start
            let nightWindow = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: dayBefore) ?? dayBefore
            if earliest.map({ nightWindow >= $0 }) ?? true { readable.insert(key) }
        }

        let nights = buildNights(sleep, calendar: calendar)
        var asleep: [String: Int] = [:]
        for (date, night) in nights where back[date] != nil && readable.contains(date) {
            if let minutes = night.asleep.nonZero { asleep[date] = minutes }
        }
        var stages: SleepStages?
        if let last = nights[today], readable.contains(today), last.deep + last.rem > 0 {
            stages = SleepStages(deep: last.deep, core: last.light, rem: last.rem, awake: last.awake)
        }

        var steps: [String: Int] = [:]
        for day in dailySteps {
            let key = LocalDay.string(day.start, calendar: calendar)
            guard let days = back[key], days >= 1 else { continue }
            if let earliest, day.start < earliest { continue }
            if let value = rounded(day.steps), value > 0 { steps[key] = value }
        }
        return WatchWeek(localDate: today, asleepMinutes: asleep, stages: stages, steps: steps)
    }

    // MARK: Heart

    /// The newest sample (by end time) ending on [day]; the first one on a tie.
    private static func latest(_ samples: [ValueSample], on day: String, calendar: Calendar) -> Double? {
        var best: ValueSample?
        for s in samples where LocalDay.string(s.to, calendar: calendar) == day {
            if let current = best, s.to <= current.to { continue }
            best = s
        }
        return best?.value
    }

    /// The mean of the samples inside that day's night, else the mean of the
    /// day's samples outside any night.
    private static func hrvOf(
        _ samples: [ValueSample], on day: String, nights: [String: Night], calendar: Calendar
    ) -> Double? {
        let ordered = nights.values.sorted { $0.date < $1.date }
        var overnight: [Double] = []
        var daytime: [Double] = []
        for s in samples {
            if let n = ordered.first(where: { s.from >= $0.start && s.to <= $0.end }) {
                if n.date == day { overnight.append(s.value) }
            } else if LocalDay.string(s.to, calendar: calendar) == day {
                daytime.append(s.value)
            }
        }
        let chosen = overnight.isEmpty ? daytime : overnight
        return chosen.isEmpty ? nil : chosen.reduce(0, +) / Double(chosen.count)
    }
}

private extension Int {
    /// A total of 0 minutes is missing, not "0m".
    var nonZero: Int? { self > 0 ? self : nil }
}
