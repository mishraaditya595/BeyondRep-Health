package `in`.beyondrep.wear.complication

import android.content.ComponentName
import android.content.Context
import androidx.wear.tiles.TileService
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceUpdateRequester
import `in`.beyondrep.wear.tiles.ConsistencyTileService
import `in`.beyondrep.wear.tiles.RecoveryTileService
import `in`.beyondrep.wear.tiles.TodayTileService
import `in`.beyondrep.wear.tiles.TrainingTileService

/** Asks the system to read every complication and Tile again (after a journal change, passive data or midnight). */
object ComplicationUpdates {
    private val sources = listOf(
        EnergyDataSource::class.java, NextWorkoutDataSource::class.java, TrainDataSource::class.java,
        WeeklyDataSource::class.java, SleepDataSource::class.java, RestingHrDataSource::class.java,
        HrvDataSource::class.java, StepsDataSource::class.java, ActiveKcalDataSource::class.java,
        RecoveryDataSource::class.java,
    )
    private val tiles = listOf(
        TodayTileService::class.java, TrainingTileService::class.java, RecoveryTileService::class.java,
        ConsistencyTileService::class.java,
    )

    fun requestAll(context: Context) {
        val app = context.applicationContext
        try {
            for (source in sources) {
                ComplicationDataSourceUpdateRequester.create(app, ComponentName(app, source)).requestUpdateAll()
            }
            val updater = TileService.getUpdater(app)
            for (tile in tiles) updater.requestUpdate(tile)
        } catch (_: Exception) {
            // No face or Tile host to tell (or it is restarting): the next change or midnight asks again.
        }
    }

    /** Refreshes at the next local midnight, when yesterday's health values expire. */
    fun scheduleMidnight(context: Context) = MidnightWorker.schedule(context, replace = true)
}
