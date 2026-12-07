/// Every user-visible sentence or label. The English for each case is in `WidgetStrings`; the Android
/// twin (`TextRes` in WidgetContent.kt) has the same names in UPPER_SNAKE_CASE (`connectHealth` is
/// CONNECT_HEALTH). The five `inline*` cases exist only on iOS (Lock Screen inline family).
/// tool/test_widget_strings.py pins the names and the English against Android's strings.xml.
public enum TextRes: CaseIterable {
    case connectHealth
    case openToSetUp
    case openToUpdate
    case estimatedRecovery
    case resume
    case weekOfTarget
    case weekDone
    case daysToLearn
    case dayToLearn
    case loadPercent
    case fatigueLight
    case fatigueModerate
    case fatigueHeavy
    case asOf
    case unitBpm
    case unitMs
    case recovered
    case notAvailable
    case value
    case bandGood
    case bandFair
    case bandLow
    case labelEnergy
    case labelSleep
    case labelSteps
    case labelActiveKcal
    case labelRestingHr
    case labelHrv
    case labelWeight
    case labelVolume
    case labelStreak
    case labelWorkoutsWeek
    case labelTrainingTime
    case labelWeekly
    case labelRecovery
    case labelNextWorkout
    case labelDeep
    case labelRem
    case labelCore
    case labelSleepScore
    case positionOf
    case exercisesSets
    case chooseProgram
    case noRecovery
    case labelledValue
    case joined
    // Swift only (Lock Screen inline family).
    case inlineEnergy
    case inlineSlept
    case inlineSteps
    case inlineResting
    case inlineHrv
}
