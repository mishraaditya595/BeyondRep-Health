import XCTest
@testable import BeyondRepWidgetCore

final class WidgetContentTests: XCTestCase {
    private typealias T = TestSupport
    private var full: Snapshot!
    private let noon = TestSupport.date("2026-12-04T10:40:00Z")

    override func setUpWithError() throws {
        full = try T.load("full")
    }

    private func i(_ s: Snapshot?, _ now: Date? = nil, zone: TimeZone? = nil) -> ContentInputs {
        T.inputs(s, now: now, zone: zone)
    }

    func testNoSnapshotForEveryKind() {
        XCTAssertEqual(17, WidgetKind.allCases.count)
        for kind in WidgetKind.allCases {
            XCTAssertEqual(Content<KindBody>.noSnapshot, WidgetContent.forKind(kind, i(nil)), "\(kind)")
            if let text = WidgetContent.inline(kind, i(nil)) {
                XCTAssertEqual(WidgetContent.noSnapshotText, text, "\(kind)")
            }
        }
    }

    func testEnergyFresh() throws {
        let r = try ready(WidgetContent.energy(i(full)))
        XCTAssertEqual("72", r.body.score)
        XCTAssertEqual(72, r.body.scoreValue)
        XCTAssertEqual(.good, r.body.band)
        XCTAssertEqual(.energy, r.body.colour)
        XCTAssertEqual("06:45", r.body.asOf)
        XCTAssertEqual(Links.energy(), r.link)
        XCTAssertNil(r.footer)
    }

    func testEnergyLowUsesAmberTag() throws {
        let h = try XCTUnwrap(full.health)
        let low = Energy.scored(score: 31, band: .low, headline: "Take it easy", asOf: T.date("2026-12-04T06:45:00Z"))
        let s = T.replacing(full, health: T.health(h, energy: .some(low)))
        let b = try ready(WidgetContent.energy(i(s))).body
        XCTAssertEqual(.amber, b.tagColour)
        XCTAssertEqual(.energy, b.colour)
    }

    func testEnergyLearning() throws {
        let b = try ready(WidgetContent.energy(i(try T.load("energy_learning")))).body
        XCTAssertEqual(WidgetText(res: .daysToLearn, args: ["5"]), b.learning)
        XCTAssertEqual("—", b.score)
        XCTAssertNil(b.scoreValue)
    }

    func testExpiredHealthShowsMissing() throws {
        let r = try ready(WidgetContent.energy(i(full, full.expiresAt)))
        XCTAssertEqual("—", r.body.score)
        XCTAssertEqual(.update, r.footer)
        XCTAssertEqual(.expired, WidgetContent.healthState(full, now: full.expiresAt))
        XCTAssertTrue(WidgetContent.isExpired(full, now: full.expiresAt))
        XCTAssertEqual(.fresh, WidgetContent.healthState(full, now: noon))
    }

    func testExpiredAfterZoneChange() throws {
        let now = full.expiresAt.addingTimeInterval(1)
        let kiritimati = try XCTUnwrap(TimeZone(identifier: "Pacific/Kiritimati"))
        let r = try ready(WidgetContent.energy(i(full, now, zone: kiritimati)))
        XCTAssertEqual("—", r.body.score)
        XCTAssertEqual(.update, r.footer)
    }

    func testNotConnected() throws {
        let s = try T.load("training_only")
        let e = try ready(WidgetContent.energy(i(s)))
        XCTAssertEqual(WidgetText(res: .connectHealth), e.body.message)
        let today = try ready(WidgetContent.today(i(s))).body
        XCTAssertEqual("Upper A", today.session.title)
        XCTAssertEqual(.notConnected, WidgetContent.healthState(s, now: noon))
    }

    func testStaleShowsAsOf() throws {
        let s = T.replacing(full, health: T.health(try XCTUnwrap(full.health), stale: true))
        XCTAssertTrue(try ready(WidgetContent.energy(i(s))).body.stale)
        XCTAssertEqual(.stale, WidgetContent.healthState(s, now: noon))
        let steps = try ready(WidgetContent.activity(i(s))).body.stats[0]
        XCTAssertEqual(WidgetText(res: .asOf, args: ["10:30"]), steps.note)
    }

    func testMissingStepsIsDash() throws {
        let s = T.replacing(full, health: T.health(try XCTUnwrap(full.health), activity: .some(Activity(steps: nil, activeKcal: 310))))
        let stats = try ready(WidgetContent.activity(i(s))).body.stats
        XCTAssertEqual("—", stats[0].value)
        XCTAssertTrue(stats[0].contentDescription.contains(WidgetText(res: .notAvailable)))
        XCTAssertEqual("310", stats[1].value)
    }

    func testWeekBlockHiddenAfterRollover() throws {
        let now = T.date("2026-12-06T00:05:00Z")
        XCTAssertFalse(WidgetContent.weekCurrent(full, now: now, zone: T.utc))
        let w = try ready(WidgetContent.weekly(i(full, now))).body
        XCTAssertNil(w.dots)
        XCTAssertEqual(WidgetText(res: .value, args: ["—"]), w.summary)
        let n = try ready(WidgetContent.nextWorkout(i(full, now))).body
        XCTAssertEqual("Upper A", n.title)
        XCTAssertEqual("—", try ready(WidgetContent.volume(i(full, now))).body.stats[0].value)
    }

    func testWeekTargetText() throws {
        XCTAssertEqual(
            WidgetText(res: .weekOfTarget, args: ["2", "4"]),
            try ready(WidgetContent.weekly(i(full))).body.summary
        )
        XCTAssertEqual(
            WidgetText(res: .weekDone, args: ["2"]),
            try ready(WidgetContent.weekly(i(try T.load("no_program")))).body.summary
        )
        let w = try ready(WidgetContent.weekly(i(full))).body
        XCTAssertEqual([0, 1, 0, 1, 0, 0, 0], w.dots)
        XCTAssertEqual(5, w.todayIndex)
        XCTAssertEqual("1h 35m", w.trainingTime)
    }

    func testNextWorkoutResumeWhileActive() throws {
        let r = try ready(WidgetContent.nextWorkout(i(full)))
        XCTAssertEqual(Links.active(), r.link)
        XCTAssertEqual(WidgetText(res: .resume), r.body.label)
        let idle = try ready(WidgetContent.nextWorkout(i(T.idle(full))))
        XCTAssertEqual(Links.next(planUuid: "22222222-2222-4222-8222-222222222222"), idle.link)
        XCTAssertEqual(WidgetText(res: .positionOf, args: ["2", "4"]), idle.body.position)
        XCTAssertEqual("Chest, Back, Shoulders", idle.body.muscles)
        let noProgram = try T.load("no_program")
        let np = try ready(WidgetContent.nextWorkout(i(T.idle(noProgram))))
        XCTAssertEqual(Links.train(), np.link)
        XCTAssertEqual(WidgetText(res: .chooseProgram), np.body.message)
        XCTAssertEqual(Links.active(), try ready(WidgetContent.nextWorkout(i(noProgram))).link)
    }

    func testRecoveryTopSixByLoad() throws {
        let groups = (1...8).map { RecoveryGroup(group: "G\($0)", loadMilli: $0 * 100 % 900, recovered: $0 % 2 == 0) }
        let s = T.replacing(full, training: T.replacing(full.training, recovery: groups))
        let r = try ready(WidgetContent.recovery(i(s)))
        XCTAssertEqual(6, r.body.rows.count)
        let loads = r.body.rows.map { $0.loadFraction }
        XCTAssertEqual(loads.sorted(by: >), loads)
        XCTAssertEqual(.estimate, r.footer)
        XCTAssertEqual(Links.recovery(), r.link)
        XCTAssertEqual(.estimate, try ready(WidgetContent.recovery(i(s, s.expiresAt))).footer)
    }

    func testRecoveryRowsGetFatigueColours() throws {
        let groups = [
            RecoveryGroup(group: "A", loadMilli: 150, recovered: false),
            RecoveryGroup(group: "B", loadMilli: 400, recovered: false),
            RecoveryGroup(group: "C", loadMilli: 699, recovered: false),
            RecoveryGroup(group: "D", loadMilli: 700, recovered: false),
            RecoveryGroup(group: "E", loadMilli: 50, recovered: true),
        ]
        let s = T.replacing(full, training: T.replacing(full.training, recovery: groups))
        let rows = try ready(WidgetContent.recovery(i(s))).body.rows
        let byGroup = Dictionary(uniqueKeysWithValues: rows.map { ($0.group, $0.colour) })
        XCTAssertEqual(.fatigueLight, byGroup["A"])
        XCTAssertEqual(.fatigueModerate, byGroup["B"])
        XCTAssertEqual(.fatigueModerate, byGroup["C"])
        XCTAssertEqual(.fatigueHeavy, byGroup["D"])
        XCTAssertEqual(.training, byGroup["E"])
        XCTAssertNil(WidgetContent.fatigueColour(loadMilli: 50, recovered: true))
        XCTAssertEqual(.fatigueHeavy, WidgetContent.fatigueColour(loadMilli: 700, recovered: false))
    }

    func testRecoveryDescriptionSpeaksLevelBeforeLoad() throws {
        let groups = [RecoveryGroup(group: "Chest", loadMilli: 640, recovered: false)]
        let s = T.replacing(full, training: T.replacing(full.training, recovery: groups))
        let d = try ready(WidgetContent.recovery(i(s))).body.contentDescription
        let load = try XCTUnwrap(d.firstIndex(of: WidgetText(res: .loadPercent, args: ["64%"])))
        XCTAssertEqual(WidgetText(res: .fatigueModerate), d[load - 1])
    }

    func testMetricHealthWithoutConnection() throws {
        let r = try ready(WidgetContent.metric(i(try T.load("training_only")), .steps))
        XCTAssertEqual(WidgetText(res: .connectHealth), r.body.stats[0].message)
        XCTAssertEqual(Links.activity(), r.link)
    }

    func testMetricVolumeAndStreak() throws {
        XCTAssertEqual("8,400 kg", try ready(WidgetContent.metric(i(full), .volume)).body.stats[0].value)
        let st = try ready(WidgetContent.metric(i(full), .streak))
        XCTAssertEqual("3", st.body.stats[0].value)
        XCTAssertEqual(Links.progress(), st.link)
        XCTAssertNil(st.footer)
    }

    func testMetricKeys() {
        XCTAssertEqual(.weight, Metric.fromKey("weight"))
        XCTAssertEqual(.energy, Metric.fromKey(nil))
        XCTAssertEqual(.energy, Metric.fromKey("nonsense"))
        XCTAssertEqual(10, Metric.allCases.count)
        for m in Metric.allCases { XCTAssertEqual(m, Metric.fromKey(m.rawValue)) }
    }

    func testForKindMetricUsesTheMetric() throws {
        let r = try ready(WidgetContent.forKind(.metric, i(full), metric: .streak))
        guard case let .stats(body) = r.body else { return XCTFail("expected stats") }
        XCTAssertEqual("3", body.stats[0].value)
    }

    func testSleepAndOverview() throws {
        let sl = try ready(WidgetContent.sleep(i(full)))
        XCTAssertEqual("7h 15m", sl.body.asleep)
        XCTAssertEqual("81", sl.body.score)
        XCTAssertEqual(["1h 10m", "1h 35m", "4h 30m"], sl.body.bars.map { $0.value })
        let ov = try ready(WidgetContent.healthOverview(i(full)))
        XCTAssertEqual(7, ov.body.stats.count)
        XCTAssertEqual("78.4 kg", ov.body.stats[6].value)
        XCTAssertEqual(Links.health(), ov.link)
        let exp = try ready(WidgetContent.healthOverview(i(full, full.expiresAt)))
        XCTAssertTrue(exp.body.stats.allSatisfy { $0.value == "—" })
        XCTAssertEqual(.update, exp.footer)
    }

    func testTodayComposesEverything() throws {
        let r = try ready(WidgetContent.today(i(full)))
        XCTAssertEqual(Links.today(), r.link)
        XCTAssertEqual(Links.active(), r.body.session.link)
        XCTAssertEqual("72", r.body.energy.score)
        XCTAssertEqual("7h 15m", r.body.sleep.value)
        XCTAssertEqual(["6,400", "54"], r.body.extras.map { $0.value })
        XCTAssertNotNil(r.body.contentDescription.first)
    }

    func testNoWordingLeaks() {
        let banned = try? NSRegularExpression(pattern: "plan|readiness|rest.?day", options: [.caseInsensitive])
        for res in TextRes.allCases {
            let name = "\(res)"
            XCTAssertEqual(0, banned?.numberOfMatches(in: name, range: NSRange(name.startIndex..., in: name)), name)
        }
    }

    func testActiveSessionHidesNextWorkoutDetails() throws {
        let base = try XCTUnwrap(full.training.activeSession)
        let active = ActiveSession(source: "watch", kind: "activity", title: "Run", startedAt: base.startedAt, paused: false)
        let s = T.replacing(full, training: T.replacing(full.training, activeSession: .some(active)))
        let b = try ready(WidgetContent.nextWorkout(i(s))).body
        XCTAssertEqual("Run", b.title)
        XCTAssertEqual(WidgetText(res: .resume), b.label)
        XCTAssertNil(b.program)
        XCTAssertNil(b.position)
        XCTAssertNil(b.counts)
        XCTAssertNil(b.muscles)
        let t = try ready(WidgetContent.today(i(s))).body.session
        XCTAssertEqual("Run", t.title)
        XCTAssertNil(t.position)
    }

    func testNoSnapshotTextAndLink() {
        XCTAssertEqual(WidgetText(res: .openToSetUp), WidgetContent.noSnapshotText)
        XCTAssertEqual(Links.today(), WidgetContent.noSnapshotLink)
    }

    func testNotConnectedBeatsExpired() throws {
        let s = try T.load("training_only")
        let later = s.expiresAt.addingTimeInterval(5)
        XCTAssertEqual(.notConnected, WidgetContent.healthState(s, now: later))
        let r = try ready(WidgetContent.energy(i(s, later)))
        XCTAssertEqual(WidgetText(res: .connectHealth), r.body.message)
        XCTAssertNil(r.footer)
    }

    func testLearningWhenExpiredShowsMissing() throws {
        let s = try T.load("energy_learning")
        let r = try ready(WidgetContent.energy(i(s, s.expiresAt)))
        XCTAssertEqual("—", r.body.score)
        XCTAssertNil(r.body.learning)
        XCTAssertEqual(.update, r.footer)
    }

    func testLearningSingularDay() throws {
        let s = T.replacing(full, health: T.health(try XCTUnwrap(full.health), energy: .some(Energy.learning(daysLeft: 1))))
        XCTAssertEqual(WidgetText(res: .dayToLearn), try ready(WidgetContent.energy(i(s))).body.learning)
    }

    func testStaleWeightKeepsAsOfAndDate() throws {
        let s = T.replacing(full, health: T.health(try XCTUnwrap(full.health), stale: true))
        let w = try ready(WidgetContent.body(i(s))).body.stats[0]
        XCTAssertEqual(WidgetText(res: .asOf, args: ["10:30"]), w.note)
        XCTAssertEqual(WidgetText(res: .value, args: ["Dec 3"]), w.detail)
    }

    func testRecoveryDescriptionAlwaysEndsWithEstimate() throws {
        let empty = T.replacing(full, training: T.replacing(full.training, recovery: []))
        XCTAssertEqual(
            WidgetText(res: .estimatedRecovery),
            try ready(WidgetContent.recovery(i(empty))).body.contentDescription.last
        )
        let d = try ready(WidgetContent.recovery(i(full))).body.contentDescription
        XCTAssertEqual(WidgetText(res: .estimatedRecovery), d.last)
        XCTAssertTrue(d.contains(WidgetText(res: .loadPercent, args: ["64%"])))
        XCTAssertTrue(d.contains(WidgetText(res: .recovered)))
    }

    func testMetricEnergyStaleShowsAsOf() throws {
        let asOf = WidgetText(res: .asOf, args: ["06:45"])
        XCTAssertNil(try ready(WidgetContent.metric(i(full), .energy)).body.stats[0].note)
        let stale = T.replacing(full, health: T.health(try XCTUnwrap(full.health), stale: true))
        XCTAssertEqual(asOf, try ready(WidgetContent.metric(i(stale), .energy)).body.stats[0].note)
        XCTAssertNil(try ready(WidgetContent.today(i(full))).body.energy.staleNote)
        XCTAssertEqual(asOf, try ready(WidgetContent.today(i(stale))).body.energy.staleNote)
    }

    func testHealthOverviewShowsAsOfWhenOnlyEnergyIsStale() throws {
        let h = try XCTUnwrap(full.health)
        let only = Health(stale: true, energy: h.energy, sleep: nil, heart: nil, activity: nil, body: nil)
        let stats = try ready(WidgetContent.healthOverview(i(T.replacing(full, health: only)))).body.stats
        XCTAssertEqual(WidgetText(res: .asOf, args: ["06:45"]), stats[0].note)
    }

    func testRestingHrAndHrvCarryUnits() throws {
        let stats = try ready(WidgetContent.heart(i(full))).body.stats
        XCTAssertEqual(WidgetText(res: .unitBpm), stats[0].unit)
        XCTAssertEqual(WidgetText(res: .unitMs), stats[1].unit)
        XCTAssertNil(try ready(WidgetContent.activity(i(full))).body.stats[0].unit)
        XCTAssertTrue(stats[0].contentDescription.contains(WidgetText(res: .unitBpm)))
        XCTAssertTrue(stats[1].contentDescription.contains(WidgetText(res: .unitMs)))
    }

    // ---- Lock Screen accessory kinds ------------------------------------------------------

    func testTrainLinkIsActiveWhileRunningElseTrain() throws {
        let running = try ready(WidgetContent.train(i(full)))
        XCTAssertEqual(Links.active(), running.link)
        XCTAssertTrue(running.body.resume)
        let idle = try ready(WidgetContent.train(i(T.idle(full))))
        XCTAssertEqual(Links.train(), idle.link)
        XCTAssertFalse(idle.body.resume)
        XCTAssertEqual(Links.train(), try ready(WidgetContent.train(i(T.idle(try T.load("no_program"))))).link)
    }

    func testStepsRestingHrAndHrvAccessories() throws {
        let steps = try ready(WidgetContent.steps(i(full)))
        XCTAssertEqual(["6,400"], steps.body.stats.map { $0.value })
        XCTAssertEqual(Links.activity(), steps.link)
        let rhr = try ready(WidgetContent.restingHR(i(full)))
        XCTAssertEqual(["54"], rhr.body.stats.map { $0.value })
        XCTAssertEqual(Links.heart(), rhr.link)
        let hrv = try ready(WidgetContent.hrv(i(full)))
        XCTAssertEqual(["62"], hrv.body.stats.map { $0.value })
        XCTAssertEqual(Links.heart(), hrv.link)
        let missing = try ready(WidgetContent.steps(i(full, full.expiresAt)))
        XCTAssertEqual(["—"], missing.body.stats.map { $0.value })
        XCTAssertEqual(.update, missing.footer)
    }

    private func inline(_ kind: WidgetKind, _ s: Snapshot?, _ now: Date? = nil) throws -> String {
        WidgetStrings.english(try XCTUnwrap(WidgetContent.inline(kind, i(s, now))))
    }

    func testInlineStrings() throws {
        XCTAssertEqual("Energy 72 · Good", try inline(.energy, full))
        XCTAssertEqual("2 of 4 this week", try inline(.weekly, full))
        XCTAssertEqual("Slept 7h 15m", try inline(.sleep, full))
        XCTAssertEqual("6,400 steps", try inline(.steps, full))
        XCTAssertEqual("Resting 54 bpm", try inline(.restingHR, full))
        XCTAssertEqual("HRV 62 ms", try inline(.hrv, full))
        XCTAssertEqual("Resume · Upper A", try inline(.nextWorkout, full))
        XCTAssertEqual("Upper A · 2 of 4", try inline(.nextWorkout, T.idle(full)))
    }

    func testInlineMissingIsDashAndOthersAreNil() throws {
        let expired = full.expiresAt
        for kind in [WidgetKind.energy, .sleep, .steps, .restingHR, .hrv] {
            XCTAssertEqual("—", try inline(kind, full, expired), "\(kind)")
        }
        XCTAssertEqual("—", try inline(.weekly, full, T.date("2026-12-06T00:05:00Z")))
        XCTAssertEqual("Open BeyondRep to set up", try inline(.sleep, nil))
        XCTAssertNil(WidgetContent.inline(.today, i(full)))
        XCTAssertNil(WidgetContent.inline(.train, i(full)))
        XCTAssertEqual(
            "Choose a program in BeyondRep",
            try inline(.nextWorkout, T.idle(try T.load("no_program")))
        )
    }

    // ---- date helpers ---------------------------------------------------------------------

    func testEpochDay() {
        XCTAssertEqual(0, LocalDate(year: 1970, month: 1, day: 1).epochDay)
        XCTAssertEqual(11_017, LocalDate(year: 2000, month: 3, day: 1).epochDay)
        XCTAssertEqual(
            7, LocalDate(year: 2026, month: 12, day: 6).epochDay - LocalDate(year: 2026, month: 11, day: 29).epochDay
        )
        XCTAssertEqual(LocalDate(year: 2026, month: 12, day: 4), LocalDate.of(T.date("2026-12-04T23:30:00Z"), zone: T.utc))
        let kolkata = TimeZone(identifier: "Asia/Kolkata")!
        XCTAssertEqual(LocalDate(year: 2026, month: 12, day: 5), LocalDate.of(T.date("2026-12-04T23:30:00Z"), zone: kolkata))
    }
}
