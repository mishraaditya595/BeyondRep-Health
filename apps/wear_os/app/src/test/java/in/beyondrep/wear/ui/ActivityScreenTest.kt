package `in`.beyondrep.wear.ui

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import `in`.beyondrep.wear.core.activity.ActivityKind
import `in`.beyondrep.wear.core.activity.ActivitySession
import `in`.beyondrep.wear.core.store.ActivityRow
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
class ActivityScreenTest {
    @get:Rule val compose = createComposeRule()

    @Test fun pickerCanStartIndoorRun() {
        var selection: Pair<ActivityKind, Boolean>? = null
        compose.setContent { ActivityPicker({ kind, indoor -> selection = kind to indoor }, {}) }
        compose.onNodeWithText("Indoor run").performClick()
        assertEquals(ActivityKind.RUN to true, selection)
    }

    @Test fun activeControlsAndMissingDistanceAreVisible() {
        val row = ActivityRow("synthetic", "synthetic", 0, 1, ActivitySession.start(ActivityKind.RUN, true, 0))
        var command = ""
        compose.setContent { ActivityRecordingScreen(row, 1_000, { command = it }, {}) }
        compose.onNodeWithContentDescription("Distance unavailable").assertExists()
        compose.onNodeWithText("Pause").performClick()
        assertEquals("pause", command)
    }

    /** A screen reader must hear which metric a number belongs to. */
    @Test fun metricsAreReadWithTheirName() {
        val session = ActivitySession.start(ActivityKind.RUN, false, 0)
            .measure(distance = 5_000, moving = 754, atMillis = 754_000)
        val row = ActivityRow("synthetic", "synthetic", 0, 1, session)
        compose.setContent { ActivityRecordingScreen(row, 754_000, {}, {}) }
        compose.onNodeWithContentDescription("Moving time 12 minutes 34 seconds").assertExists()
        compose.onNodeWithContentDescription("Distance 5.00 kilometres").assertExists()
        compose.onNodeWithText("Moving time").assertExists()
        compose.onNodeWithText("Distance").assertExists()
    }

    /** Paused is said in words, not only by the button turning into Resume. */
    @Test fun pausedIsSpelledOut() {
        val session = ActivitySession.start(ActivityKind.WALK, true, 0).pause(10_000)
        val row = ActivityRow("synthetic", "synthetic", 0, 1, session)
        compose.setContent { ActivityRecordingScreen(row, 20_000, {}, {}) }
        compose.onNodeWithText("Paused").assertExists()
        compose.onNodeWithText("Resume").assertExists()
    }
}
