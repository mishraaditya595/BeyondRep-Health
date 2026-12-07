import Foundation

/// Everything here is evaluated from the snapshot and the device clock; scores are never recomputed.
public enum WidgetContent {
    static let maxRecoveryRows = 6

    public static func isExpired(_ s: Snapshot, now: Date) -> Bool { !(now < s.expiresAt) }

    public static func weekCurrent(_ s: Snapshot, now: Date, zone: TimeZone) -> Bool {
        let today = LocalDate.of(now, zone: zone).epochDay
        let start = s.training.week.weekStart.epochDay
        return today >= start && today <= start + 6
    }

    public static func healthState(_ s: Snapshot, now: Date) -> HealthState {
        guard let health = s.health else { return .notConnected }
        if isExpired(s, now: now) { return .expired }
        return health.stale ? .stale : .fresh
    }

    /// The no-snapshot message for every kind: "Open BeyondRep to set up", tap `noSnapshotLink`.
    public static let noSnapshotText = phrase(.openToSetUp)

    /// Tap target for `.noSnapshot`: the app's sign-in gate takes over.
    public static let noSnapshotLink = Links.today()

    public static func forKind(_ kind: WidgetKind, _ i: ContentInputs, metric: Metric = .energy) -> Content<KindBody> {
        switch kind {
        case .today: return today(i).map { KindBody.today($0) }
        case .nextWorkout: return nextWorkout(i).map { KindBody.nextWorkout($0) }
        case .energy: return energy(i).map { KindBody.energy($0) }
        case .weekly: return weekly(i).map { KindBody.weekly($0) }
        case .recovery: return recovery(i).map { KindBody.recovery($0) }
        case .sleep: return sleep(i).map { KindBody.sleep($0) }
        case .healthOverview: return healthOverview(i).map { KindBody.stats($0) }
        case .volume: return volume(i).map { KindBody.stats($0) }
        case .streak: return streak(i).map { KindBody.stats($0) }
        case .activity: return activity(i).map { KindBody.stats($0) }
        case .heart: return heart(i).map { KindBody.stats($0) }
        case .body: return body(i).map { KindBody.stats($0) }
        case .metric: return self.metric(i, metric).map { KindBody.stats($0) }
        case .train: return train(i).map { KindBody.nextWorkout($0) }
        case .steps: return steps(i).map { KindBody.stats($0) }
        case .restingHR: return restingHR(i).map { KindBody.stats($0) }
        case .hrv: return hrv(i).map { KindBody.stats($0) }
        }
    }

    public static func today(_ i: ContentInputs) -> Content<TodayBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        let session = c.nextWorkoutBody()
        let energy = c.energyBody()
        let sleep = c.sleepStat()
        let week = c.weekBody()
        let extras = [c.stepsStat(), c.restingStat()]
        let desc = session.contentDescription + energy.contentDescription + sleep.contentDescription
            + week.contentDescription
        let body = TodayBody(session: session, energy: energy, sleep: sleep, week: week, extras: extras, contentDescription: desc)
        return .ready(body: body, footer: c.footer(), link: Links.today())
    }

    public static func nextWorkout(_ i: ContentInputs) -> Content<NextWorkoutBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        let body = c.nextWorkoutBody()
        return .ready(body: body, footer: nil, link: body.link)
    }

    /// Lock Screen Train / Resume: the same body, but a tap opens the active session or the train tab,
    /// never a particular next workout.
    public static func train(_ i: ContentInputs) -> Content<NextWorkoutBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        let body = c.nextWorkoutBody()
        return .ready(body: body, footer: nil, link: body.resume ? Links.active() : Links.train())
    }

    public static func energy(_ i: ContentInputs) -> Content<EnergyBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: c.energyBody(), footer: c.footer(), link: Links.energy())
    }

    public static func weekly(_ i: ContentInputs) -> Content<WeekBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: c.weekBody(), footer: nil, link: Links.progress())
    }

    public static func recovery(_ i: ContentInputs) -> Content<RecoveryBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        // Stable descending sort by load, like Kotlin's sortedByDescending.
        let top = c.s.training.recovery.enumerated()
            .sorted { a, b in
                a.element.loadMilli != b.element.loadMilli
                    ? a.element.loadMilli > b.element.loadMilli : a.offset < b.offset
            }
            .prefix(maxRecoveryRows)
            .map { $0.element }
        let rows = top.map {
            RecoveryRow(
                group: $0.group, loadFraction: Float($0.loadMilli) / 1000, recovered: $0.recovered,
                colour: fatigueColour(loadMilli: $0.loadMilli, recovered: $0.recovered) ?? .training
            )
        }
        let levels = top.map { fatigueColour(loadMilli: $0.loadMilli, recovered: $0.recovered) }
        var rowDesc: [WidgetText] = []
        if rows.isEmpty {
            rowDesc = [phrase(.noRecovery)]
        } else {
            for (r, level) in zip(rows, levels) {
                rowDesc.append(valueText(r.group))
                if let level {
                    rowDesc.append(phrase(fatigueText(level)))
                    rowDesc.append(phrase(.loadPercent, percent(r.loadFraction)))
                } else {
                    rowDesc.append(phrase(.recovered))
                }
            }
        }
        let desc = [phrase(.labelRecovery)] + rowDesc + [phrase(.estimatedRecovery)]
        let body = RecoveryBody(
            rows: rows, empty: rows.isEmpty ? phrase(.noRecovery) : nil, colour: .training, contentDescription: desc
        )
        return .ready(body: body, footer: .estimate, link: Links.recovery())
    }

    /// Fatigue colour of a recovery bar: nil when recovered; light below 400, moderate below 700,
    /// else heavy (the boundary goes to the higher level).
    public static func fatigueColour(loadMilli: Int, recovered: Bool) -> MetricColour? {
        if recovered { return nil }
        if loadMilli < 400 { return .fatigueLight }
        if loadMilli < 700 { return .fatigueModerate }
        return .fatigueHeavy
    }

    static func fatigueText(_ colour: MetricColour) -> TextRes {
        switch colour {
        case .fatigueLight: return .fatigueLight
        case .fatigueModerate: return .fatigueModerate
        default: return .fatigueHeavy
        }
    }

    public static func sleep(_ i: ContentInputs) -> Content<SleepBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        let sl = c.hasValues ? c.s.health?.sleep : nil
        let asleep = Format.duration(minutes: sl?.asleepMinutes)
        let score = Format.count(sl?.score, locale: c.locale)
        let bars = [
            SleepBar(label: phrase(.labelDeep), value: Format.duration(minutes: sl?.deepMinutes), minutes: sl?.deepMinutes),
            SleepBar(label: phrase(.labelRem), value: Format.duration(minutes: sl?.remMinutes), minutes: sl?.remMinutes),
            SleepBar(label: phrase(.labelCore), value: Format.duration(minutes: sl?.coreMinutes), minutes: sl?.coreMinutes),
        ]
        let message = c.hs == .notConnected ? phrase(.connectHealth) : nil
        let note = c.staleNote(shown: asleep != Format.missing)
        var desc = describe(phrase(.labelSleep), asleep, note, message)
        desc += describe(phrase(.labelSleepScore), score, nil, nil)
        for bar in bars { desc += describe(bar.label, bar.value, nil, nil) }
        let body = SleepBody(
            asleep: asleep, score: score, bars: bars, colour: .sleep, note: note, message: message,
            contentDescription: desc
        )
        return .ready(body: body, footer: c.footer(), link: Links.sleep())
    }

    public static func healthOverview(_ i: ContentInputs) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        let stats = [
            c.energyStat(), c.sleepStat(), c.restingStat(), c.hrvStat(), c.stepsStat(), c.kcalStat(), c.weightStat(),
        ]
        return .ready(body: statsBody(stats), footer: c.footer(), link: Links.health())
    }

    public static func volume(_ i: ContentInputs) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: statsBody([c.volumeStat()]), footer: nil, link: Links.progress())
    }

    public static func streak(_ i: ContentInputs) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: statsBody([c.streakStat()]), footer: nil, link: Links.progress())
    }

    public static func activity(_ i: ContentInputs) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: statsBody([c.stepsStat(), c.kcalStat()]), footer: c.footer(), link: Links.activity())
    }

    public static func heart(_ i: ContentInputs) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: statsBody([c.restingStat(), c.hrvStat()]), footer: c.footer(), link: Links.heart())
    }

    public static func body(_ i: ContentInputs) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: statsBody([c.weightStat()]), footer: c.footer(), link: Links.body())
    }

    /// Lock Screen Steps.
    public static func steps(_ i: ContentInputs) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: statsBody([c.stepsStat()]), footer: c.footer(), link: Links.activity())
    }

    /// Lock Screen Resting HR.
    public static func restingHR(_ i: ContentInputs) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: statsBody([c.restingStat()]), footer: c.footer(), link: Links.heart())
    }

    /// Lock Screen HRV.
    public static func hrv(_ i: ContentInputs) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        return .ready(body: statsBody([c.hrvStat()]), footer: c.footer(), link: Links.heart())
    }

    public static func metric(_ i: ContentInputs, _ metric: Metric) -> Content<StatsBody> {
        guard let c = Ctx(i) else { return .noSnapshot }
        let stat: Stat
        let link: String
        let health: Bool
        switch metric {
        case .energy: (stat, link, health) = (c.energyStat(), Links.energy(), true)
        case .sleep: (stat, link, health) = (c.sleepStat(), Links.sleep(), true)
        case .steps: (stat, link, health) = (c.stepsStat(), Links.activity(), true)
        case .activeKcal: (stat, link, health) = (c.kcalStat(), Links.activity(), true)
        case .restingHR: (stat, link, health) = (c.restingStat(), Links.heart(), true)
        case .hrv: (stat, link, health) = (c.hrvStat(), Links.heart(), true)
        case .weight: (stat, link, health) = (c.weightStat(), Links.body(), true)
        case .volume: (stat, link, health) = (c.volumeStat(), Links.progress(), false)
        case .streak: (stat, link, health) = (c.streakStat(), Links.progress(), false)
        case .workoutsWeek: (stat, link, health) = (c.workoutsWeekStat(), Links.progress(), false)
        }
        return .ready(body: statsBody([stat]), footer: health ? c.footer() : nil, link: link)
    }

    /// The one-line text of the Lock Screen inline family; nil for kinds without an inline family.
    /// `resolve` turns a nested phrase (the energy band word, "2 of 4") into display text.
    /// Missing values give "—", never 0.
    public static func inline(
        _ kind: WidgetKind, _ i: ContentInputs, resolve: (WidgetText) -> String = WidgetStrings.english
    ) -> WidgetText? {
        switch kind {
        case .energy, .nextWorkout, .weekly, .sleep, .steps, .restingHR, .hrv: break
        default: return nil
        }
        guard let c = Ctx(i) else { return noSnapshotText }
        switch kind {
        case .energy:
            let e = c.energyBody()
            if let learning = e.learning { return learning }
            guard e.score != Format.missing, let word = e.bandText else { return valueText(Format.missing) }
            return phrase(.inlineEnergy, e.score, resolve(word))
        case .nextWorkout:
            let b = c.nextWorkoutBody()
            guard let title = b.title else { return b.message ?? valueText(Format.missing) }
            if b.resume { return phrase(.joined, resolve(phrase(.resume)), title) }
            if let position = b.position { return phrase(.joined, title, resolve(position)) }
            return valueText(title)
        case .weekly:
            return c.weekBody().summary
        case .sleep:
            let v = c.sleepStat().value
            return v == Format.missing ? valueText(v) : phrase(.inlineSlept, v)
        case .steps:
            let v = c.stepsStat().value
            return v == Format.missing ? valueText(v) : phrase(.inlineSteps, v)
        case .restingHR:
            let v = c.restingStat().value
            return v == Format.missing ? valueText(v) : phrase(.inlineResting, v)
        default:  // .hrv
            let v = c.hrvStat().value
            return v == Format.missing ? valueText(v) : phrase(.inlineHrv, v)
        }
    }

    // ---- shared helpers ----------------------------------------------------------------------

    static func statsBody(_ stats: [Stat]) -> StatsBody {
        StatsBody(stats: stats, contentDescription: stats.flatMap { $0.contentDescription })
    }

    static func percent(_ f: Float) -> String { "\(Int(f * 100))%" }

    static func describe(_ label: WidgetText, _ value: String, _ note: WidgetText?, _ message: WidgetText?) -> [WidgetText] {
        if let message { return [label, message] }
        if value == Format.missing { return [label, phrase(.notAvailable)] }
        var out = [label, valueText(value)]
        if let note { out.append(note) }
        return out
    }

    static func stat(_ label: WidgetText, _ value: String, _ colour: MetricColour, _ note: WidgetText?, _ message: WidgetText?) -> Stat {
        Stat(
            label: label, value: value, colour: colour, note: note, message: message,
            contentDescription: describe(label, value, note, message)
        )
    }
}

extension Stat {
    /// Sets the unit and speaks it after the value ("54", "bpm").
    func withUnit(_ unit: WidgetText) -> Stat {
        var copy = self
        copy.unit = unit
        if let at = contentDescription.firstIndex(of: valueText(value)) {
            copy.contentDescription.insert(unit, at: at + 1)
        }
        return copy
    }
}
