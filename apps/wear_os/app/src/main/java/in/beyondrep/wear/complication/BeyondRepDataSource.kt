package `in`.beyondrep.wear.complication

import android.os.UserManager
import android.text.format.DateFormat
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.NoDataComplicationData
import androidx.wear.watchface.complications.datasource.ComplicationRequest
import androidx.wear.watchface.complications.datasource.SuspendingComplicationDataSourceService
import `in`.beyondrep.wear.app.WatchGraph
import `in`.beyondrep.wear.core.complication.ComplicationContent
import `in`.beyondrep.wear.core.complication.WatchWidgetContent
import `in`.beyondrep.wear.core.complication.WatchWidgetKind
import kotlinx.coroutines.CancellationException
import java.time.Instant
import java.time.ZoneId

/**
 * One complication data source per [kind]. Content is built from the journal on each request (no
 * copy is kept). Before the first unlock the journal cannot be read, so the face gets no data.
 * The manifest declares `UPDATE_PERIOD_SECONDS` 0: updates are pushed by [ComplicationUpdates].
 */
abstract class BeyondRepDataSource(private val kind: WatchWidgetKind) : SuspendingComplicationDataSourceService() {
    override suspend fun onComplicationRequest(request: ComplicationRequest): ComplicationData? {
        val now = Instant.now()
        val zone = ZoneId.systemDefault()
        val snapshot = try {
            if (getSystemService(UserManager::class.java)?.isUserUnlocked != true) return NoDataComplicationData()
            WatchGraph.get(this).complicationSnapshot(now, zone, DateFormat.is24HourFormat(this))
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // The journal is not readable (locked storage, I/O): nothing to show, nothing logged.
            return NoDataComplicationData()
        }
        return data(WatchWidgetContent.content(kind, snapshot, now, zone), request.complicationType)
    }

    override fun getPreviewData(type: ComplicationType): ComplicationData? {
        val now = Instant.now()
        val zone = ZoneId.systemDefault()
        return data(WatchWidgetContent.content(kind, ComplicationPreview.snapshot(now, zone), now, zone), type)
    }

    private fun data(content: ComplicationContent, type: ComplicationType) =
        ComplicationDataMapper.toData(
            kind, content, type, routeIntent(this, content.link), ComplicationIcons.from(this), ComplicationDataMapper.rampColor(kind),
        )
}
