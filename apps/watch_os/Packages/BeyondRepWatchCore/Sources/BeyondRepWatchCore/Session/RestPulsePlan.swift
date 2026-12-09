import Foundation

/// One haptic pulse of a running rest.
public enum RestPulse: Equatable, Sendable {
    case warning(Date)
    case end(Date)
}

/// The pulses still due for a rest deadline. Same rule as the phone's Dart
/// `restAlertsFor`: a light warning 10 s before the deadline (only when that
/// moment is still ahead) and the end at the deadline, kept for up to 5 s
/// after it so a rest that just finished still buzzes.
public enum RestPulsePlan {
    public static let warningLead: TimeInterval = 10
    public static let staleLimit: TimeInterval = 5

    public static func pulses(deadline: Date?, now: Date) -> [RestPulse] {
        guard let deadline, now.timeIntervalSince(deadline) <= staleLimit else { return [] }
        let warningAt = deadline.addingTimeInterval(-warningLead)
        var result: [RestPulse] = []
        if warningAt > now { result.append(.warning(warningAt)) }
        result.append(.end(deadline))
        return result
    }
}
