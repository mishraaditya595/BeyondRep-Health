/// Tap links; exactly the destinations Dart `widgetRouteFor` accepts. Keep in sync with
/// apps/mobile/test/widgets/widget_destination_test.dart and Links.kt
/// (tool/test_widget_links_parity.py pins the Kotlin match).
public enum Links {
    public static let prefix = "beyondrep://open/"

    public static func today() -> String { prefix + "today" }
    public static func train() -> String { prefix + "train" }
    public static func active() -> String { prefix + "workout/active" }
    public static func next(planUuid: String) -> String { prefix + "workout/next?id=" + planUuid }
    public static func progress() -> String { prefix + "progress" }
    public static func recovery() -> String { prefix + "recovery" }
    public static func health() -> String { prefix + "health" }
    public static func energy() -> String { prefix + "health/energy" }
    public static func sleep() -> String { prefix + "health/sleep" }
    public static func heart() -> String { prefix + "health/heart" }
    public static func activity() -> String { prefix + "health/activity" }
    public static func body() -> String { prefix + "health/body" }

    public static let allStatic: [String] = [
        Links.today(), Links.train(), Links.active(), Links.progress(), Links.recovery(), Links.health(),
        Links.energy(), Links.sleep(), Links.heart(), Links.activity(), Links.body(),
    ]
}
