import Foundation

/// Keys of the watch complication text. A key the phone widgets also use
/// (`WidgetStrings.swift` in BeyondRepWidgetCore) has the phone's name and
/// English; `tool/test_watch_widget_strings.py` checks both tables.
public enum WatchWidgetText: String, CaseIterable {
    case resume
    case weekOfTarget
    case weekDone
    case asOf
    case bandGood
    case bandFair
    case bandLow
    case positionOf
    case chooseProgram
    case openToUpdate
    case noRecovery
    case estimatedRecovery
    case joined
    case inlineEnergy
    case inlineSlept
    case inlineSteps
    case inlineResting
    case inlineHrv
    case labelEnergy
    case labelSleep
    case labelSteps
    case labelActiveKcal
    case labelRestingHr
    case labelHrv
    case labelWeekly
    case labelRecovery
    case labelNextWorkout
    case labelSleepScore
    case labelTrainingTime
    case labelVolume
    case labelStreak
    case openApp
    case train
    case fraction
    case inlineKcal
    case recoveredOf
    case labelNotAvailable
    case sleepScoreLine
    case heartNow
    case labelHeartNow
    case exerciseOne
    case exerciseMany
    case setOne
    case setMany
    case countPair
}

/// English text of every `WatchWidgetText`, with the phone's `%1$s`
/// placeholders. The switch has no default, so a new key fails to compile.
public enum WatchWidgetStrings {
    // One case per line: tool/test_watch_widget_strings.py parses `case .name: return "english"`.
    public static func english(_ key: WatchWidgetText) -> String {
        switch key {
        case .resume: return "Resume"
        case .weekOfTarget: return "%1$s of %2$s this week"
        case .weekDone: return "%1$s this week"
        case .asOf: return "As of %1$s"
        case .bandGood: return "Good"
        case .bandFair: return "Fair"
        case .bandLow: return "Low"
        case .positionOf: return "%1$s of %2$s"
        case .chooseProgram: return "Choose a program in BeyondRep"
        case .openToUpdate: return "Open BeyondRep to update"
        case .noRecovery: return "No muscle groups yet"
        case .estimatedRecovery: return "Estimated recovery"
        case .joined: return "%1$s · %2$s"
        case .inlineEnergy: return "Energy %1$s · %2$s"
        case .inlineSlept: return "Slept %1$s"
        case .inlineSteps: return "%1$s steps"
        case .inlineResting: return "Resting %1$s bpm"
        case .inlineHrv: return "HRV %1$s ms"
        case .labelEnergy: return "Energy"
        case .labelSleep: return "Sleep"
        case .labelSteps: return "Steps"
        case .labelActiveKcal: return "Active kcal"
        case .labelRestingHr: return "Resting HR"
        case .labelHrv: return "HRV"
        case .labelWeekly: return "Weekly training"
        case .labelRecovery: return "Muscle recovery"
        case .labelNextWorkout: return "Next workout"
        case .labelSleepScore: return "Sleep score"
        case .labelTrainingTime: return "Training time"
        case .labelVolume: return "Volume"
        case .labelStreak: return "Weeks in a row"
        case .openApp: return "Open BeyondRep"
        case .train: return "Train"
        case .fraction: return "%1$s/%2$s"
        case .inlineKcal: return "%1$s kcal"
        case .recoveredOf: return "%1$s of %2$s recovered"
        case .labelNotAvailable: return "%1$s not available"
        case .sleepScoreLine: return "Sleep score %1$s"
        case .heartNow: return "%1$s bpm at %2$s"
        case .labelHeartNow: return "Heart rate"
        case .exerciseOne: return "1 exercise"
        case .exerciseMany: return "%1$s exercises"
        case .setOne: return "1 set"
        case .setMany: return "%1$s sets"
        case .countPair: return "%1$s, %2$s"
        }
    }

    /// The English of `key` with `%1$s`, `%2$s`, ... filled in.
    public static func text(_ key: WatchWidgetText, _ args: String...) -> String {
        fill(english(key), args)
    }

    /// Replaces `%1$s` ... `%9$s` by the matching argument in one pass, so an
    /// argument that itself holds a placeholder is never expanded. A missing
    /// argument gives "".
    static func fill(_ template: String, _ args: [String]) -> String {
        let chars = Array(template)
        var out = ""
        var i = 0
        while i < chars.count {
            if i + 3 < chars.count, chars[i] == "%", let digit = chars[i + 1].wholeNumberValue,
                chars[i + 2] == "$", chars[i + 3] == "s"
            {
                let k = digit - 1
                if k >= 0 && k < args.count { out += args[k] }
                i += 4
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return out
    }
}
