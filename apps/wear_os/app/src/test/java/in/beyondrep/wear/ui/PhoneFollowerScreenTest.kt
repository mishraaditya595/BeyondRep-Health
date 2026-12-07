package `in`.beyondrep.wear.ui

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import `in`.beyondrep.wear.core.contracts.WatchMessage
import `in`.beyondrep.wear.link.PhoneFollowerState
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** The phone owns the activity; this watch screen only mirrors it. */
@RunWith(RobolectricTestRunner::class)
class PhoneFollowerScreenTest {
    @get:Rule val compose = createComposeRule()

    private val activityState = """
        {
          "schema_version": 1,
          "message_id": "77777777-3333-4333-8333-000000000500",
          "type": "session_state",
          "sent_at_utc": "2026-10-23T11:06:00Z",
          "account_key": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
          "body": {
            "session_id": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
            "owner": "phone",
            "status": "active",
            "name": "Synthetic outdoor run",
            "started_at_utc": "2026-10-23T11:00:00Z",
            "last_sequence": 3,
            "exercises": [],
            "activity": {
              "kind": "run",
              "indoor": false,
              "distance_meters": 5000,
              "moving_seconds": 754,
              "pace_seconds_per_km": 292
            }
          }
        }
    """.trimIndent()

    private fun state(stale: Boolean) =
        PhoneFollowerState(WatchMessage.decode(activityState), stale = stale)

    @Test fun metricsAreReadWithTheirName() {
        compose.setContent {
            PhoneFollowerScreen(state(stale = false), 1_761_217_560_000, { _, _, _, _ -> })
        }
        compose.onNodeWithContentDescription("Distance 5.00 kilometres").assertExists()
        compose.onNodeWithContentDescription("Moving time 12 minutes 34 seconds").assertExists()
        compose.onNodeWithText("Distance").assertExists()
    }

    /** The only sign the controls below do nothing must be spoken, not a muted tag. */
    @Test fun phoneOutOfReachIsSpoken() {
        compose.setContent {
            PhoneFollowerScreen(state(stale = true), 1_761_217_560_000, { _, _, _, _ -> })
        }
        compose.onNodeWithText("Phone out of reach").assertExists()
    }
}
