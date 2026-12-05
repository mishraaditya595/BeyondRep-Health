package `in`.beyondrep.wear.tiles

import android.content.Context
import `in`.beyondrep.wear.complication.ComplicationInputs
import `in`.beyondrep.wear.core.complication.TileContent
import java.time.Instant
import java.time.ZoneId

/** Up to 6 muscle groups with load bars and "Estimated recovery". */
class RecoveryTileService : BeyondRepTileService() {
    override fun layout(context: Context, inputs: ComplicationInputs?, now: Instant, zone: ZoneId) =
        if (inputs == null) TileLayouts.openApp(context) else TileLayouts.recovery(context, TileContent.recovery(inputs.snapshot, now, zone))
}
