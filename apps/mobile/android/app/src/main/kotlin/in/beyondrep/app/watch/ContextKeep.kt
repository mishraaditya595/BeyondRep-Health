package `in`.beyondrep.app.watch

import org.json.JSONException
import org.json.JSONObject

/**
 * Whether a context item Dart left out of `updateContextKeeping` may stay on the Data Layer.
 *
 * Dart leaves `health_snapshot` out when it has no health read for today yet (the app just
 * started in the background, or it stayed alive past midnight). The item the background
 * worker refreshes ([WatchHealthWorker]) then stays, but only for the account of the binding
 * sent in the same call: a sign out (no binding) or another account deletes it, so the watch
 * never shows one account's health under another.
 */
object ContextKeep {
    /** Only health is refreshed in the background, so only health may be kept. */
    val KEEPABLE: Set<String> = setOf("health_snapshot")

    fun keeps(type: String, existingJson: String?, items: Map<String, String>): Boolean {
        if (type !in KEEPABLE) return false
        val existing = existingJson?.let(::read) ?: return false
        if (existing.optString("type") != type) return false
        val binding = items["account_binding"]?.let(::read) ?: return false
        val key = existing.optString("account_key")
        return key.isNotEmpty() && key == binding.optString("account_key")
    }

    private fun read(json: String): JSONObject? = try {
        JSONObject(json)
    } catch (_: JSONException) {
        null
    }
}
