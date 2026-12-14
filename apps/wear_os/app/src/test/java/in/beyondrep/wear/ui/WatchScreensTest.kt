package `in`.beyondrep.wear.ui

import android.content.Context
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.unit.Density
import androidx.test.core.app.ApplicationProvider
import `in`.beyondrep.wear.app.WatchGraph
import `in`.beyondrep.wear.core.contracts.WatchMessage
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import `in`.beyondrep.wear.testing.NoPassiveControl
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.Paths
import java.time.Instant
import java.time.ZoneId
import java.util.Locale
import java.util.UUID
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Screens of the watch app on the JVM (Robolectric and Compose UI tests). The journal is real
 * (Android SQLite under Robolectric); the Data Layer is not involved.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class WatchScreensTest {
    @get:Rule
    val compose = createComposeRule()

    private val keyA = "0123456789abcdef".repeat(4)
    private val now = Instant.parse("2026-10-23T05:00:00Z") // 10:30 on 2026-10-23 in Asia/Kolkata
    private val kolkata = ZoneId.of("Asia/Kolkata")
    private lateinit var graph: WatchGraph
    private lateinit var viewModel: WatchViewModel

    @Before
    fun setUp() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        graph = WatchGraph(context, "screens-${UUID.randomUUID()}.db", passive = NoPassiveControl)
        viewModel = WatchViewModel(graph, { now }, { kolkata }, { Locale.US })
    }

    @After
    fun tearDown() {
        graph.close()
    }

    // --- Journal helpers (the journal has one owner thread) -----------------------------------

    private fun onJournal(block: () -> Unit) {
        runBlocking { withContext(graph.dispatcher) { block() } }
        graph.bump()
    }

    private fun repoRoot(): Path {
        var dir: Path? = Paths.get(System.getProperty("user.dir")).toAbsolutePath()
        while (dir != null) {
            if (Files.isDirectory(dir.resolve("contracts"))) return dir
            dir = dir.parent
        }
        error("contracts directory not found")
    }

    private fun fixture(name: String): WatchMessage =
        WatchMessage.decode(String(Files.readAllBytes(repoRoot().resolve("contracts/watch_link/v1/fixtures/valid/$name")), Charsets.UTF_8))

    private fun bind() = onJournal {
        graph.journal.saveBinding(WatchMessage(UUID.randomUUID().toString(), "2026-10-23T01:00:00Z", keyA, WatchMessageBody.AccountBinding("kg")))
    }

    private fun saveFullHealth() = onJournal { graph.journal.saveHealth(fixture("health_snapshot_full.json")) }

    private fun saveHealthWithBand(band: String) = onJournal {
        val text = String(Files.readAllBytes(repoRoot().resolve("contracts/watch_link/v1/fixtures/valid/health_snapshot_full.json")), Charsets.UTF_8)
            .replace("\"band\": \"good\"", "\"band\": \"$band\"")
        graph.journal.saveHealth(WatchMessage.decode(text))
    }

    private fun exercise(n: Int): JsonElement = Json.parseToJsonElement(
        """{"exercise_id":"ex-$n","name":"Move $n","kind":"reps","sets":[{"position":0,"kind":"working","target_reps":8}]}""")

    private fun savePlans(names: List<String>, today: String?, training: JsonObject? = null) = onJournal {
        val plans = names.mapIndexed { i, name ->
            JsonObject(
                mapOf(
                    "plan_id" to JsonPrimitive("plan-$i"), "name" to JsonPrimitive(name),
                    "exercises" to JsonArray(listOf(exercise(0), exercise(1))),
                ))
        }
        val raw = linkedMapOf<String, JsonElement>(
            "generated_at_utc" to JsonPrimitive("2026-10-23T01:00:00Z"),
            "plans" to JsonArray(plans),
            "recent_exercises" to JsonArray(emptyList()),
        )
        if (training != null) raw["training"] = training
        if (today != null) {
            raw["today"] = JsonObject(
                mapOf(
                    "plan_id" to JsonPrimitive("plan-0"), "program_id" to JsonPrimitive("program-1"),
                    "local_date" to JsonPrimitive("2026-10-23"), "label" to JsonPrimitive(today),
                ))
        }
        graph.journal.savePlans(
            WatchMessage(UUID.randomUUID().toString(), "2026-10-23T01:00:00Z", keyA, WatchMessageBody.PlansSnapshot(JsonObject(raw))))
    }

    private fun showRoot(initialPage: Int = 0, fontScale: Float = 1f) {
        compose.setContent {
            val ui by viewModel.ui.collectAsState()
            val link by viewModel.pendingLink.collectAsState()
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
                RootContent(ui, initialPage, link = link, onLinkConsumed = viewModel::consumeLink)
            }
        }
    }

    /** `plans_snapshot.training` for 2026-10-23 (a Friday; the week starts Sunday 2026-10-18). */
    private fun training(): JsonObject = Json.parseToJsonElement(
        """{"local_date":"2026-10-23","week":{"week_start_local_date":"2026-10-18","workouts_done":2,"target":4,""" +
            """"day_counts":[0,1,0,0,1,0,0],"training_minutes":95,"volume":12000,"streak_weeks":3},""" +
            """"recovery":[{"group":"Chest","load_milli":820,"recovered":false},""" +
            """{"group":"Upper_back","load_milli":40,"recovered":true}],"next_position":2,"round_length":4}""",
    ) as JsonObject

    private fun waitForText(text: String) =
        compose.waitUntil(5_000) { compose.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty() }

    /**
     * The view model computes its first state, signed out, as soon as [setUp] builds it, and its
     * state reaches the main thread only when the test lets the main looper run. Without this wait,
     * that stale signed-out state can be the one the screens first compose with, and a link opened
     * while the sign-in screen shows is dropped (as on a real watch), so the test times out. Link
     * tests wait until the state is signed in before they open the link. It may not hold the health
     * yet; the screen the link opens shows it when it arrives.
     */
    private fun awaitReady() = compose.waitUntil(5_000) { viewModel.ui.value is WatchUi.Ready }

    // --- Home ---------------------------------------------------------------------------------

    @Test
    fun homeShowsReadinessAndFourTiles() {
        bind(); saveFullHealth()
        showRoot()
        waitForText("Ready to train")
        compose.onNodeWithText("72").assertIsDisplayed()
        for (label in listOf("Sleep", "Resting HR", "HRV", "Steps")) compose.onNodeWithText(label).assertIsDisplayed()
        compose.onNodeWithText("−" + "2 vs usual").assertIsDisplayed()
        compose.onNodeWithText("+4 vs usual").assertIsDisplayed()
        compose.onNodeWithText("7h 30m").assertIsDisplayed()
    }

    @Test
    fun anOlderPhoneAppShowsTheUpdateNotice() {
        // The legacy fixture carries no build level, like a phone app from before it existed.
        val legacy = String(
            Files.readAllBytes(repoRoot().resolve("contracts/watch_link/v1/fixtures/valid/account_binding.json")), Charsets.UTF_8)
        onJournal { graph.inbox.receiveContext(mapOf("account_binding" to legacy), java.time.Instant.parse("2026-10-23T01:00:00Z")) }
        bind(); saveFullHealth()
        showRoot()
        waitForText("Update BeyondRep on your phone")
        compose.onNodeWithText("Update BeyondRep on your phone").performClick()
        waitForText("The phone app is older, so it may miss workouts from this watch until it updates.")
    }

    @Test
    fun homeShowsTheEnergyBandWord() {
        bind(); saveFullHealth()
        showRoot()
        waitForText("Ready to train")
        // The word is hidden from screen readers (the spoken label carries the headline), so look in the unmerged tree.
        compose.onNodeWithText("Good", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithContentDescription("Energy 72 of 100, Ready to train", substring = true).assertExists()
    }

    @Test
    fun aLowBandShowsTheLowTag() {
        bind(); saveHealthWithBand("low")
        showRoot()
        compose.waitUntil(5_000) { compose.onAllNodesWithText("Low", useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText("Low", useUnmergedTree = true).assertIsDisplayed()
        compose.onAllNodesWithText("Good", useUnmergedTree = true).assertCountEquals(0)
    }

    @Test
    fun missingValueShowsDashNeverZero() {
        bind()
        onJournal {
            graph.journal.saveHealth(
                WatchMessage(
                    UUID.randomUUID().toString(), "2026-10-23T01:45:00Z", keyA,
                    WatchMessageBody.HealthSnapshot(
                        "2026-10-23",
                        JsonObject(
                            mapOf(
                                "local_date" to JsonPrimitive("2026-10-23"),
                                "as_of_utc" to JsonPrimitive("2026-10-23T01:40:00Z"),
                                "resting_hr_bpm" to JsonPrimitive(54),
                            )),
                    ),
                ))
        }
        showRoot()
        waitForText("54")
        compose.onAllNodesWithText("—").assertCountEquals(3)
        compose.onAllNodesWithText("0").assertCountEquals(0)
    }

    @Test
    fun homeSwitchesWhenBindingArrives() {
        showRoot()
        waitForText("Open BeyondRep on your phone to sign in.")
        saveFullHealth() // not bound yet: still the onboarding screen
        compose.waitForIdle()
        compose.onNodeWithText("Open BeyondRep on your phone to sign in.").assertIsDisplayed()
        bind()
        waitForText("Ready to train")
        compose.onAllNodesWithText("Open BeyondRep on your phone to sign in.").assertCountEquals(0)
    }

    @Test
    fun descriptionsExistForTheRingAndTheTiles() {
        bind(); saveFullHealth()
        showRoot()
        waitForText("Ready to train")
        compose.onNodeWithContentDescription("Energy 72 of 100, Ready to train", substring = true).assertExists()
        compose.onNodeWithContentDescription("Resting heart rate 54 beats per minute, 2 below your usual").assertExists()
        compose.onNodeWithContentDescription("Heart rate variability 62 milliseconds, 4 above your usual").assertExists()
        compose.onNodeWithContentDescription("Sleep 7h 30m, Score 81").assertExists()
        compose.onNodeWithContentDescription("Steps 1,200, today").assertExists()
    }

    @Test
    fun detailScreensOpenFromTheTiles() {
        bind(); saveFullHealth()
        showRoot()
        waitForText("Ready to train")
        compose.onNodeWithContentDescription("Resting heart rate", substring = true).performClick()
        waitForText("Last 7 days")
        compose.onNodeWithText("Usual 56 bpm").assertIsDisplayed()
    }

    @Test
    fun theSleepTileOpensSleepDetail() {
        bind(); saveFullHealth()
        showRoot()
        waitForText("Ready to train")
        compose.onNodeWithContentDescription("Sleep 7h 30m", substring = true).performClick()
        waitForText("Last 7 nights")
        // The average is the last item of a lazy list, composed only once it scrolls into view.
        compose.onAllNodes(hasScrollToNodeAction()).onLast()
            .performScrollToNode(hasText("7-night average", substring = true))
        compose.onNodeWithText("7-night average", substring = true).assertExists()
    }

    @Test
    fun theHeroOpensTheReadinessDetail() {
        bind(); saveFullHealth()
        showRoot()
        waitForText("Ready to train")
        compose.onNodeWithContentDescription("Energy 72 of 100", substring = true).performClick()
        waitForText("Slept 7h 30m")
    }

    // --- Train --------------------------------------------------------------------------------

    @Test
    fun trainListsTodaysProgramWorkoutBeforeThePlans() {
        bind(); saveFullHealth()
        savePlans(listOf("Synthetic push day", "Synthetic pull day"), today = "Week 1 day 1")
        showRoot(initialPage = 1)
        waitForText("Week 1 day 1")
        val todayTop = compose.onNodeWithText("Week 1 day 1").fetchSemanticsNode().boundsInRoot.top
        val planTop = compose.onNodeWithText("Synthetic pull day").fetchSemanticsNode().boundsInRoot.top
        assertTrue(todayTop < planTop, "today $todayTop must be above the plan $planTop")
        compose.onAllNodesWithText("2 exercises").assertCountEquals(2)
    }

    @Test
    fun trainNextCardShowsTheNextTag() {
        bind(); saveFullHealth()
        savePlans(listOf("Synthetic push day", "Synthetic pull day"), today = "Week 1 day 1")
        showRoot(initialPage = 1)
        waitForText("Week 1 day 1")
        // The tag is hidden from screen readers, so only the unmerged tree holds its text.
        compose.onNodeWithText("Next", useUnmergedTree = true).assertExists()
        compose.onNodeWithContentDescription("Next, Week 1 day 1, 2 exercises").assertExists()
    }

    @Test
    fun largeFontScaleShowsTheNextTagAndName() {
        bind(); saveFullHealth()
        savePlans(listOf("Synthetic push day", "Synthetic pull day"), today = "Week 1 day 1")
        showRoot(initialPage = 1, fontScale = 1.3f)
        waitForText("Week 1 day 1")
        compose.onNodeWithText("Week 1 day 1").assertIsDisplayed()
        compose.onNodeWithText("Next", useUnmergedTree = true).assertIsDisplayed()
    }

    @Test
    fun tappingAPlanOpensItsPreviewWithAStartButton() {
        bind(); saveFullHealth()
        savePlans(listOf("Synthetic push day", "Synthetic pull day"), today = "Week 1 day 1")
        showRoot(initialPage = 1)
        waitForText("Synthetic pull day")
        // Exact description: the plan's Start button also names "Synthetic pull day".
        compose.onNodeWithContentDescription("Synthetic pull day, 2 exercises").performClick()
        waitForText("Move 0")
        compose.onNodeWithText("Move 1").assertIsDisplayed()
        compose.onAllNodesWithText("1 × 8").assertCountEquals(2)
        assertTrue(compose.onAllNodesWithText("Start").fetchSemanticsNodes().isNotEmpty())
    }

    @Test
    fun withoutPlansTrainSaysSo() {
        bind(); saveFullHealth()
        showRoot(initialPage = 1)
        waitForText("No workouts yet. Add a program in BeyondRep on your phone.")
    }

    // --- Recovery and links from complications and Tiles ---------------------------------------

    @Test
    fun recoveryScreenListsGroupsWithEstimatedRecovery() {
        compose.setContent {
            RecoveryDetailScreen(
                listOf(
                    `in`.beyondrep.wear.core.complication.ComplicationSnapshot.Group("Chest", 820, false),
                    `in`.beyondrep.wear.core.complication.ComplicationSnapshot.Group("Upper_back", 40, true),
                ),
            )
        }
        waitForText("Muscle recovery")
        compose.onNodeWithContentDescription("Chest, heavy fatigue, 82 percent load").assertExists()
        compose.onNodeWithContentDescription("Upper Back, recovered").assertExists()
        compose.onAllNodes(hasScrollToNodeAction()).onLast()
            .performScrollToNode(hasText("Estimated recovery"))
        compose.onNodeWithText("Estimated recovery").assertExists()
    }

    @Test
    fun recoveryScreenWithoutGroupsShowsTheRefreshNote() {
        compose.setContent { RecoveryDetailScreen(null) }
        waitForText(`in`.beyondrep.wear.core.glance.GlanceState.REFRESH_CAPTION)
    }

    @Test
    fun linkOpensTheRecoveryScreen() {
        bind(); saveFullHealth()
        savePlans(listOf("Synthetic push day"), today = "Week 1 day 1", training = training())
        awaitReady()
        viewModel.open(`in`.beyondrep.wear.core.complication.WatchLink.RECOVERY)
        showRoot()
        compose.waitUntil(5_000) {
            compose.onAllNodesWithContentDescription("Chest, heavy fatigue, 82 percent load").fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithContentDescription("Upper Back, recovered").assertExists()
        compose.waitUntil(5_000) { viewModel.pendingLink.value == null }
    }

    @Test
    fun trainLinkShowsTheTrainPage() {
        bind(); saveFullHealth()
        savePlans(listOf("Synthetic push day", "Synthetic pull day"), today = "Week 1 day 1")
        awaitReady()
        viewModel.open(`in`.beyondrep.wear.core.complication.WatchLink.TRAIN)
        showRoot()
        waitForText("Week 1 day 1")
        compose.onNodeWithText("Week 1 day 1").assertIsDisplayed()
    }

    @Test
    fun energyLinkOpensTheEnergyDetail() {
        bind(); saveFullHealth()
        awaitReady()
        viewModel.open(`in`.beyondrep.wear.core.complication.WatchLink.ENERGY)
        showRoot()
        waitForText("Slept 7h 30m")
    }

    // --- Layout on small and large round screens ------------------------------------------

    private fun lastTileIsReachable(fontScale: Float) {
        bind(); saveFullHealth()
        showRoot(fontScale = fontScale)
        waitForText("Ready to train")
        // The innermost scrollable is Home's list (the pager is outside it); scrolling to the node
        // does not depend on swipe distances or fling timing.
        compose.onAllNodes(hasScrollToNodeAction()).onLast().performScrollToNode(hasText("Steps"))
        compose.waitForIdle()
        compose.onNodeWithContentDescription("Steps", substring = true).assertIsDisplayed()
        compose.onNodeWithText("Steps").assertIsDisplayed()
    }

    @Test
    @Config(sdk = [34], qualifiers = "w192dp-h192dp-round-xhdpi")
    fun smallRoundScreenWithLargeFontKeepsTheLastTileReachable() = lastTileIsReachable(1.3f)

    @Test
    @Config(sdk = [34], qualifiers = "w240dp-h240dp-round-xhdpi")
    fun largeRoundScreenWithLargeFontKeepsTheLastTileReachable() = lastTileIsReachable(1.3f)

    @Test
    fun anUnboundWatchShowsOnlyTheOnboardingScreen() {
        showRoot()
        waitForText("Open BeyondRep on your phone to sign in.")
        assertEquals(0, compose.onAllNodesWithContentDescription("Train").fetchSemanticsNodes().size)
    }
}
