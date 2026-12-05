import Foundation

// Pure data model of contracts/widget_snapshot/v1. No SwiftUI, WidgetKit or UIKit types, so the
// package builds and tests on any Apple platform. A missing value is nil (an absent key), never 0.

public enum LoadUnit: Equatable { case kg, lb }

public enum Band: Equatable { case good, fair, low }

/// A calendar date without a time zone (the contract's `YYYY-MM-DD` fields).
public struct LocalDate: Equatable, Hashable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }
}

public struct Snapshot: Equatable {
    public let accountKey: String
    public let generatedAt: Date
    public let localDate: LocalDate
    public let expiresAt: Date
    public let load: LoadUnit
    public let uses24h: Bool
    public let training: Training
    public let health: Health?

    public init(
        accountKey: String, generatedAt: Date, localDate: LocalDate, expiresAt: Date,
        load: LoadUnit, uses24h: Bool, training: Training, health: Health?
    ) {
        self.accountKey = accountKey
        self.generatedAt = generatedAt
        self.localDate = localDate
        self.expiresAt = expiresAt
        self.load = load
        self.uses24h = uses24h
        self.training = training
        self.health = health
    }
}

public struct Training: Equatable {
    public let activeSession: ActiveSession?
    public let nextWorkout: NextWorkout?
    public let week: Week
    public let recovery: [RecoveryGroup]
    public let latestWorkout: LatestWorkout?

    public init(
        activeSession: ActiveSession?, nextWorkout: NextWorkout?, week: Week,
        recovery: [RecoveryGroup], latestWorkout: LatestWorkout?
    ) {
        self.activeSession = activeSession
        self.nextWorkout = nextWorkout
        self.week = week
        self.recovery = recovery
        self.latestWorkout = latestWorkout
    }
}

/// `source` is "phone" or "watch"; `kind` is "strength" or "activity".
public struct ActiveSession: Equatable {
    public let source: String
    public let kind: String
    public let title: String
    public let startedAt: Date
    public let paused: Bool

    public init(source: String, kind: String, title: String, startedAt: Date, paused: Bool) {
        self.source = source
        self.kind = kind
        self.title = title
        self.startedAt = startedAt
        self.paused = paused
    }
}

public struct NextWorkout: Equatable {
    public let programUuid: String
    public let planUuid: String
    public let programTitle: String
    public let workoutTitle: String
    public let position: Int
    public let roundLength: Int
    public let exerciseCount: Int
    public let setCount: Int
    public let muscleGroups: [String]

    public init(
        programUuid: String, planUuid: String, programTitle: String, workoutTitle: String,
        position: Int, roundLength: Int, exerciseCount: Int, setCount: Int, muscleGroups: [String]
    ) {
        self.programUuid = programUuid
        self.planUuid = planUuid
        self.programTitle = programTitle
        self.workoutTitle = workoutTitle
        self.position = position
        self.roundLength = roundLength
        self.exerciseCount = exerciseCount
        self.setCount = setCount
        self.muscleGroups = muscleGroups
    }
}

public struct Week: Equatable {
    public let weekStart: LocalDate
    public let workoutsDone: Int
    public let target: Int?
    public let dayCounts: [Int]
    public let trainingMinutes: Int
    public let volume: Int64?
    public let streakWeeks: Int

    public init(
        weekStart: LocalDate, workoutsDone: Int, target: Int?, dayCounts: [Int],
        trainingMinutes: Int, volume: Int64?, streakWeeks: Int
    ) {
        self.weekStart = weekStart
        self.workoutsDone = workoutsDone
        self.target = target
        self.dayCounts = dayCounts
        self.trainingMinutes = trainingMinutes
        self.volume = volume
        self.streakWeeks = streakWeeks
    }
}

public struct RecoveryGroup: Equatable {
    public let group: String
    public let loadMilli: Int
    public let recovered: Bool

    public init(group: String, loadMilli: Int, recovered: Bool) {
        self.group = group
        self.loadMilli = loadMilli
        self.recovered = recovered
    }
}

public struct LatestWorkout: Equatable {
    public let title: String
    public let finishedLocalDate: LocalDate
    public let durationMinutes: Int
    public let setCount: Int

    public init(title: String, finishedLocalDate: LocalDate, durationMinutes: Int, setCount: Int) {
        self.title = title
        self.finishedLocalDate = finishedLocalDate
        self.durationMinutes = durationMinutes
        self.setCount = setCount
    }
}

public struct Health: Equatable {
    public let stale: Bool
    public let energy: Energy?
    public let sleep: Sleep?
    public let heart: Heart?
    public let activity: Activity?
    public let body: Body?

    public init(stale: Bool, energy: Energy?, sleep: Sleep?, heart: Heart?, activity: Activity?, body: Body?) {
        self.stale = stale
        self.energy = energy
        self.sleep = sleep
        self.heart = heart
        self.activity = activity
        self.body = body
    }
}

public enum Energy: Equatable {
    case scored(score: Int, band: Band, headline: String, asOf: Date)
    case learning(daysLeft: Int)
}

/// `asleepMinutes` is required by the schema; the other values may be absent.
public struct Sleep: Equatable {
    public let asleepMinutes: Int
    public let score: Int?
    public let deepMinutes: Int?
    public let remMinutes: Int?
    public let coreMinutes: Int?

    public init(asleepMinutes: Int, score: Int?, deepMinutes: Int?, remMinutes: Int?, coreMinutes: Int?) {
        self.asleepMinutes = asleepMinutes
        self.score = score
        self.deepMinutes = deepMinutes
        self.remMinutes = remMinutes
        self.coreMinutes = coreMinutes
    }
}

public struct Heart: Equatable {
    public let restingBpm: Int?
    public let hrvMs: Int?

    public init(restingBpm: Int?, hrvMs: Int?) {
        self.restingBpm = restingBpm
        self.hrvMs = hrvMs
    }
}

public struct Activity: Equatable {
    public let steps: Int?
    public let activeKcal: Int?

    public init(steps: Int?, activeKcal: Int?) {
        self.steps = steps
        self.activeKcal = activeKcal
    }
}

public struct Body: Equatable {
    public let weightKg: Double
    public let measuredDate: LocalDate

    public init(weightKg: Double, measuredDate: LocalDate) {
        self.weightKg = weightKg
        self.measuredDate = measuredDate
    }
}
