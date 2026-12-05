package `in`.beyondrep.wear.core.complication

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class WatchLinkTest {
    @Test
    fun everyRouteParses() {
        assertEquals(
            listOf("home", "train", "workout", "today", "energy", "sleep", "heart", "hrv", "steps", "recovery"),
            WatchLink.entries.map { it.route },
        )
        for (link in WatchLink.entries) assertEquals(link, WatchLink.fromRoute(link.route))
    }

    @Test
    fun anythingElseIsRejected() {
        for (route in listOf("readiness", "train ", "", "TRAIN", "train/1", "home?x=1")) {
            assertNull(WatchLink.fromRoute(route), route)
        }
        assertNull(WatchLink.fromRoute(null))
    }

    @Test
    fun routeExtraName() {
        assertEquals("in.beyondrep.wear.ROUTE", ROUTE_EXTRA)
    }
}
