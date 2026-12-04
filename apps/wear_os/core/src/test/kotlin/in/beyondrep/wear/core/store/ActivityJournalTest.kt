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
import kotlin.test.assertTrue
import kotlin.test.assertFalse
import `in`.beyondrep.wear.core.activity.RoutePoint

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
    @Test
    fun localRouteSurvivesReopenAndSummaryAckButNotAccountWipe() {
        val dir = Files.createTempDirectory("activity-route")
        val path = dir.resolve("watch.sqlite")
        val id = TestMessages.id()
        val key = TestMessages.keyA
        val first = RoutePoint(100, 200, 10, 50)
        val next = RoutePoint(200, 300, 40, 60)
        try {
            JdbcSqlDatabase(path).use { db ->
                val journal = WatchJournal(db)
                journal.saveBinding(TestMessages.binding())
                val row = journal.startActivity(id, ActivityKind.RUN, false, 1_000, 0)
                assertTrue(journal.appendActivityRoutePoint(id, key, first, 2_000, 2_000))
                assertFalse(journal.appendActivityRoutePoint(id, key, first, 2_000, 2_000))
                val paused = journal.updateActivity(row, row.session.pause(3_000))
                assertFalse(journal.appendActivityRoutePoint(id, key, next, 5_000, 5_000))
                journal.updateActivity(paused, paused.session.resume(4_000))
            }
            JdbcSqlDatabase(path).use { db ->
                val journal = WatchJournal(db)
                val row = assertNotNull(journal.activeActivity(key))
                assertTrue(journal.appendActivityRoutePoint(id, key, next, 5_000, 5_000))
                journal.updateActivity(row, row.session.finish(6_000))
                val summary = journal.pendingCompleted(key, 10).single()
                assertFalse(summary.encode().contains("latitude"))
                journal.applyAck(summary.messageId, "stored")
                assertEquals(listOf(listOf(first), listOf(next)), journal.completedActivityRoute(key, id))
                assertTrue(journal.completedActivityRoute(TestMessages.keyB, id).isEmpty())
                journal.clearAccount(key, wipeUnsent = false)
                assertTrue(journal.completedActivityRoute(key, id).isEmpty())
                journal.saveBinding(TestMessages.binding())
                assertEquals(listOf(listOf(first), listOf(next)), journal.completedActivityRoute(key, id))
                journal.clearAccount(key, wipeUnsent = true)
                journal.saveBinding(TestMessages.binding())
                assertTrue(journal.completedActivityRoute(key, id).isEmpty())
            }
        } finally { dir.toFile().deleteRecursively() }
    }
    /** A finished outdoor run with one route point, acked by the phone when [deliver]. */
    private fun finishedRun(journal: WatchJournal, key: String, deliver: Boolean, atMs: Long = 1_000): String {
        val id = TestMessages.id()
        val row = journal.startActivity(id, ActivityKind.RUN, false, atMs, 0)
        assertTrue(journal.appendActivityRoutePoint(id, key, RoutePoint(100, 200, 10, 50), atMs + 1_000, atMs + 1_000))
        journal.updateActivity(row, row.session.finish(atMs + 2_000))
        val summary = journal.pendingCompleted(key, 10).single {
            (it.body as `in`.beyondrep.wear.core.contracts.WatchMessageBody.CompletedWorkout).workoutId == id
        }
        if (deliver) journal.applyAck(summary.messageId, "stored")
        return id
    }

    @Test
    fun phoneDeletionRemovesTheRouteAndTheDeliveredRow() {
        val dir = Files.createTempDirectory("activity-deleted")
        try {
            JdbcSqlDatabase(dir.resolve("watch.sqlite")).use { db ->
                val journal = WatchJournal(db)
                val key = TestMessages.keyA
                journal.saveBinding(TestMessages.binding())
                val delivered = finishedRun(journal, key, deliver = true)
                val waiting = finishedRun(journal, key, deliver = false, atMs = 10_000)
                val kept = finishedRun(journal, key, deliver = true, atMs = 20_000)
                // Another account's list changes nothing.
                assertEquals(0, journal.applyDeletedWorkouts(TestMessages.keyB, listOf(delivered)))
                assertEquals(2, journal.applyDeletedWorkouts(key, listOf(delivered, waiting, TestMessages.id())))
                assertNull(journal.activityById(key, delivered))
                assertTrue(journal.completedActivityRoute(key, delivered).isEmpty())
                // Its summary still waits for the phone, so the row stays.
                assertNotNull(journal.activityById(key, waiting))
                assertTrue(journal.completedActivityRoute(key, waiting).isEmpty())
                assertEquals(1, journal.pendingCompleted(key, 10).size)
                assertEquals(1, journal.completedActivityRoute(key, kept).size)
                // Repeating the list (latest context) is harmless.
                assertEquals(0, journal.applyDeletedWorkouts(key, listOf(delivered, waiting)))
            }
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test
    fun anotherAccountsLeftoverRoutesGoWhenAnAccountBinds() {
        val dir = Files.createTempDirectory("activity-purge")
        try {
            JdbcSqlDatabase(dir.resolve("watch.sqlite")).use { db ->
                val journal = WatchJournal(db)
                val a = TestMessages.keyA
                journal.saveBinding(TestMessages.binding())
                val delivered = finishedRun(journal, a, deliver = true)
                val waiting = finishedRun(journal, a, deliver = false, atMs = 10_000)
                journal.clearAccount(a, wipeUnsent = false)
                journal.saveBinding(TestMessages.binding(TestMessages.keyB))
                journal.forgetOtherAccountRoutes(TestMessages.keyB)
                journal.saveBinding(TestMessages.binding())
                assertNull(journal.activityById(a, delivered))
                // The unsent summary and its route (the only copy) stay with their account.
                assertNotNull(journal.activityById(a, waiting))
                assertEquals(1, journal.completedActivityRoute(a, waiting).size)
                assertEquals(1, journal.pendingCompleted(a, 10).size)
            }
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test
    fun aRunStillRecordingKeepsItsRouteWhenAnotherAccountBinds() {
        val dir = Files.createTempDirectory("activity-purge-active")
        try {
            JdbcSqlDatabase(dir.resolve("watch.sqlite")).use { db ->
                val journal = WatchJournal(db)
                val a = TestMessages.keyA
                journal.saveBinding(TestMessages.binding())
                val id = TestMessages.id()
                journal.startActivity(id, ActivityKind.RUN, false, 1_000, 0)
                assertTrue(journal.appendActivityRoutePoint(id, a, RoutePoint(1, 2, 10, 50), 2_000, 2_000))
                journal.clearAccount(a, wipeUnsent = false)
                journal.saveBinding(TestMessages.binding(TestMessages.keyB))
                journal.forgetOtherAccountRoutes(TestMessages.keyB)
                journal.saveBinding(TestMessages.binding())
                val row = assertNotNull(journal.activeActivity(a))
                journal.updateActivity(row, row.session.finish(3_000))
                assertEquals(1, journal.completedActivityRoute(a, id).size)
            }
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test
    fun discardingARunResetsTheCapacityCount() {
        val dir = Files.createTempDirectory("activity-capacity-discard")
        try {
            JdbcSqlDatabase(dir.resolve("watch.sqlite")).use { real ->
                var counts = 0
                val db = object : SqlDatabase by real {
                    override fun query(sql: String, args: List<SqlValue>): List<List<SqlValue>> {
                        if (sql == "SELECT COUNT(*) FROM activity_route_points") counts += 1
                        return real.query(sql, args)
                    }
                }
                val journal = WatchJournal(db)
                val key = TestMessages.keyA
                journal.saveBinding(TestMessages.binding())
                val id = TestMessages.id()
                val row = journal.startActivity(id, ActivityKind.RUN, false, 1_000, 0)
                assertTrue(journal.appendActivityRoutePoint(id, key, RoutePoint(1, 1, 10, 50), 2_000, 2_000))
                journal.updateActivity(row, row.session.discard(3_000))
                val next = TestMessages.id()
                journal.startActivity(next, ActivityKind.RUN, false, 10_000, 0)
                assertTrue(journal.appendActivityRoutePoint(next, key, RoutePoint(1, 1, 10, 50), 11_000, 11_000))
                assertEquals(2, counts)
            }
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test
    fun routeCapacityCountsTheTableOnceUntilADelete() {
        val dir = Files.createTempDirectory("activity-capacity")
        try {
            JdbcSqlDatabase(dir.resolve("watch.sqlite")).use { real ->
                var counts = 0
                val db = object : SqlDatabase by real {
                    override fun query(sql: String, args: List<SqlValue>): List<List<SqlValue>> {
                        if (sql == "SELECT COUNT(*) FROM activity_route_points") counts += 1
                        return real.query(sql, args)
                    }
                }
                val journal = WatchJournal(db)
                val key = TestMessages.keyA
                journal.saveBinding(TestMessages.binding())
                val id = TestMessages.id()
                journal.startActivity(id, ActivityKind.RUN, false, 1_000, 0)
                for (i in 1..5) {
                    assertTrue(journal.appendActivityRoutePoint(id, key, RoutePoint(i, i, i * 10, 50), 1_000L + i * 1_000, 1_000L + i * 1_000))
                }
                assertEquals(1, counts)
                val row = assertNotNull(journal.activeActivity(key))
                journal.updateActivity(row, row.session.finish(10_000))
                assertTrue(journal.deleteLocalActivityRoute(key, id))
                val next = TestMessages.id()
                journal.startActivity(next, ActivityKind.RUN, false, 20_000, 0)
                assertTrue(journal.appendActivityRoutePoint(next, key, RoutePoint(1, 1, 10, 50), 21_000, 21_000))
                assertTrue(journal.appendActivityRoutePoint(next, key, RoutePoint(2, 2, 20, 50), 22_000, 22_000))
                assertEquals(2, counts)
            }
        } finally { dir.toFile().deleteRecursively() }
    }
}
