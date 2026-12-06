package `in`.beyondrep.wear.complication

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * The zone or the clock changed (a flight east, a manual change): local midnight moved, so the
 * midnight refresh is scheduled again and complications and Tiles read the journal again, which
 * hides health values from another local date at once.
 */
class TimeChangeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_TIMEZONE_CHANGED && intent.action != Intent.ACTION_TIME_CHANGED) return
        MidnightWorker.schedule(context, replace = true)
        ComplicationUpdates.requestAll(context)
    }
}
