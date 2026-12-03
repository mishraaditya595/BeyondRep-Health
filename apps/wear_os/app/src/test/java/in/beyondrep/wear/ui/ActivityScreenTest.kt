package `in`.beyondrep.wear.ui

import androidx.compose.ui.test.junit4.createComposeRule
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
        compose.onNodeWithText("Distance unavailable").assertExists()
        compose.onNodeWithText("Pause").performClick()
        assertEquals("pause", command)
    }
}
