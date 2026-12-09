import Foundation

/// When the watch app wakes in the background to re-read its own HealthKit values, so the
/// complications move without the app being opened. The system decides the real time (the
/// preferred date is a hint and the budget is a few wake-ups per hour).
public enum BackgroundRefreshPlan {
    public static let interval: TimeInterval = 15 * 60
    public static func nextDate(after now: Date) -> Date { now.addingTimeInterval(interval) }
}
