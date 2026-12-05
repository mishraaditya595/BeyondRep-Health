package `in`.beyondrep.wear.tiles

import android.content.Context
import `in`.beyondrep.wear.complication.ComplicationInputs
import `in`.beyondrep.wear.core.complication.TileContent
import java.time.Instant
import java.time.ZoneId

/** The week streak, this week's dots and today's steps as a number. */
class ConsistencyTileService : BeyondRepTileService() {
    override fun layout(context: Context, inputs: ComplicationInputs?, now: Instant, zone: ZoneId) =
        if (inputs == null) TileLayouts.openApp(context) else TileLayouts.consistency(context, TileContent.consistency(inputs.snapshot, now, zone))
}
