package `in`.beyondrep.wear.core.activity

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest

/** Packed coordinates relative to the recording owner's workout start. */
data class RoutePoint(
    val latitudeE7: Int,
    val longitudeE7: Int,
    val elapsedDeciseconds: Int,
    val accuracyDecimetres: Int,
)

/** Language-neutral BRAR v1 packet; this codec does not authenticate a peer or authorize transfer. */
object ActivityRoutePacket {
    private const val MAGIC = 0x42524152
    private const val VERSION = 1
    const val MAX_BYTES = 4 * 1024 * 1024
    const val MAX_POINTS = 200_000
    const val MAX_SEGMENTS = 4096
    const val MAX_ELAPSED = 99_999_990

    fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") {
            "%02x".format(it.toInt() and 0xff)
        }

    /** Size, counts and exact payload length are checked before allocating any point lists. */
    fun decode(
        bytes: ByteArray,
        durationDeciseconds: Int,
        expectedSha256: String? = null,
    ): List<List<RoutePoint>> {
        require(durationDeciseconds in 0..MAX_ELAPSED)
        require(bytes.size in 36..MAX_BYTES)
        if (expectedSha256 != null) {
            require(expectedSha256.matches(Regex("[0-9a-f]{64}")) && sha256(bytes) == expectedSha256)
        }
        val input = ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN)
        require(input.int == MAGIC && input.int == VERSION)
        val segmentCount = input.int
        val pointCount = input.int
        require(segmentCount in 1..MAX_SEGMENTS && pointCount in segmentCount..MAX_POINTS)
        require(bytes.size.toLong() == 16L + 4L * segmentCount + 16L * pointCount)
        var remaining = pointCount
        var previous = 0
        val result = ArrayList<List<RoutePoint>>(segmentCount)
        repeat(segmentCount) { index ->
            require(input.remaining() >= 4)
            val count = input.int
            val segmentsLeft = segmentCount - index - 1
            require(count in 1..(remaining - segmentsLeft))
            require(input.remaining().toLong() >= 16L * count + 20L * segmentsLeft)
            val segment = ArrayList<RoutePoint>(count)
            repeat(count) {
                val point = RoutePoint(input.int, input.int, input.int, input.int)
                validate(point, previous, durationDeciseconds)
                previous = point.elapsedDeciseconds
                segment.add(point)
            }
            remaining -= count
            result.add(segment)
        }
        require(remaining == 0 && !input.hasRemaining())
        return result
    }

    fun encode(segments: List<List<RoutePoint>>, durationDeciseconds: Int): ByteArray {
        require(durationDeciseconds in 0..MAX_ELAPSED)
        require(segments.size in 1..MAX_SEGMENTS)
        val count = segments.sumOf { it.size.toLong() }
        require(count in 1L..MAX_POINTS.toLong())
        val size = 16L + 4L * segments.size + 16L * count
        require(size <= MAX_BYTES)
        var previous = 0
        for (segment in segments) {
            require(segment.isNotEmpty())
            for (point in segment) {
                validate(point, previous, durationDeciseconds)
                previous = point.elapsedDeciseconds
            }
        }
        val output = ByteBuffer.allocate(size.toInt()).order(ByteOrder.BIG_ENDIAN)
        output.putInt(MAGIC).putInt(VERSION).putInt(segments.size).putInt(count.toInt())
        for (segment in segments) {
            output.putInt(segment.size)
            for (point in segment) {
                output.putInt(point.latitudeE7).putInt(point.longitudeE7)
                    .putInt(point.elapsedDeciseconds).putInt(point.accuracyDecimetres)
            }
        }
        return output.array()
    }

    private fun validate(point: RoutePoint, previous: Int, duration: Int) {
        require(point.latitudeE7 in -900_000_000..900_000_000)
        require(point.longitudeE7 in -1_800_000_000..1_800_000_000)
        require(point.elapsedDeciseconds in previous..duration)
        require(point.accuracyDecimetres in 0..250)
    }
}
