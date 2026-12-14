import Foundation
import HealthKit
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// Reads today's sleep, steps, HRV and resting heart rate from the watch's own
/// HealthKit store for the Home tiles, and (`readWeek`) the last 7 nights,
/// last night's stages and the last 6 days' steps for the detail screens. A thin mapping: the day rules are in
/// `WatchHealthDerivation` (tested with the golden cases). Nothing is stored,
/// logged or sent; the result lives in `AppModel` memory only. A query that
/// fails or has no permission leaves only its own value missing; `read` also
/// names the fields whose query returned an error, so the app can keep the
/// value it already holds for them.
/// HealthKit's completion handler is not Sendable; it is called exactly once, from one task.
private final class CompletionBox: @unchecked Sendable {
    private let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    func call() { handler() }
}

final class HealthGlanceReader {
    private let store = HKHealthStore()

    /// True when HealthKit has not yet asked about the glance's types.
    func shouldRequestAuthorization() async -> Bool {
        await HealthAccess.shouldRequest(store: store)
    }

    func requestAuthorization() async {
        _ = await HealthAccess.request(store: store)
    }

    /// Wakes the app in the background when HealthKit gets new glance samples (steps, sleep, HRV,
    /// resting heart rate), so the complications follow without the app being opened. Needs the
    /// `healthkit.background-delivery` entitlement. Observer queries live only for this launch,
    /// so it runs at launch, when the app becomes active and after the permission answer; each
    /// call replaces the earlier queries (one that ended in an error before permission was given
    /// is thereby registered again). `onChange` finishes its read before `completion()` runs.
    /// HealthKit sets the real rate (steps at most hourly) from the same budget as refresh tasks.
    func startBackgroundDelivery(onChange: @escaping @Sendable () async -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        for query in observers { store.stop(query) }
        observers = []
        let types: [HKSampleType] = [
            HKQuantityType(.stepCount), HKCategoryType(.sleepAnalysis),
            HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.restingHeartRate),
        ]
        for type in types {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                guard error == nil else { completion(); return }
                let finish = CompletionBox(completion)
                Task {
                    await onChange()
                    finish.call()
                }
            }
            store.execute(query)
            observers.append(query)
            store.enableBackgroundDelivery(for: type, frequency: .immediate) { _, _ in }
        }
    }

    private var observers: [HKObserverQuery] = []

    /// [phoneAsOfUtc] is today's phone snapshot `as_of_utc`: when it lies in today so far, the
    /// watch's steps up to it are read too (the steps baseline), so the steps since the phone
    /// counted can be added to the phone's count. A failed baseline query leaves only the
    /// baseline out; it fails no field (the app keeps its held baseline for the same count).
    func read(now: Date, timeZone: TimeZone, phoneAsOfUtc: String?) async
        -> (health: WatchHealth, failed: Set<WatchHealthField>)
    {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let midnight = calendar.startOfDay(for: now)
        // Last night starts the evening before, so look back to noon yesterday.
        let yesterday = calendar.date(byAdding: .day, value: -1, to: midnight) ?? midnight.addingTimeInterval(-86_400)
        let noonYesterday = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: yesterday) ?? yesterday

        async let sleepSamples = self.samples(HKCategoryType(.sleepAnalysis), from: noonYesterday, to: now)
        async let hrvSamples = self.samples(HKQuantityType(.heartRateVariabilitySDNN), from: noonYesterday, to: now)
        async let rhrSamples = self.samples(HKQuantityType(.restingHeartRate), from: midnight, to: now)
        async let steps = self.stepCount(from: midnight, to: now)
        let baselineEnd = WatchHealthDerivation.stepsBaselineEnd(
            phoneAsOfUtc: phoneAsOfUtc, now: now, timeZone: timeZone)
        async let baselineSteps = self.stepCount(from: midnight, upTo: baselineEnd)

        let sleepRead = await sleepSamples
        let hrvRead = await hrvSamples
        let rhrRead = await rhrSamples
        let stepsRead = await steps
        let baselineRead = await baselineSteps
        // The HRV rule needs the night, so a failed sleep read fails both.
        var failed = Set<WatchHealthField>()
        if sleepRead == nil { failed.formUnion([.asleep, .hrv]) }
        if hrvRead == nil { failed.insert(.hrv) }
        if rhrRead == nil { failed.insert(.restingHr) }
        if stepsRead == nil { failed.insert(.steps) }

        let sleep = Self.sleepSamples(sleepRead ?? [])
        let health = WatchHealthDerivation.today(
            sleep: sleep,
            hrv: Self.values(hrvRead ?? [], unit: .secondUnit(with: .milli)),
            restingHr: Self.values(rhrRead ?? [], unit: .count().unitDivided(by: .minute())),
            steps: stepsRead, now: now, timeZone: timeZone,
            stepsBaseline: phoneAsOfUtc.flatMap { asOf in baselineRead.map { (phoneAsOfUtc: asOf, steps: $0) } })
        return (health, failed)
    }

    /// The detail screens' week: sleep from noon 7 days before today's
    /// midnight (the window of the oldest night shown) and each local day's
    /// steps for the 6 days before today. Never earlier than HealthKit's
    /// `earliestPermittedSampleDate`; `WatchHealthDerivation.week` drops what
    /// could be partial because of it. `failed` names a query that returned an
    /// error (`.asleep` for sleep, `.steps`), so the app keeps what it holds.
    func readWeek(now: Date, timeZone: TimeZone) async -> (week: WatchWeek, failed: Set<WatchHealthField>) {
        let calendar: Calendar = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return calendar
        }()
        let midnight = calendar.startOfDay(for: now)
        let oldestDay = calendar.date(byAdding: .day, value: -6, to: midnight) ?? midnight
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: oldestDay) ?? oldestDay
        let noonBefore = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: dayBefore) ?? dayBefore
        let earliest = store.earliestPermittedSampleDate()

        async let sleepSamples = self.samples(HKCategoryType(.sleepAnalysis), from: max(noonBefore, earliest), to: now)
        async let steps = self.dailySteps(from: oldestDay, to: midnight)
        let sleepRead = await sleepSamples
        let stepsRead = await steps
        var failed = Set<WatchHealthField>()
        if sleepRead == nil { failed.insert(.asleep) }
        if stepsRead == nil { failed.insert(.steps) }
        let week = WatchHealthDerivation.week(
            sleep: Self.sleepSamples(sleepRead ?? []), dailySteps: stepsRead ?? [], now: now, timeZone: timeZone,
            earliest: earliest)
        return (week, failed)
    }

    /// Each local day's step total from [start] to [end] (both local midnights), summed by
    /// HealthKit; a day without samples is left out. Nil when the query returned an error other
    /// than no data.
    private func dailySteps(from start: Date, to end: Date) async -> [DaySteps]? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        guard start < end else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: HKQuantityType(.stepCount), quantitySamplePredicate: predicate,
                options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    let noData = (error as? HKError)?.code == .errorNoData
                    continuation.resume(returning: noData ? [] : nil)
                    return
                }
                var days: [DaySteps] = []
                collection?.enumerateStatistics(from: start, to: end) { statistics, _ in
                    if let sum = statistics.sumQuantity()?.doubleValue(for: .count()) {
                        days.append(DaySteps(start: statistics.startDate, steps: sum))
                    }
                }
                continuation.resume(returning: days)
            }
            store.execute(query)
        }
    }

    private static func sleepSamples(_ samples: [HKSample]) -> [SleepSample] {
        samples.compactMap { sample -> SleepSample? in
            guard let category = sample as? HKCategorySample, let stage = Self.stage(category.value) else {
                return nil
            }
            return SleepSample(
                from: category.startDate, to: category.endDate, stage: stage,
                sourceKey: category.sourceRevision.source.bundleIdentifier)
        }
    }

    private static func stage(_ rawValue: Int) -> SleepStage? {
        switch HKCategoryValueSleepAnalysis(rawValue: rawValue) {
        case .inBed: return .inBed
        case .asleepUnspecified: return .asleepUnspecified
        case .asleepCore: return .light
        case .asleepDeep: return .deep
        case .asleepREM: return .rem
        case .awake: return .awake
        default: return nil
        }
    }

    private static func values(_ samples: [HKSample], unit: HKUnit) -> [ValueSample] {
        samples.compactMap { sample in
            (sample as? HKQuantitySample).map {
                ValueSample(from: $0.startDate, to: $0.endDate, value: $0.quantity.doubleValue(for: unit))
            }
        }
    }

    /// Samples overlapping the window; nil when the query returned an error.
    private func samples(_ type: HKSampleType, from start: Date, to end: Date) async -> [HKSample]? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil
            ) { _, samples, error in
                continuation.resume(returning: error == nil ? (samples ?? []) : nil)
            }
            store.execute(query)
        }
    }

    /// The steps from `start` to `end`; nil without an end (no baseline to read).
    private func stepCount(from start: Date, upTo end: Date?) async -> Double? {
        guard let end else { return nil }
        return await stepCount(from: start, to: end)
    }

    /// HealthKit's own sum (it merges overlapping sources); 0 when there are no
    /// samples (HealthKit reports that as errorNoData, which is not a failure);
    /// nil on any other error.
    private func stepCount(from start: Date, to end: Date) async -> Double? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: HKQuantityType(.stepCount), quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, error in
                if let error {
                    let noData = (error as? HKError)?.code == .errorNoData
                    continuation.resume(returning: noData ? 0 : nil)
                } else {
                    continuation.resume(returning: statistics?.sumQuantity()?.doubleValue(for: .count()) ?? 0)
                }
            }
            store.execute(query)
        }
    }
}
