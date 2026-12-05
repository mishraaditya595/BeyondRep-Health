package `in`.beyondrep.wear.complication

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import `in`.beyondrep.wear.WearMainActivity
import `in`.beyondrep.wear.core.complication.ROUTE_EXTRA
import `in`.beyondrep.wear.core.complication.WatchLink

/**
 * The tap of a complication: an explicit, immutable intent to [WearMainActivity] naming the screen
 * in [ROUTE_EXTRA]. One request code per link, so each link keeps its own extra. A tap only
 * navigates; it never starts a workout.
 */
fun routeIntent(context: Context, link: WatchLink): PendingIntent {
    val intent = Intent(context, WearMainActivity::class.java)
        .putExtra(ROUTE_EXTRA, link.route)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return PendingIntent.getActivity(
        context, link.ordinal, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
}
