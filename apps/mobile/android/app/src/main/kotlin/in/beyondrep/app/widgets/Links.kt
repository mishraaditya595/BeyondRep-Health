package `in`.beyondrep.app.widgets

/**
 * Tap links; exactly the destinations Dart `widgetRouteFor` accepts. Keep in sync with
 * apps/mobile/test/widgets/widget_destination_test.dart.
 */
object Links {
    const val PREFIX = "beyondrep://open/"

    fun today() = "${PREFIX}today"
    fun train() = "${PREFIX}train"
    fun active() = "${PREFIX}workout/active"
    fun next(planUuid: String) = "${PREFIX}workout/next?id=$planUuid"
    fun progress() = "${PREFIX}progress"
    fun recovery() = "${PREFIX}recovery"
    fun health() = "${PREFIX}health"
    fun energy() = "${PREFIX}health/energy"
    fun sleep() = "${PREFIX}health/sleep"
    fun heart() = "${PREFIX}health/heart"
    fun activity() = "${PREFIX}health/activity"
    fun body() = "${PREFIX}health/body"

    val ALL_STATIC: List<String> = listOf(
        today(), train(), active(), progress(), recovery(), health(),
        energy(), sleep(), heart(), activity(), body(),
    )
}
