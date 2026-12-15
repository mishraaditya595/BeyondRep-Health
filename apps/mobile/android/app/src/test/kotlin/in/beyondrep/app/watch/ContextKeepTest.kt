package `in`.beyondrep.app.watch

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ContextKeepTest {
    private val a = "a".repeat(64)
    private val b = "b".repeat(64)

    private fun message(type: String, key: String?) = JSONObject()
        .put("schema_version", 1)
        .put("type", type)
        .apply { if (key != null) put("account_key", key) }
        .toString()

    @Test
    fun keepsAnItemOfTheSameAccountAsTheNewBinding() {
        val items = mapOf("account_binding" to message("account_binding", a))
        assertTrue(ContextKeep.keeps("health_snapshot", message("health_snapshot", a), items))
    }

    @Test
    fun dropsAnItemOfAnotherAccount() {
        val items = mapOf("account_binding" to message("account_binding", b))
        assertFalse(ContextKeep.keeps("health_snapshot", message("health_snapshot", a), items))
    }

    @Test
    fun dropsEverythingWithoutABinding() {
        // Sign out sends only account_cleared, or nothing.
        assertFalse(ContextKeep.keeps("health_snapshot", message("health_snapshot", a), emptyMap()))
        assertFalse(
            ContextKeep.keeps(
                "health_snapshot",
                message("health_snapshot", a),
                mapOf("account_cleared" to message("account_cleared", a)),
            ),
        )
    }

    @Test
    fun dropsWhatCannotBeRead() {
        val items = mapOf("account_binding" to message("account_binding", a))
        assertFalse(ContextKeep.keeps("health_snapshot", null, items))
        assertFalse(ContextKeep.keeps("health_snapshot", "{", items))
        assertFalse(ContextKeep.keeps("health_snapshot", message("health_snapshot", null), items))
        assertFalse(ContextKeep.keeps("health_snapshot", message("health_snapshot", ""), items))
        assertFalse(ContextKeep.keeps("health_snapshot", message("plans_snapshot", a), items))
        val badBinding = mapOf("account_binding" to "{")
        assertFalse(ContextKeep.keeps("health_snapshot", message("health_snapshot", a), badBinding))
    }

    @Test
    fun onlyHealthMayBeKept() {
        val items = mapOf("account_binding" to message("account_binding", a))
        assertFalse(ContextKeep.keeps("plans_snapshot", message("plans_snapshot", a), items))
        assertEquals(setOf("health_snapshot"), ContextKeep.KEEPABLE)
    }
}
