package `in`.beyondrep.wear.core.complication

/** The string extra on the explicit intent to `WearMainActivity` that names the screen to open. */
const val ROUTE_EXTRA = "in.beyondrep.wear.ROUTE"

/**
 * Where a complication or Tile tap opens the watch app (the allowlist shared with the Apple Watch,
 * `WatchLink.swift`). A tap only navigates; it never starts a workout.
 */
enum class WatchLink(val route: String) {
    HOME("home"), TRAIN("train"), WORKOUT("workout"), TODAY("today"), ENERGY("energy"),
    SLEEP("sleep"), HEART("heart"), HRV("hrv"), STEPS("steps"), RECOVERY("recovery");

    companion object {
        /** The link whose route is exactly [route]; anything else (other case, spaces, a query) is null. */
        fun fromRoute(route: String?): WatchLink? = entries.firstOrNull { it.route == route }
    }
}
