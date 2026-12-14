package `in`.beyondrep.wear.core.complication

/**
 * Lets a complication update request through at most once per [minIntervalMs] (10 minutes by
 * default), for passive data that can arrive often. A clock set back allows the next request.
 */
class UpdateThrottle(private val minIntervalMs: Long = 600_000) {
    private var lastMs: Long? = null

    /**
     * Null means request now (and starts a new window). Otherwise the milliseconds until the
     * current window ends: the caller asks again then, so the last batch inside a window still
     * reaches the face instead of being dropped. A delayed answer does not move the window.
     */
    @Synchronized
    fun decide(nowMs: Long): Long? {
        val last = lastMs
        if (last != null && nowMs >= last && nowMs - last < minIntervalMs) return minIntervalMs - (nowMs - last)
        lastMs = nowMs
        return null
    }

    fun shouldRequest(nowMs: Long): Boolean = decide(nowMs) == null
}
