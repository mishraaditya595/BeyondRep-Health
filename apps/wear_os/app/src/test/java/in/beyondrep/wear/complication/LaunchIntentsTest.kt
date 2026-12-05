package `in`.beyondrep.wear.complication

import android.app.PendingIntent
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import `in`.beyondrep.wear.WearMainActivity
import `in`.beyondrep.wear.core.complication.ROUTE_EXTRA
import `in`.beyondrep.wear.core.complication.WatchLink
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** A complication or Tile tap opens `WearMainActivity` with the route, never anything else. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class LaunchIntentsTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()

    @Test
    fun theIntentTargetsTheMainActivityWithTheRouteAndIsImmutable() {
        val shadow = shadowOf(routeIntent(context, WatchLink.RECOVERY))
        assertTrue(shadow.isActivityIntent)
        val intent = shadow.savedIntent
        assertEquals(WearMainActivity::class.java.name, intent.component?.className)
        assertEquals(context.packageName, intent.component?.packageName)
        assertEquals("recovery", intent.getStringExtra(ROUTE_EXTRA))
        assertTrue(shadow.flags and PendingIntent.FLAG_IMMUTABLE != 0)
        assertEquals(WatchLink.RECOVERY.ordinal, shadow.requestCode)
    }
}
