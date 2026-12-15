package `in`.beyondrep.app.watch

import org.json.JSONArray
import org.json.JSONObject

// Unit tests compile against Android's org.json API (the real library only runs them),
// and that API has no keySet() or toMap(). These use only what Android's has.

/** The object's keys. */
internal fun JSONObject.keyNames(): Set<String> = keys().asSequence().toSet()

/** The object as plain maps and lists, so two objects compare by value. */
internal fun JSONObject.toPlain(): Map<String, Any?> = keyNames().associateWith { plain(get(it)) }

private fun plain(value: Any?): Any? = when (value) {
    is JSONObject -> value.toPlain()
    is JSONArray -> (0 until value.length()).map { plain(value.get(it)) }
    JSONObject.NULL -> null
    else -> value
}
