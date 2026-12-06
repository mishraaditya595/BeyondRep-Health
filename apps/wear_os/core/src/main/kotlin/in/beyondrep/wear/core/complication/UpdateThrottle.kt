package `in`.beyondrep.wear.core.complication

/**
 * Lets a complication update request through at most once per [minIntervalMs] (10 minutes by
 * default), for passive data that can arrive often. A clock set back allows the next request.
 */
class UpdateThrottle(private val minIntervalMs: Long = 600_000) {
    private var lastMs: Long? = null

    @Synchronized
    fun shouldRequest(nowMs: Long): Boolean {
        val last = lastMs
        if (last != null && nowMs >= last && nowMs - last < minIntervalMs) return false
        lastMs = nowMs
        return true
    }
}
