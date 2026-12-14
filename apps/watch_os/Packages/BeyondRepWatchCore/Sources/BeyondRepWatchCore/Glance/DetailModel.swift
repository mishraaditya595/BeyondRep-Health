import Foundation

public struct DayPoint: Equatable {
    public let date: Date
    /// One-letter weekday ("M").
    public let label: String
    /// Nil for a day the phone sent no value for; never 0 for missing.
    public let value: Int?
    public let isToday: Bool

    public init(date: Date, label: String, value: Int?, isToday: Bool) {
        self.date = date
        self.label = label
        self.value = value
        self.isToday = isToday
    }
}

public struct SleepStages: Equatable {
    public let deep: Int
    public let core: Int
    public let rem: Int
    public let awake: Int

    public init(deep: Int, core: Int, rem: Int, awake: Int) {
        self.deep = deep
        self.core = core
        self.rem = rem
        self.awake = awake
    }
}

/// One metric's detail screen: today, the phone's usual and the 7 days ending
/// today, from today's `health_snapshot`. Today's number is the merged one
/// (the watch fills in what the phone did not send). For sleep and steps the
/// watch's own week (`WatchWeek`) fills the days the phone sent no value for,
/// and gives last night's stages when the phone sent no sleep. Nothing is
/// computed here beyond the week average; scores and usual values come only
/// from the phone.
public struct DetailModel: Equatable {
    public let title: String
    public let value: String
    public let unit: String?
    public let caption: String?
    public let usual: Int?
    /// Always 7 days ending today, oldest first.
    public let week: [DayPoint]
    /// Only when the snapshot has all four stage keys.
    public let stages: SleepStages?
    /// Mean of the days with a value, rounded; nil when none has one.
    public let weekAverage: Int?

    public init(
        title: String, value: String, unit: String?, caption: String?, usual: Int?, week: [DayPoint],
        stages: SleepStages?, weekAverage: Int?
    ) {
        self.title = title
        self.value = value
        self.unit = unit
        self.caption = caption
        self.usual = usual
        self.week = week
        self.stages = stages
        self.weekAverage = weekAverage
    }

    /// Nil when nothing is bound, or when there is neither a snapshot for
    /// today's local date nor a value the watch read for this metric (today's
    /// or in its week), so yesterday's week is never shown. [watch] and
    /// [watchWeek] are memory only; one for another local date is ignored.
    public static func make(
        metric: Metric, journal: WatchJournal, now: Date, timeZone: TimeZone, locale: Locale,
        watch: WatchHealth? = nil, watchWeek: WatchWeek? = nil
    ) throws -> DetailModel? {
        let calendar = LocalDay.calendar(timeZone)
        let today = LocalDay.string(now, calendar: calendar)
        try journal.purgeHealth(exceptLocalDate: today)
        guard let binding = try journal.binding() else { return nil }
        var snapshot: [String: Any]?
        if let message = try journal.health(accountKey: binding.accountKey, forLocalDate: today),
            case .healthSnapshot(_, let raw) = message.body
        {
            snapshot = raw
        }
        let merged = HealthMerge.today(snapshot: snapshot, watch: watch.flatMap { $0.localDate == today ? $0 : nil })
        let ownWeek = watchWeek.flatMap { $0.localDate == today ? $0 : nil }

        func int(_ value: Any?) -> Int? { HealthMerge.int(value) }
        let raw = snapshot ?? [:]
        let sleep = raw["sleep"] as? [String: Any]
        let info: (title: String, unit: String?, weekKey: String, top: Int?, usual: Int?)
        switch metric {
        case .sleep:
            info = ("Sleep", nil, "asleep_minutes", merged.sleepMinutes, nil)
        case .restingHr:
            info = (
                "Resting HR", "bpm", "resting_hr_bpm", merged.restingHr, int(raw["resting_hr_usual_bpm"])
            )
        case .hrv:
            info = ("HRV", "ms", "hrv_ms", merged.hrv, int(raw["hrv_usual_ms"]))
        case .steps:
            info = ("Steps", nil, "steps", merged.steps, nil)
        }

        let (title, unit, weekKey, top, usual) = info
        // The phone's value for a day wins; the watch's own week fills the rest.
        let watchDays: [String: Int]
        switch metric {
        case .sleep: watchDays = ownWeek?.asleepMinutes ?? [:]
        case .steps: watchDays = ownWeek?.steps ?? [:]
        case .restingHr, .hrv: watchDays = [:]
        }

        var days: [String: [String: Any]] = [:]
        for case let day as [String: Any] in raw["week"] as? [Any] ?? [] {
            if let date = day["local_date"] as? String { days[date] = day }
        }
        let labeler = DateFormatter()
        labeler.calendar = calendar
        labeler.locale = locale
        labeler.timeZone = timeZone
        labeler.dateFormat = "EEEEE"
        let startOfToday = calendar.startOfDay(for: now)
        var week: [DayPoint] = []
        for back in stride(from: 6, through: 0, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: -back, to: startOfToday) else { continue }
            let key = LocalDay.string(date, calendar: calendar)
            var value = int(days[key]?[weekKey]) ?? watchDays[key]
            // Today's point is the merged number the tile shows.
            if back == 0, let top { value = top }
            week.append(DayPoint(date: date, label: labeler.string(from: date), value: value, isToday: back == 0))
        }

        let present = week.compactMap { $0.value }
        // Without a snapshot only a value the watch read gives a screen.
        if snapshot == nil, present.isEmpty { return nil }
        let average = present.isEmpty
            ? nil : Int((Double(present.reduce(0, +)) / Double(present.count)).rounded())

        let shown = top ?? week.last?.value
        let value: String
        if let shown {
            switch metric {
            case .sleep: value = GlanceState.sleepText(minutes: shown)
            case .steps:
                let count = NumberFormatter()
                count.locale = locale
                count.numberStyle = .decimal
                value = count.string(from: NSNumber(value: shown)) ?? String(shown)
            default: value = String(shown)
            }
        } else {
            value = GlanceState.missing
        }

        var caption: String?
        switch metric {
        case .sleep: caption = int(sleep?["score"]).map { "Score \($0)" }
        case .restingHr, .hrv: caption = usual.map { "Usual \($0) \(unit ?? "")" }
        case .steps: caption = "So far today"
        }

        var stages: SleepStages?
        if let sleep, let deep = int(sleep["deep_minutes"]), let core = int(sleep["core_minutes"]),
            let rem = int(sleep["rem_minutes"]), let awake = int(sleep["awake_minutes"]), metric == .sleep
        {
            stages = SleepStages(deep: deep, core: core, rem: rem, awake: awake)
        } else if sleep == nil, metric == .sleep {
            // The phone sent no night, so last night is the watch's own; a
            // phone night without stages may be another source's, so it keeps none.
            stages = ownWeek?.stages
        }

        return DetailModel(
            title: title, value: value, unit: unit, caption: caption, usual: usual, week: week, stages: stages,
            weekAverage: average)
    }
}
