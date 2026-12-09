import Foundation
import HealthKit
import WidgetKit

/// Keeps today's steps and active energy in the widget snapshot current while the app is closed
/// (ADR-0024 amendment). HealthKit background delivery wakes the app when new samples arrive;
/// this reads today's two sums natively and patches only `health.activity` inside the existing
/// App Group file with `SnapshotPatcher`, then reloads the widgets. Everything else in the file
/// stays as the Dart code wrote it. Nothing is logged, kept in memory afterwards or sent anywhere.
/// A sum HealthKit does not return (no samples, no permission) leaves the file as it is, never 0.
final class WidgetHealthRefresher {
  static let shared = WidgetHealthRefresher()

  private static let appGroup = "group.in.beyondrep.app"
  private let store = HKHealthStore()
  private var queries: [HKObserverQuery] = []

  /// Registers the observers; call at every launch (they live only for the process).
  func start() {
    guard HKHealthStore.isHealthDataAvailable(), queries.isEmpty else { return }
    let types = [HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned)]
    for type in types {
      let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
        guard error == nil, let self else {
          completion()
          return
        }
        self.refresh(completion)
      }
      store.execute(query)
      queries.append(query)
      store.enableBackgroundDelivery(for: type, frequency: .hourly) { _, _ in }
    }
  }

  /// A wake does nothing unless the snapshot file already holds connected health: users without
  /// health, without widgets or signed out cost one small file read.
  private func refresh(_ done: @escaping () -> Void) {
    WidgetLinkBridge.io.async {
      guard let file = Self.snapshotFile(), let data = try? Data(contentsOf: file),
        SnapshotPatcher.hasConnectedHealth(data)
      else {
        done()
        return
      }
      self.read(done)
    }
  }

  private static func snapshotFile() -> URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
      .appendingPathComponent("widgets", isDirectory: true).appendingPathComponent("snapshot.json")
  }

  private func read(_ done: @escaping () -> Void) {
    let now = Date()
    let start = Calendar.current.startOfDay(for: now)
    let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: [])
    var steps: Int?
    var kcal: Int?
    let group = DispatchGroup()
    func sum(_ type: HKQuantityType, _ unit: HKUnit, _ set: @escaping (Int) -> Void) {
      group.enter()
      let query = HKStatisticsQuery(
        quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum
      ) { _, statistics, error in
        if error == nil, let value = statistics?.sumQuantity()?.doubleValue(for: unit) {
          set(Int(value.rounded()))
        }
        group.leave()
      }
      store.execute(query)
    }
    // Zero steps is not data (the app's own rule on iOS).
    sum(HKQuantityType(.stepCount), .count()) { steps = $0 > 0 ? $0 : nil }
    sum(HKQuantityType(.activeEnergyBurned), .kilocalorie()) { kcal = $0 }
    group.notify(queue: WidgetLinkBridge.io) {
      defer { done() }
      guard steps != nil || kcal != nil,
        let container = FileManager.default.containerURL(
          forSecurityApplicationGroupIdentifier: WidgetHealthRefresher.appGroup)
      else { return }
      let directory = container.appendingPathComponent("widgets", isDirectory: true)
      var file = directory.appendingPathComponent("snapshot.json")
      guard let data = try? Data(contentsOf: file),
        let out = SnapshotPatcher.patched(
          data, steps: steps, activeKcal: kcal, now: Date(), zone: .current, readAt: now)
      else { return }
      do {
        try out.write(
          to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
        WidgetCenter.shared.reloadAllTimelines()
      } catch {
        // The earlier file stays; nothing is reported.
      }
    }
  }
}
