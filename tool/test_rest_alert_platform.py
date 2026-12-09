"""Guards the native wiring of the rest timer alerts (iOS half)."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "apps" / "mobile" / "ios"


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


if __name__ == "__main__":
    unittest.main()
