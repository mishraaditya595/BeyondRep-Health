package `in`.beyondrep.wear.core.activity

import `in`.beyondrep.wear.core.FixtureLoader
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.nio.ByteBuffer
import java.util.Base64
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class ActivityRoutePacketTest {
    private val fixture = Json.parseToJsonElement(
        FixtureLoader.text("contracts/activity_route/v1/fixtures/route_packet.json"),
    ).jsonObject
    private val bytes = Base64.getDecoder().decode(fixture.getValue("base64").jsonPrimitive.content)
    private val digest = fixture.getValue("sha256").jsonPrimitive.content

    @Test
    fun sharedPacketRoundTripsWithoutBridgingSegments() {
        val segments = ActivityRoutePacket.decode(bytes, 500, digest)
        assertEquals(listOf(2, 1), segments.map { it.size })
        assertEquals(RoutePoint(100, -100, 0, 50), segments[0][0])
        assertEquals(RoutePoint(-300, 300, 500, 70), segments[1][0])
        assertContentEquals(bytes, ActivityRoutePacket.encode(segments, 500))
        assertEquals(digest, ActivityRoutePacket.sha256(bytes))
    }

    @Test
    fun rejectsCorruptionAndTruncation() {
        val corrupt = bytes.copyOf().also { it[it.lastIndex] = 1 }
        assertFailsWith<IllegalArgumentException> { ActivityRoutePacket.decode(corrupt, 500, digest) }
        for (size in 0 until bytes.size) {
            assertFailsWith<IllegalArgumentException> { ActivityRoutePacket.decode(bytes.copyOf(size), 500) }
        }
        assertFailsWith<IllegalArgumentException> { ActivityRoutePacket.decode(bytes + 0.toByte(), 500) }
        assertFailsWith<IllegalArgumentException> { ActivityRoutePacket.decode(bytes, 499) }
    }

    @Test
    fun rejectsInvalidHeaderAndPointBounds() {
        for ((offset, value) in listOf(
            0 to 0, 4 to 2, 8 to Int.MAX_VALUE, 12 to Int.MAX_VALUE,
            16 to 0, 20 to 900000001, 24 to -1800000001, 28 to -1,
            32 to 251, 64 to 9,
        )) {
            val changed = bytes.copyOf()
            ByteBuffer.wrap(changed).putInt(offset, value)
            assertFailsWith<IllegalArgumentException>("offset $offset") {
                ActivityRoutePacket.decode(changed, 500)
            }
        }
    }

    @Test
    fun encoderRejectsInvalidSegmentsAndTimes() {
        val point = RoutePoint(0, 0, 10, 5)
        assertFailsWith<IllegalArgumentException> { ActivityRoutePacket.encode(emptyList(), 20) }
        assertFailsWith<IllegalArgumentException> { ActivityRoutePacket.encode(listOf(emptyList()), 20) }
        assertFailsWith<IllegalArgumentException> {
            ActivityRoutePacket.encode(listOf(listOf(point), listOf(point.copy(elapsedDeciseconds = 9))), 20)
        }
        assertFailsWith<IllegalArgumentException> {
            ActivityRoutePacket.encode(listOf(listOf(point.copy(accuracyDecimetres = -1))), 20)
        }
    }
}
