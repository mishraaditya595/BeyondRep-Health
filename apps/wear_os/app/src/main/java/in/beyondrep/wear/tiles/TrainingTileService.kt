package `in`.beyondrep.wear.tiles

import android.content.Context
import `in`.beyondrep.wear.complication.ComplicationInputs
import `in`.beyondrep.wear.core.complication.TileContent
import java.time.Instant
import java.time.ZoneId

/** This week's dots, done of target, training time, volume (in the binding's unit) and streak. */
class TrainingTileService : BeyondRepTileService() {
    override fun layout(context: Context, inputs: ComplicationInputs?, now: Instant, zone: ZoneId) =
        if (inputs == null) TileLayouts.openApp(context) else TileLayouts.training(context, TileContent.training(inputs.snapshot, inputs.unit, now, zone))
}
