import Foundation
import WidgetKit

#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// One render of one complication kind at `date`. The content is computed when the timeline is
/// built, from the file and the zone at that time; the extension never writes, copies or logs it.
struct ComplicationEntry: TimelineEntry {
    let date: Date
    let kind: WatchWidgetKind
    let content: ComplicationContent
    /// Energy in the low band: the value is shown in amber instead of mint.
    let lowBand: Bool
    let relevance: TimelineEntryRelevance?
}

/// Timeline for one kind. The watch app reloads the timelines when it writes a new file, so
/// once a file exists the policy is `.never` (no polling): entries only where the content
/// changes by itself (local midnight, the week's end, a session's 6 hour cutoff). With no
/// readable file (no App Group in an unsigned build, or before first unlock, since the file is
/// protected until then) it asks again in 15 minutes, as the phone widgets do, so the
/// complications recover after a restart without opening the app.
struct ComplicationProvider: TimelineProvider {
    let kind: WatchWidgetKind

    func placeholder(in context: Context) -> ComplicationEntry {
        entry(snapshot: nil, at: Date(), timeZone: .current)
    }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        completion(entry(snapshot: Self.readSnapshot(), at: Date(), timeZone: .current))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        let now = Date()
        let zone = TimeZone.current
        let snapshot = Self.readSnapshot()
        let entries = ComplicationRefresh.entryDates(snapshot: snapshot, now: now, timeZone: zone).map {
            entry(snapshot: snapshot, at: $0, timeZone: zone)
        }
        if snapshot == nil {
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60))))
        } else {
            completion(Timeline(entries: entries, policy: .never))
        }
    }

    /// The App Group file, or nil (open-app state) when the container, the file or a valid
    /// snapshot is missing.
    static func readSnapshot() -> ComplicationSnapshot? {
        guard let directory = ComplicationStore.groupDirectory() else { return nil }
        return ComplicationStore(directory: directory).read()
    }

    private func entry(snapshot: ComplicationSnapshot?, at date: Date, timeZone: TimeZone) -> ComplicationEntry {
        let content = WatchWidgetContent.content(kind, snapshot: snapshot, now: date, timeZone: timeZone)
        let score = ComplicationRefresh.relevance(kind, snapshot: snapshot, now: date, timeZone: timeZone)
        return ComplicationEntry(
            date: date, kind: kind, content: content,
            lowBand: kind == .energy && content.gauge != nil && snapshot?.health?.energyBand == "low",
            relevance: TimelineEntryRelevance(score: score))
    }
}
