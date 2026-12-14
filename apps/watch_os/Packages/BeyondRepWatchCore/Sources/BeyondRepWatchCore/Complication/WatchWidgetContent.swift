import Foundation

/// The complications, in the contract's order (shared with Wear OS).
public enum WatchWidgetKind: String, CaseIterable {
    case energy
    case nextWorkout = "next_workout"
    case train
    case weekly
    case sleep
    case restingHr = "resting_hr"
    case hrv
    case steps
    case activeKcal = "active_kcal"
    case recovery

    /// The WidgetKit kind string of this complication (`ComplicationWidgets.swift`), shared so
    /// the app reloads exactly the timelines the extension declares.
    public var widgetKind: String { "in.beyondrep.watch.\(rawValue)" }

    /// The SF Symbol a complication shows with the value, so a face says what the number is
    /// (Wear OS uses matching icons, `ComplicationIcons`).
    public var symbol: String {
        switch self {
        case .energy: return "bolt.fill"
        case .nextWorkout, .train: return "dumbbell.fill"
        case .weekly: return "calendar"
        case .sleep: return "bed.double.fill"
        case .restingHr: return "heart.fill"
        case .hrv: return "waveform.path.ecg"
        case .steps: return "figure.walk"
        case .activeKcal: return "flame.fill"
        case .recovery: return "figure.cooldown"
        }
    }
}

/// What one complication shows, for every family: `short` (circular, corner),
/// `long` (inline), `gauge`, `lines` (rectangular), `dots` (Weekly) and
/// `groups` (Recovery, at most 3).
public struct ComplicationContent: Equatable {
    public enum State: String, Equatable {
        case ready
        case openApp = "open_app"
    }

    public struct Gauge: Equatable {
        public let value: Int
        public let max: Int

        public init(value: Int, max: Int) {
            self.value = value
            self.max = max
        }
    }

    public let state: State
    public let short: String
    public let long: String
    /// The accessibility label.
    public let description: String
    public let link: WatchLink
    public let gauge: Gauge?
    public let lines: [String]
    public let dots: [Int]
    public let groups: [ComplicationSnapshot.Group]

    public init(
        state: State, short: String, long: String, description: String, link: WatchLink, gauge: Gauge? = nil,
        lines: [String] = [], dots: [Int] = [], groups: [ComplicationSnapshot.Group] = []
    ) {
        self.state = state
        self.short = short
        self.long = long
        self.description = description
        self.link = link
        self.gauge = gauge
        self.lines = lines
        self.dots = dots
        self.groups = groups
    }
}

/// Complication content from the snapshot file, by the rules of the
/// contract README ("Complication cases"), which the golden cases pin.
/// Missing is "—", never 0; health from another local date than `now`'s is
/// missing; a session started 6 hours or more ago is over.
public enum WatchWidgetContent {
    static let sessionLimit: TimeInterval = 6 * 60 * 60
    static let missing = GlanceState.missing

    public static func isHealth(_ kind: WatchWidgetKind) -> Bool {
        switch kind {
        case .energy, .sleep, .restingHr, .hrv, .steps, .activeKcal: return true
        case .nextWorkout, .train, .weekly, .recovery: return false
        }
    }

    /// Energy in the low band: the complication shows the value in amber instead of mint.
    public static func isLowBand(
        _ kind: WatchWidgetKind, content: ComplicationContent, snapshot: ComplicationSnapshot?
    ) -> Bool {
        kind == .energy && content.gauge != nil && snapshot?.health?.energyBand == "low"
    }

    /// False when the complication shows no value: the open-app state (no file) and the
    /// missing state ("—", whose accessibility label says the value is not available).
    public static func showsValue(_ kind: WatchWidgetKind, content: ComplicationContent) -> Bool {
        content.state == .ready && content.description != text(.labelNotAvailable, label(kind))
    }

    /// The session while it is still running at `now`.
    static func activeSession(_ snapshot: ComplicationSnapshot?, now: Date) -> ComplicationSnapshot.Session? {
        guard let session = snapshot?.session, let started = WatchTimestamp.date(session.startedAtUtc),
            now.timeIntervalSince(started) < sessionLimit
        else { return nil }
        return session
    }

    /// The week while local today is within it (start plus 6 days).
    static func currentWeek(_ snapshot: ComplicationSnapshot?, today: String) -> ComplicationSnapshot.Week? {
        guard let week = snapshot?.training?.week, let last = addDays(6, to: week.weekStartLocalDate),
            today <= last
        else { return nil }
        return week
    }

    /// Days between two `yyyy-MM-dd` dates, or nil when one does not parse.
    static func days(from start: String, to end: String) -> Int? {
        let calendar = LocalDay.calendar(TimeZone(identifier: "UTC")!)
        guard let a = day(start, calendar), let b = day(end, calendar) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    private static func addDays(_ count: Int, to text: String) -> String? {
        let calendar = LocalDay.calendar(TimeZone(identifier: "UTC")!)
        guard let start = day(text, calendar), let end = calendar.date(byAdding: .day, value: count, to: start)
        else { return nil }
        return LocalDay.string(end, calendar: calendar)
    }

    private static func day(_ text: String, _ calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    public static func content(
        _ kind: WatchWidgetKind, snapshot: ComplicationSnapshot?, now: Date, timeZone: TimeZone
    ) -> ComplicationContent {
        guard let snapshot else {
            let open = WatchWidgetStrings.english(.openApp)
            return ComplicationContent(state: .openApp, short: "", long: open, description: open, link: .home)
        }
        let today = LocalDay.string(now, calendar: LocalDay.calendar(timeZone))
        let health = snapshot.localDate == today ? snapshot.health : nil
        let session = activeSession(snapshot, now: now)

        switch kind {
        case .energy:
            guard let score = health?.energyScore, let word = bandWord(health?.energyBand) else {
                return missingContent(kind)
            }
            var lines = [String(score), word]
            if let asOf = health?.asOfUtc.flatMap(WatchTimestamp.date) {
                lines.append(text(.asOf, clock(asOf, timeZone: timeZone, uses24h: snapshot.uses24h)))
            }
            return ready(
                kind, short: String(score), long: text(.inlineEnergy, String(score), word),
                gauge: ComplicationContent.Gauge(value: score, max: 100), lines: lines)

        case .nextWorkout:
            if let session {
                let resume = text(.resume)
                return ready(
                    kind, short: resume, long: text(.joined, resume, session.title), link: .workout,
                    lines: [resume, session.title])
            }
            guard let up = snapshot.today else {
                // A round length means a program is active whose Next
                // workout did not reach the watch.
                if snapshot.training?.roundLength != nil { return missingContent(kind, link: .train) }
                return missingContent(kind, long: text(.chooseProgram), link: .train)
            }
            guard up.localDate == today else {
                return missingContent(kind, long: text(.openToUpdate), link: .home)
            }
            var lines = [up.title]
            let short: String
            let long: String
            if let position = snapshot.training?.nextPosition, let length = snapshot.training?.roundLength {
                let of = text(.positionOf, String(position), String(length))
                short = text(.fraction, String(position), String(length))
                long = text(.joined, up.title, of)
                lines.append(of)
            } else {
                short = missing
                long = up.title
            }
            if let exercises = up.exerciseCount, let sets = up.setCount {
                lines.append(countText(exercises: exercises, sets: sets))
            }
            return ready(kind, short: short, long: long, lines: lines)

        case .train:
            if let session {
                let resume = text(.resume)
                return ready(kind, short: resume, long: text(.joined, resume, session.title), link: .workout)
            }
            let train = text(.train)
            return ready(kind, short: train, long: train)

        case .weekly:
            guard let week = currentWeek(snapshot, today: today) else { return missingContent(kind) }
            let done = String(week.workoutsDone)
            guard let target = week.target else {
                return ready(kind, short: done, long: text(.weekDone, done), dots: week.dayCounts)
            }
            return ready(
                kind, short: text(.fraction, done, String(target)),
                long: text(.weekOfTarget, done, String(target)),
                gauge: ComplicationContent.Gauge(value: week.workoutsDone, max: target), dots: week.dayCounts)

        case .sleep:
            guard let minutes = health?.asleepMinutes else { return missingContent(kind) }
            let value = GlanceState.sleepText(minutes: minutes)
            var lines = [value]
            if let score = health?.sleepScore { lines.append(text(.sleepScoreLine, String(score))) }
            return ready(kind, short: value, long: text(.inlineSlept, value), lines: lines)

        case .restingHr:
            guard let bpm = health?.restingHrBpm else { return missingContent(kind) }
            return ready(kind, short: String(bpm), long: text(.inlineResting, String(bpm)))

        case .hrv:
            guard let ms = health?.hrvMs else { return missingContent(kind) }
            return ready(kind, short: String(ms), long: text(.inlineHrv, String(ms)))

        case .steps:
            guard let steps = health?.steps else { return missingContent(kind) }
            let value = count(steps)
            return ready(kind, short: value, long: text(.inlineSteps, value))

        case .activeKcal:
            guard let kcal = health?.activeKcal else { return missingContent(kind) }
            return ready(kind, short: String(kcal), long: text(.inlineKcal, String(kcal)))

        case .recovery:
            guard let training = snapshot.training, training.localDate == today else {
                return missingContent(kind)
            }
            guard !training.recovery.isEmpty else { return missingContent(kind, long: text(.noRecovery)) }
            let total = training.recovery.count
            let done = training.recovery.filter(\.recovered).count
            let shown = Array(training.recovery.prefix(3))
            return ready(
                kind, short: text(.fraction, String(done), String(total)),
                long: text(.recoveredOf, String(done), String(total)),
                gauge: ComplicationContent.Gauge(value: done, max: total),
                lines: shown.map(\.group) + [text(.estimatedRecovery)], groups: shown)
        }
    }

    // MARK: - Helpers

    private static func text(_ key: WatchWidgetText, _ args: String...) -> String {
        WatchWidgetStrings.fill(WatchWidgetStrings.english(key), args)
    }

    private static func label(_ kind: WatchWidgetKind) -> String {
        switch kind {
        case .energy: return text(.labelEnergy)
        case .nextWorkout: return text(.labelNextWorkout)
        case .train: return text(.train)
        case .weekly: return text(.labelWeekly)
        case .sleep: return text(.labelSleep)
        case .restingHr: return text(.labelRestingHr)
        case .hrv: return text(.labelHrv)
        case .steps: return text(.labelSteps)
        case .activeKcal: return text(.labelActiveKcal)
        case .recovery: return text(.labelRecovery)
        }
    }

    private static func defaultLink(_ kind: WatchWidgetKind) -> WatchLink {
        switch kind {
        case .energy: return .energy
        case .nextWorkout: return .today
        case .train, .weekly: return .train
        case .sleep: return .sleep
        case .restingHr: return .heart
        case .hrv: return .hrv
        case .steps: return .steps
        case .activeKcal: return .home
        case .recovery: return .recovery
        }
    }

    private static func ready(
        _ kind: WatchWidgetKind, short: String, long: String, link: WatchLink? = nil,
        gauge: ComplicationContent.Gauge? = nil, lines: [String] = [], dots: [Int] = [],
        groups: [ComplicationSnapshot.Group] = []
    ) -> ComplicationContent {
        ComplicationContent(
            state: .ready, short: short, long: long, description: long, link: link ?? defaultLink(kind),
            gauge: gauge, lines: lines, dots: dots, groups: groups)
    }

    private static func missingContent(_ kind: WatchWidgetKind, long: String? = nil, link: WatchLink? = nil)
        -> ComplicationContent
    {
        ComplicationContent(
            state: .ready, short: missing, long: long ?? missing,
            description: text(.labelNotAvailable, label(kind)), link: link ?? defaultLink(kind))
    }

    private static func bandWord(_ band: String?) -> String? {
        switch band {
        case "good": return text(.bandGood)
        case "fair": return text(.bandFair)
        case "low": return text(.bandLow)
        default: return nil
        }
    }

    private static func countText(exercises: Int, sets: Int) -> String {
        let e = exercises == 1 ? text(.exerciseOne) : text(.exerciseMany, String(exercises))
        let s = sets == 1 ? text(.setOne) : text(.setMany, String(sets))
        return text(.countPair, e, s)
    }

    /// en-US grouping ("6,400") whatever the watch's locale, as the cases pin.
    static func count(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// "8:42 AM" (ASCII space) or "08:42".
    static func clock(_ date: Date, timeZone: TimeZone, uses24h: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = uses24h ? "HH:mm" : "h:mm a"
        return formatter.string(from: date)
    }
}
