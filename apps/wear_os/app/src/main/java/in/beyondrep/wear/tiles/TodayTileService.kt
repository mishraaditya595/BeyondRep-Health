package `in`.beyondrep.wear.tiles

import android.content.Context
import `in`.beyondrep.wear.complication.ComplicationInputs
import `in`.beyondrep.wear.core.complication.TileContent
import java.time.Instant
import java.time.ZoneId

/** Next workout or Resume, energy, last night's sleep and the watch's latest heart rate. */
class TodayTileService : BeyondRepTileService() {
    override fun layout(context: Context, inputs: ComplicationInputs?, now: Instant, zone: ZoneId) =
        if (inputs == null) TileLayouts.openApp(context) else TileLayouts.today(context, TileContent.today(inputs.snapshot, inputs.passive, now, zone))
}
