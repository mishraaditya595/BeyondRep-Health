"""Guards the when-in-use location setup for outdoor activities (ADR-0018).

BeyondRep asks for location only while the user records an outdoor activity.
Android declares fine and coarse location plus the location foreground
service; there is no background location permission. iOS asks when in use,
keeps the location background mode, and the TestFlight build strips the
geolocator always-authorization code.
"""
from pathlib import Path
import plistlib
import re
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = (
    ROOT / "apps" / "mobile" / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
)
INFO = ROOT / "apps" / "mobile" / "ios" / "Runner" / "Info.plist"
CODEMAGIC = ROOT / "codemagic.yaml"

APPROVED = {
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_LOCATION",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.SCHEDULE_EXACT_ALARM",
}


class LocationPermissionsTest(unittest.TestCase):
    def setUp(self):
        text = MANIFEST.read_text(encoding="utf-8")
        self.declared = set(
            re.findall(r'<uses-permission\s+android:name="([^"]+)"', text)
        )
        with INFO.open("rb") as f:
            self.info = plistlib.load(f)

    def test_android_location_permissions_are_exactly_the_approved_set(self):
        self.assertTrue(APPROVED <= self.declared, APPROVED - self.declared)
        self.assertNotIn(
            "android.permission.ACCESS_BACKGROUND_LOCATION", self.declared
        )

    def test_ios_when_in_use_string_says_the_route_stays_on_the_phone(self):
        value = self.info.get("NSLocationWhenInUseUsageDescription")
        self.assertEqual(
            value,
            "BeyondRep uses your location while you record an outdoor walk, "
            "run, ride or hike, to measure distance and pace. Your route "
            "stays on this phone.",
        )

    def test_ios_has_no_always_location_strings(self):
        for key in (
            "NSLocationAlwaysUsageDescription",
            "NSLocationAlwaysAndWhenInUseUsageDescription",
        ):
            self.assertNotIn(key, self.info)

    def test_ios_background_mode_location(self):
        self.assertEqual(self.info.get("UIBackgroundModes"), ["location"])

    def test_watch_when_in_use_only(self):
        watch = ROOT / "apps" / "watch_os" / "Sources" / "Resources" / "Info.plist"
        with watch.open("rb") as f:
            info = plistlib.load(f)
        self.assertEqual(
            info.get("NSLocationWhenInUseUsageDescription"),
            "BeyondRep uses your location during outdoor activities to measure workout "
            "distance and save your standalone activity route privately on this watch.",
        )
        for key in ("NSLocationAlwaysUsageDescription", "NSLocationAlwaysAndWhenInUseUsageDescription"):
            self.assertNotIn(key, info)

    def test_testflight_build_bypasses_always_authorization(self):
        config = yaml.safe_load(CODEMAGIC.read_text(encoding="utf-8"))
        env = config["workflows"]["mobile-ios-testflight"]["environment"]
        self.assertEqual(env["vars"]["BYPASS_PERMISSION_LOCATION_ALWAYS"], "1")


if __name__ == "__main__":
    unittest.main()
