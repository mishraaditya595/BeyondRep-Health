package `in`.beyondrep.wear.tiles

import android.content.Context
import android.os.UserManager
import android.text.format.DateFormat
import androidx.wear.protolayout.LayoutElementBuilders
import androidx.wear.protolayout.ResourceBuilders
import androidx.wear.protolayout.TimelineBuilders
import androidx.wear.tiles.RequestBuilders
import androidx.wear.tiles.TileBuilders
import androidx.wear.tiles.TileService
import com.google.common.util.concurrent.ListenableFuture
import `in`.beyondrep.wear.app.WatchGraph
import `in`.beyondrep.wear.complication.ComplicationInputs
import `in`.beyondrep.wear.complication.complicationInputs
import `in`.beyondrep.wear.core.complication.ComplicationRefresh
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.guava.future
import java.time.Instant
import java.time.ZoneId

/**
 * A BeyondRep Tile: content from the journal on each request, fresh until the next local midnight
 * (when health values expire). Without a binding, or before the first unlock, it asks to open the app.
 */
abstract class BeyondRepTileService : TileService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    /** The layout for [inputs], or the open-app layout when [inputs] is null. */
    protected abstract fun layout(context: Context, inputs: ComplicationInputs?, now: Instant, zone: ZoneId): LayoutElementBuilders.LayoutElement

    override fun onTileRequest(requestParams: RequestBuilders.TileRequest): ListenableFuture<TileBuilders.Tile> =
        scope.future {
            val now = Instant.now()
            val zone = ZoneId.systemDefault()
            val inputs = try {
                if (getSystemService(UserManager::class.java)?.isUserUnlocked == true) {
                    WatchGraph.get(this@BeyondRepTileService).complicationInputs(now, zone, DateFormat.is24HourFormat(this@BeyondRepTileService))
                } else {
                    null
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
            TileBuilders.Tile.Builder()
                .setResourcesVersion(RESOURCES_VERSION)
                .setFreshnessIntervalMillis(ComplicationRefresh.millisUntilNextMidnight(now, zone))
                .setTileTimeline(TimelineBuilders.Timeline.fromLayoutElement(layout(this@BeyondRepTileService, inputs, now, zone)))
                .build()
        }

    override fun onTileResourcesRequest(requestParams: RequestBuilders.ResourcesRequest): ListenableFuture<ResourceBuilders.Resources> =
        scope.future { ResourceBuilders.Resources.Builder().setVersion(RESOURCES_VERSION).build() }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    private companion object {
        const val RESOURCES_VERSION = "1"
    }
}
