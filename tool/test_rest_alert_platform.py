"""Guards the native wiring of the rest timer alerts (iOS and Android)."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "apps" / "mobile" / "ios"
ANDROID_MAIN = ROOT / "apps" / "mobile" / "android" / "app" / "src" / "main"
KOTLIN = ANDROID_MAIN / "kotlin" / "in" / "beyondrep" / "app"


class RestAlertIosTest(unittest.TestCase):
    def setUp(self):
        self.bridge = IOS / "Runner" / "RestAlertBridge.swift"

    def test_bridge_exists_with_channel_ids_and_exact_titles(self):
        self.assertTrue(self.bridge.is_file())
        src = self.bridge.read_text()
        for needle in (
            "beyondrep/rest_alerts",
            "beyondrep.rest.warning",
            "beyondrep.rest.end",
            "Rest ends in 10 s",
            "Rest over, next set",
            "FlutterMethodNotImplemented",
        ):
            self.assertIn(needle, src)

    def test_bridge_uses_no_critical_or_time_sensitive_level(self):
        src = self.bridge.read_text()
        self.assertNotIn(".criticalAlert", src)
        self.assertNotIn(".timeSensitive", src)

    def test_bridge_is_in_the_runner_target(self):
        project = (IOS / "Runner.xcodeproj" / "project.pbxproj").read_text()
        self.assertIn("RestAlertBridge.swift in Sources", project)
        self.assertIn("path = RestAlertBridge.swift", project)
        group_lines = [
            l for l in project.splitlines() if "RestAlertBridge.swift */," in l
        ]
        self.assertTrue(group_lines)

    def test_app_delegate_registers_the_bridge(self):
        src = (IOS / "Runner" / "AppDelegate.swift").read_text()
        self.assertIn("RestAlertBridge", src)


class RestAlertAndroidTest(unittest.TestCase):
    def setUp(self):
        self.manifest = (ANDROID_MAIN / "AndroidManifest.xml").read_text()
        self.bridge = KOTLIN / "RestAlertBridge.kt"
        self.receiver = KOTLIN / "RestAlertReceiver.kt"

    def test_manifest_declares_exact_alarm_permission_and_private_receiver(self):
        self.assertIn("android.permission.SCHEDULE_EXACT_ALARM", self.manifest)
        self.assertNotIn("USE_EXACT_ALARM", self.manifest)
        self.assertRegex(
            self.manifest,
            r'<receiver\s+android:name="\.RestAlertReceiver"\s+android:exported="false"\s*/>',
        )

    def test_bridge_has_channel_alarm_calls_and_settings_intent(self):
        self.assertTrue(self.bridge.is_file())
        src = self.bridge.read_text()
        for needle in (
            "beyondrep/rest_alerts",
            "setExactAndAllowWhileIdle",
            "setAndAllowWhileIdle",
            "canScheduleExactAlarms",
            "ACTION_REQUEST_SCHEDULE_EXACT_ALARM",
            "FLAG_IMMUTABLE",
            "Rest ends in 10 s",
            "Rest over, next set",
            "notImplemented",
        ):
            self.assertIn(needle, src)

    def test_receiver_posts_each_kind_on_its_own_channel_with_a_mono_icon(self):
        self.assertTrue(self.receiver.is_file())
        src = self.receiver.read_text()
        for needle in (
            "rest_timer_warning",
            "rest_timer_end",
            "Rest ending soon",
            "Rest over",
            "7421",
            "7422",
            "IMPORTANCE_HIGH",
            "POST_NOTIFICATIONS",
            "setAutoCancel(true)",
        ):
            self.assertIn(needle, src)
        self.assertNotIn('"rest_timer"', src)
        self.assertNotIn("applicationInfo.icon", src)
        self.assertIn("R.drawable.ic_stat_rest", src)
        icon = ANDROID_MAIN / "res" / "drawable" / "ic_stat_rest.xml"
        self.assertTrue(icon.is_file())
        icon_src = icon.read_text()
        self.assertIn("#FFFFFFFF", icon_src)
        self.assertNotIn("android:strokeColor", icon_src.replace("#FFFFFFFF", ""))

    def test_main_activity_wires_the_bridge_to_the_permission_flow(self):
        src = (KOTLIN / "MainActivity.kt").read_text()
        self.assertIn("RestAlertBridge(", src)
        self.assertIn("requestNotificationPermission", src)


if __name__ == "__main__":
    unittest.main()
