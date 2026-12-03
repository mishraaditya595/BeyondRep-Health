package `in`.beyondrep.wear.core.store

import `in`.beyondrep.wear.core.TestMessages
import `in`.beyondrep.wear.core.activity.ActivityKind
import `in`.beyondrep.wear.core.activity.ActivityPhase
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFails
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class ActivityJournalTest {
    @Test
    fun completionSurvivesReopenAndAckDoesNotRemoveSummary() {
        val dir = Files.createTempDirectory("activity-journal")
        val path = dir.resolve("watch.sqlite")
        val id = TestMessages.id()
        try {
            JdbcSqlDatabase(path).use { db ->
                val journal = WatchJournal(db)
                journal.saveBinding(TestMessages.binding())
                val started = journal.startActivity(id, ActivityKind.RUN, false, 1_000, 330)
                journal.updateActivity(started, started.session.measure(200, 5, 7_000))
            }
            JdbcSqlDatabase(path).use { db ->
                val journal = WatchJournal(db)
                val recovered = assertNotNull(journal.activeActivity(TestMessages.keyA))
                assertEquals(200, recovered.session.distanceMeters)
                assertNull(journal.activeActivity(TestMessages.keyB))
                val finished = journal.updateActivity(recovered, recovered.session.finish(8_000))
                assertEquals(ActivityPhase.COMPLETED, finished.session.phase)
                val queued = journal.pendingCompleted(TestMessages.keyA, 10).single()
                assertEquals(id, (queued.body as `in`.beyondrep.wear.core.contracts.WatchMessageBody.CompletedWorkout).workoutId)
                journal.applyAck(queued.messageId, "stored")
                assertEquals(0, journal.pendingCompleted(TestMessages.keyA, 10).size)
                assertEquals(1, journal.pendingWorkoutHealth(TestMessages.keyA, 10).size)
                assertEquals("delivered", journal.delivery(id))
                assertEquals(id, journal.completedActivities(TestMessages.keyA).single().id)
                assertNull(journal.activeActivity(TestMessages.keyA))
            }
        } finally {
            dir.toFile().deleteRecursively()
        }
    }

    @Test
    fun staleWritesAndAccountChangesCannotCompleteAnotherSession() {
        val dir = Files.createTempDirectory("activity-journal")
        try {
            JdbcSqlDatabase(dir.resolve("watch.sqlite")).use { db ->
                val journal = WatchJournal(db)
                journal.saveBinding(TestMessages.binding())
                val row = journal.startActivity(TestMessages.id(), ActivityKind.WALK, true, 1_000, 0)
                assertFails { journal.startActivity(TestMessages.id(), ActivityKind.RUN, false, 2_000, 0) }
                val paused = journal.updateActivity(row, row.session.pause(2_000))
                assertFails { journal.updateActivity(row, row.session.finish(3_000)) }
                journal.clearAccount(TestMessages.keyA, wipeUnsent = false)
                journal.saveBinding(TestMessages.binding(TestMessages.keyB))
                assertFails { journal.updateActivity(paused, paused.session.finish(4_000)) }
                assertNull(journal.activeActivity(TestMessages.keyB))
                journal.clearAccount(TestMessages.keyA, wipeUnsent = true)
                assertNull(journal.activeActivity(TestMessages.keyA))
            }
        } finally {
            dir.toFile().deleteRecursively()
        }
    }
}
