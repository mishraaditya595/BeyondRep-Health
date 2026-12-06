package `in`.beyondrep.wear.complication

import `in`.beyondrep.wear.core.complication.WatchWidgetKind

// The 10 complication data sources, in the contract's kind order (declared in the manifest).

class EnergyDataSource : BeyondRepDataSource(WatchWidgetKind.ENERGY)

class NextWorkoutDataSource : BeyondRepDataSource(WatchWidgetKind.NEXT_WORKOUT)

class TrainDataSource : BeyondRepDataSource(WatchWidgetKind.TRAIN)

class WeeklyDataSource : BeyondRepDataSource(WatchWidgetKind.WEEKLY)

class SleepDataSource : BeyondRepDataSource(WatchWidgetKind.SLEEP)

class RestingHrDataSource : BeyondRepDataSource(WatchWidgetKind.RESTING_HR)

class HrvDataSource : BeyondRepDataSource(WatchWidgetKind.HRV)

class StepsDataSource : BeyondRepDataSource(WatchWidgetKind.STEPS)

class ActiveKcalDataSource : BeyondRepDataSource(WatchWidgetKind.ACTIVE_KCAL)

class RecoveryDataSource : BeyondRepDataSource(WatchWidgetKind.RECOVERY)
