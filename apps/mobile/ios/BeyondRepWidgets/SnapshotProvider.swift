import Foundation
import WidgetKit

/// One render of a widget: the snapshot (nil when absent or invalid) at `date` in the device zone.
struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
    let zone: TimeZone

    var inputs: ContentInputs { ContentInputs(snapshot: snapshot, now: date, zone: zone) }
}

/// Read-only access to the snapshot the app writes into the App Group (ADR-0024). The extension
/// never writes, copies or logs it.
enum SnapshotStore {
    static let appGroup = "group.in.beyondrep.app"
    static let relativePath = "widgets/snapshot.json"

    /// nil when the container, the file or a valid snapshot is missing (also before first unlock,
    /// since the file is protected until then): widgets show "Open BeyondRep to set up".
    static func load() -> Snapshot? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            return nil
        }
        return SnapshotReader.read(url: container.appendingPathComponent(relativePath))
    }

    /// One entry per refresh time: now, the snapshot expiry and the next local Sunday 00:00.
    static func entries(snapshot: Snapshot?, now: Date = Date(), zone: TimeZone = .current) -> [SnapshotEntry] {
        RefreshTime.entryDates(snapshot: snapshot, now: now, zone: zone).map {
            SnapshotEntry(date: $0, snapshot: snapshot, zone: zone)
        }
    }
}

/// Timeline for every fixed widget kind. The file is read once per timeline; the app reloads the
/// timelines when it writes a new snapshot, so the policy is `.never` (no polling) once a snapshot
/// exists. With no snapshot (also before first unlock) it asks again in 15 minutes, so widgets recover
/// after a restart without opening the app.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: nil, zone: .current)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        if context.isPreview {
            completion(SampleSnapshot.entry())
        } else {
            completion(SnapshotEntry(date: Date(), snapshot: SnapshotStore.load(), zone: .current))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = SnapshotStore.load()
        let entries = SnapshotStore.entries(snapshot: snapshot)
        if snapshot == nil {
            completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(15 * 60))))
        } else {
            completion(Timeline(entries: entries, policy: .never))
        }
    }
}

/// Clearly made-up data for the widget gallery only; never the person's own values.
enum SampleSnapshot {
    static func entry(now: Date = Date(), zone: TimeZone = .current) -> SnapshotEntry {
        SnapshotEntry(date: now, snapshot: snapshot(now: now, zone: zone), zone: zone)
    }

    static func snapshot(now: Date, zone: TimeZone) -> Snapshot {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let today = LocalDate.of(now, zone: zone)
        let weekday = cal.component(.weekday, from: now) // 1 is Sunday
        let sunday = cal.date(byAdding: .day, value: 1 - weekday, to: now) ?? now
        let counts = (0..<7).map { $0 == 1 || $0 == 3 ? 1 : 0 }
        let training = Training(
            activeSession: nil,
            nextWorkout: NextWorkout(
                programUuid: "00000000-0000-4000-8000-000000000001",
                planUuid: "00000000-0000-4000-8000-000000000002",
                programTitle: "Sample Program", workoutTitle: "Upper A", position: 2, roundLength: 4,
                exerciseCount: 5, setCount: 15, muscleGroups: ["Chest", "Back", "Shoulders"]
            ),
            week: Week(
                weekStart: LocalDate.of(sunday, zone: zone), workoutsDone: 2, target: 4, dayCounts: counts,
                trainingMinutes: 95, volume: 8400, streakWeeks: 3
            ),
            recovery: [
                RecoveryGroup(group: "Chest", loadMilli: 700, recovered: false),
                RecoveryGroup(group: "Back", loadMilli: 450, recovered: false),
                RecoveryGroup(group: "Legs", loadMilli: 0, recovered: true),
            ],
            latestWorkout: nil
        )
        let health = Health(
            stale: false,
            energy: .scored(score: 72, band: .good, headline: "", asOf: now),
            sleep: Sleep(asleepMinutes: 435, score: 85, deepMinutes: 70, remMinutes: 95, coreMinutes: 270),
            heart: Heart(restingBpm: 54, hrvMs: 62),
            activity: Activity(steps: 6400, activeKcal: 420),
            body: Body(weightKg: 78.4, measuredDate: today)
        )
        return Snapshot(
            accountKey: "sample", generatedAt: now, localDate: today,
            expiresAt: now.addingTimeInterval(24 * 60 * 60), load: .kg, uses24h: false,
            training: training, health: health
        )
    }
}
