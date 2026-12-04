package `in`.beyondrep.app.widgets

import org.junit.Assert.assertEquals
import org.junit.Test

class LinksTest {
    private val id = "22222222-2222-4222-8222-222222222222"

    @Test
    fun nextLinkCarriesUuid() {
        assertEquals("beyondrep://open/workout/next?id=$id", Links.next(id))
    }

    // Same literal list as the Dart parity test in
    // apps/mobile/test/widgets/widget_destination_test.dart.
    @Test
    fun staticLinksMatchDartList() {
        assertEquals(
            listOf(
                "beyondrep://open/today",
                "beyondrep://open/train",
                "beyondrep://open/workout/active",
                "beyondrep://open/progress",
                "beyondrep://open/recovery",
                "beyondrep://open/health",
                "beyondrep://open/health/energy",
                "beyondrep://open/health/sleep",
                "beyondrep://open/health/heart",
                "beyondrep://open/health/activity",
                "beyondrep://open/health/body",
            ),
            Links.ALL_STATIC,
        )
    }
}
