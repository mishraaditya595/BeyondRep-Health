package `in`.beyondrep.wear.workout

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Test
import java.time.Instant
import kotlin.test.assertEquals

@OptIn(ExperimentalCoroutinesApi::class)
class RestHapticsTest {
    private val base = Instant.parse("2026-10-23T01:00:00Z")
    private val pulses = mutableListOf<RestPulseKind>()
    private val END = RestPulseKind.END
    private val WARNING = RestPulseKind.WARNING

    private val lock = FakeWakeLock()

    private fun TestScope.haptics() = RestHaptics(this, { base.plusMillis(currentTime) }, lock) { pulses += it }

    @Test
    fun oneVibrationAtTheDeadline() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(10))
        advanceTimeBy(9_000)
        assertEquals(emptyList(), pulses)
        advanceTimeBy(2_000)
        assertEquals(listOf(END), pulses)
    }

    @Test
    fun noVibrationForADeadlinePastAtRelaunch() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.minusSeconds(10))
        advanceTimeBy(60_000)
        assertEquals(emptyList(), pulses)
    }

    @Test
    fun theSameDeadlineTwiceVibratesOnce() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(10))
        haptics.onDeadline(base.plusSeconds(10))
        advanceTimeBy(30_000)
        haptics.onDeadline(base.plusSeconds(10))
        advanceTimeBy(30_000)
        assertEquals(listOf(END), pulses)
    }

    @Test
    fun aNewDeadlineReplacesTheOldOne() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(10))
        advanceTimeBy(5_000)
        haptics.onDeadline(base.plusSeconds(40))
        advanceTimeBy(7_000)
        assertEquals(emptyList(), pulses)
        advanceTimeBy(30_000)
        assertEquals(listOf(WARNING, END), pulses)
    }

    @Test
    fun clearingTheRestCancelsTheVibration() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(10))
        haptics.onDeadline(null)
        advanceTimeBy(30_000)
        assertEquals(emptyList(), pulses)
    }

    @Test
    fun theWakeLockIsHeldForTheRemainingTimePlusFiveSecondsAndReleasedAfterThePulse() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(10))
        assertEquals(listOf(15_000L), lock.acquired)
        assertEquals(true, lock.held)
        advanceTimeBy(11_000)
        assertEquals(listOf(END), pulses)
        assertEquals(false, lock.held)
    }

    @Test
    fun clearingTheRestReleasesTheWakeLock() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(10))
        haptics.onDeadline(null)
        assertEquals(false, lock.held)
        assertEquals(1, lock.acquired.size)
    }

    @Test
    fun aNewDeadlineHoldsTheLockAgainForItsOwnTime() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(10))
        advanceTimeBy(5_000)
        haptics.onDeadline(base.plusSeconds(40))
        assertEquals(listOf(15_000L, 40_000L), lock.acquired)
        assertEquals(true, lock.held)
        advanceTimeBy(36_000)
        assertEquals(false, lock.held)
        assertEquals(listOf(WARNING, END), pulses)
    }

    @Test
    fun aPastDeadlineTakesNoWakeLock() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.minusSeconds(10))
        assertEquals(emptyList(), lock.acquired)
    }

    @Test
    fun aLongRestWarnsTenSecondsBeforeTheEndAndThenEnds() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(60))
        advanceTimeBy(49_000)
        assertEquals(emptyList(), pulses)
        advanceTimeBy(2_000)
        assertEquals(listOf(WARNING), pulses)
        advanceTimeBy(8_000)
        assertEquals(listOf(WARNING), pulses)
        advanceTimeBy(2_000)
        assertEquals(listOf(WARNING, END), pulses)
    }

    @Test
    fun aRestOfTenSecondsOrLessHasOnlyTheEnd() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(8))
        advanceTimeBy(30_000)
        assertEquals(listOf(END), pulses)
    }

    @Test
    fun aDeadlineJustPastStillEndsOnceWithoutAWarning() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.minusSeconds(3))
        advanceTimeBy(30_000)
        assertEquals(listOf(END), pulses)
    }

    @Test
    fun clearingAfterTheWarningCancelsTheEnd() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(60))
        advanceTimeBy(51_000)
        haptics.onDeadline(null)
        advanceTimeBy(30_000)
        assertEquals(listOf(WARNING), pulses)
        assertEquals(false, lock.held)
    }

    @Test
    fun theWakeLockStaysHeldAfterTheWarningUntilTheEnd() = runTest {
        val haptics = haptics()
        haptics.onDeadline(base.plusSeconds(60))
        advanceTimeBy(55_000)
        assertEquals(listOf(WARNING), pulses)
        assertEquals(true, lock.held)
        advanceTimeBy(6_000)
        assertEquals(listOf(WARNING, END), pulses)
        assertEquals(false, lock.held)
    }
}

/** Records how the wake lock was used; [held] follows acquire and release (not reference counted). */
internal class FakeWakeLock : HapticWakeLock {
    val acquired = mutableListOf<Long>()
    var held = false

    override fun acquire(timeoutMs: Long) {
        acquired += timeoutMs
        held = true
    }

    override fun release() {
        held = false
    }
}
