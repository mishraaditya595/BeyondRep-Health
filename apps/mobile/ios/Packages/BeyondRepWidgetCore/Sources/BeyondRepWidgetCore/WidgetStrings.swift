/// English text of every `TextRes`. Templates use the Android `%1$s` placeholder style, filled by a
/// tiny single-pass formatter. The switch has no default, so a new `TextRes` case fails to compile.
public enum WidgetStrings {
    public static func english(_ text: WidgetText) -> String {
        format(template(text.res), text.args)
    }

    /// Replaces `%1$s`, `%2$s`, ... (digits 1 to 9) by the matching argument in one pass, so an
    /// argument that itself contains a placeholder is never expanded. A missing argument gives "".
    static func format(_ template: String, _ args: [String]) -> String {
        let chars = Array(template)
        var out = ""
        var i = 0
        while i < chars.count {
            if i + 3 < chars.count, chars[i] == "%", let digit = chars[i + 1].wholeNumberValue,
               chars[i + 2] == "$", chars[i + 3] == "s" {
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

    // One case per line: tool/test_widget_strings.py parses `case .name: return "english"`.
    static func template(_ res: TextRes) -> String {
        switch res {
        case .connectHealth: return "Connect health in BeyondRep"
        case .openToSetUp: return "Open BeyondRep to set up"
        case .openToUpdate: return "Open BeyondRep to update"
        case .estimatedRecovery: return "Estimated recovery"
        case .resume: return "Resume"
        case .weekOfTarget: return "%1$s of %2$s this week"
        case .weekDone: return "%1$s this week"
        case .daysToLearn: return "%1$s days to learn"
        case .dayToLearn: return "1 day to learn"
        case .loadPercent: return "Load %1$s"
        case .fatigueLight: return "light fatigue"
        case .fatigueModerate: return "moderate fatigue"
        case .fatigueHeavy: return "heavy fatigue"
        case .asOf: return "As of %1$s"
        case .unitBpm: return "bpm"
        case .unitMs: return "ms"
        case .recovered: return "Recovered"
        case .notAvailable: return "Not available"
        case .value: return "%1$s"
        case .bandGood: return "Good"
        case .bandFair: return "Fair"
        case .bandLow: return "Low"
        case .labelEnergy: return "Energy"
        case .labelSleep: return "Sleep"
        case .labelSteps: return "Steps"
        case .labelActiveKcal: return "Active kcal"
        case .labelRestingHr: return "Resting HR"
        case .labelHrv: return "HRV"
        case .labelWeight: return "Weight"
        case .labelVolume: return "Volume"
        case .labelStreak: return "Weeks in a row"
        case .labelWorkoutsWeek: return "Workouts this week"
        case .labelTrainingTime: return "Training time"
        case .labelWeekly: return "Weekly training"
        case .labelRecovery: return "Muscle recovery"
        case .labelNextWorkout: return "Next workout"
        case .labelDeep: return "Deep"
        case .labelRem: return "REM"
        case .labelCore: return "Core"
        case .labelSleepScore: return "Sleep score"
        case .positionOf: return "%1$s of %2$s"
        case .exercisesSets: return "%1$s exercises, %2$s sets"
        case .chooseProgram: return "Choose a program in BeyondRep"
        case .noRecovery: return "No muscle groups yet"
        case .labelledValue: return "%1$s %2$s"
        case .joined: return "%1$s · %2$s"
        case .inlineEnergy: return "Energy %1$s · %2$s"
        case .inlineSlept: return "Slept %1$s"
        case .inlineSteps: return "%1$s steps"
        case .inlineResting: return "Resting %1$s bpm"
        case .inlineHrv: return "HRV %1$s ms"
        }
    }
}
