"""Wear OS complications, Tiles and passive data (#83 PR 4): the app manifest declares exactly the
allowed permissions, the 10 complication data sources with their types, the 4 Tiles with distinct
previews, the passive listener, the boot receiver and the time change receiver; labels avoid the
forbidden wording; passive registration names only steps and heart rate; the complication, Tile and
passive code never logs. Run from the repository root.
"""

import re
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

try:
    from test_widget_strings import FORBIDDEN
except ImportError:  # run as `python3 -m unittest tool.<module>` from the root
    from tool.test_widget_strings import FORBIDDEN

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "apps" / "wear_os" / "app" / "src" / "main"
MANIFEST = APP / "AndroidManifest.xml"
SOURCES = APP / "java" / "in" / "beyondrep" / "wear"
STRINGS = APP / "res" / "values" / "complications.xml"
ANDROID = "{http://schemas.android.com/apk/res/android}"

PERMISSIONS = {
    "android.permission.BODY_SENSORS",
    "android.permission.ACTIVITY_RECOGNITION",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_HEALTH",
    "android.permission.FOREGROUND_SERVICE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.VIBRATE",
    "android.permission.WAKE_LOCK",
    "android.permission.BODY_SENSORS_BACKGROUND",
    "android.permission.RECEIVE_BOOT_COMPLETED",
}

# Data source class -> supported types, in the contract's kind order.
DATA_SOURCES = {
    "EnergyDataSource": {"SHORT_TEXT", "LONG_TEXT", "RANGED_VALUE"},
    "NextWorkoutDataSource": {"SHORT_TEXT", "LONG_TEXT"},
    "TrainDataSource": {"SHORT_TEXT", "MONOCHROMATIC_IMAGE"},
    "WeeklyDataSource": {"SHORT_TEXT", "LONG_TEXT", "RANGED_VALUE"},
    "SleepDataSource": {"SHORT_TEXT", "LONG_TEXT"},
    "RestingHrDataSource": {"SHORT_TEXT"},
    "HrvDataSource": {"SHORT_TEXT"},
    "StepsDataSource": {"SHORT_TEXT"},
    "ActiveKcalDataSource": {"SHORT_TEXT"},
    "RecoveryDataSource": {"SHORT_TEXT", "LONG_TEXT", "RANGED_VALUE"},
}
TILES = {"TodayTileService", "TrainingTileService", "RecoveryTileService", "ConsistencyTileService"}

COMPLICATION_PERMISSION = "com.google.android.wearable.permission.BIND_COMPLICATION_PROVIDER"
COMPLICATION_ACTION = "android.support.wearable.complications.ACTION_COMPLICATION_UPDATE_REQUEST"
SUPPORTED_TYPES = "android.support.wearable.complications.SUPPORTED_TYPES"
UPDATE_PERIOD = "android.support.wearable.complications.UPDATE_PERIOD_SECONDS"
TILE_PERMISSION = "com.google.android.wearable.permission.BIND_TILE_PROVIDER"
TILE_ACTION = "androidx.wear.tiles.action.BIND_TILE_PROVIDER"
TILE_PREVIEW = "androidx.wear.tiles.PREVIEW"
PASSIVE_PERMISSION = "com.google.android.wearable.healthservices.permission.PASSIVE_DATA_BINDING"


def manifest():
    return ET.parse(MANIFEST).getroot()


def components(tag):
    """Components of `tag` by their simple class name (the part after the last dot)."""
    application = manifest().find("application")
    return {c.get(ANDROID + "name").rsplit(".", 1)[-1]: c for c in application.findall(tag)}


def actions(component):
    return {a.get(ANDROID + "name") for f in component.findall("intent-filter") for a in f.findall("action")}


def meta(component):
    return {m.get(ANDROID + "name"): m for m in component.findall("meta-data")}


def strings():
    root = ET.parse(STRINGS).getroot()
    return {s.get("name"): "".join(s.itertext()) for s in root.findall("string")}


class WearComplicationsConfigTest(unittest.TestCase):
    def test_permissions_are_exactly_the_allowed_ones(self):
        declared = [p.get(ANDROID + "name") for p in manifest().findall("uses-permission")]
        self.assertEqual(len(declared), len(set(declared)), "duplicate permission")
        self.assertEqual(set(declared), PERMISSIONS)

    def test_ten_data_sources_with_their_types(self):
        services = components("service")
        for name, types in DATA_SOURCES.items():
            with self.subTest(source=name):
                service = services.get(name)
                self.assertIsNotNone(service, name)
                self.assertEqual(service.get(ANDROID + "permission"), COMPLICATION_PERMISSION)
                self.assertEqual(service.get(ANDROID + "exported"), "true")
                self.assertIn(COMPLICATION_ACTION, actions(service))
                data = meta(service)
                declared = data[SUPPORTED_TYPES].get(ANDROID + "value").split(",")
                self.assertEqual(len(declared), len(set(declared)))
                self.assertEqual(set(t.strip() for t in declared), types)
                self.assertEqual(data[UPDATE_PERIOD].get(ANDROID + "value"), "0")
                self.assertTrue(service.get(ANDROID + "label", "").startswith("@string/"))
        sources = [n for n, s in services.items() if COMPLICATION_ACTION in actions(s)]
        self.assertEqual(set(sources), set(DATA_SOURCES))

    def test_four_tiles_with_previews(self):
        services = components("service")
        tiles = {n for n, s in services.items() if TILE_ACTION in actions(s)}
        self.assertEqual(tiles, TILES)
        for name in TILES:
            with self.subTest(tile=name):
                service = services[name]
                self.assertEqual(service.get(ANDROID + "permission"), TILE_PERMISSION)
                self.assertEqual(service.get(ANDROID + "exported"), "true")
                self.assertTrue(meta(service)[TILE_PREVIEW].get(ANDROID + "resource").startswith("@drawable/"))

    def test_tile_previews_differ(self):
        services = components("service")
        previews = [meta(services[name])[TILE_PREVIEW].get(ANDROID + "resource") for name in sorted(TILES)]
        self.assertEqual(len(set(previews)), len(TILES))
        bodies = {(APP / "res" / "drawable" / f"{p.split('/', 1)[1]}.xml").read_bytes() for p in previews}
        self.assertEqual(len(bodies), len(TILES), "two Tile previews have the same drawable content")

    def test_time_change_receiver_refreshes_at_a_zone_or_clock_change(self):
        receiver = components("receiver")["TimeChangeReceiver"]
        self.assertEqual(receiver.get(ANDROID + "exported"), "true")
        self.assertEqual(
            actions(receiver), {"android.intent.action.TIMEZONE_CHANGED", "android.intent.action.TIME_SET"}
        )

    def test_passive_service_and_boot_receiver(self):
        passive = components("service")["PassiveDataService"]
        self.assertEqual(passive.get(ANDROID + "permission"), PASSIVE_PERMISSION)
        self.assertEqual(passive.get(ANDROID + "exported"), "true")
        boot = components("receiver")["BootReceiver"]
        self.assertEqual(boot.get(ANDROID + "exported"), "true")
        self.assertIn("android.intent.action.BOOT_COMPLETED", actions(boot))

    def test_labels_avoid_forbidden_wording(self):
        table = strings()
        self.assertGreaterEqual(len(table), 14)
        for name, value in table.items():
            for pattern in FORBIDDEN:
                self.assertIsNone(pattern.search(value), f"{name}: {value!r} matches {pattern.pattern}")
        for component in list(components("service").values()):
            label = component.get(ANDROID + "label")
            if label and label.startswith("@string/"):
                self.assertIn(label[len("@string/"):], table, label)

    def test_passive_registration_names_steps_and_heart_rate_only(self):
        source = (SOURCES / "passive" / "PassiveRegistration.kt").read_text(encoding="utf-8")
        self.assertIn("STEPS_DAILY", source)
        self.assertIn("HEART_RATE_BPM", source)
        self.assertNotIn("CALORIES_DAILY", source)

    def test_passive_batch_inside_the_throttle_window_is_delayed_not_dropped(self):
        # The app module compiles only on GitHub CI, so the source is pinned here.
        passive = (SOURCES / "passive" / "PassiveDataService.kt").read_text(encoding="utf-8")
        self.assertIn("throttle.decide(", passive)
        self.assertIn("ComplicationUpdateWorker.scheduleAfter(app,", passive)
        self.assertNotIn("shouldRequest", passive)
        worker = (SOURCES / "complication" / "ComplicationUpdateWorker.kt").read_text(encoding="utf-8")
        self.assertRegex(worker, r"class ComplicationUpdateWorker\([^)]*\)\s*:\s*CoroutineWorker\(")
        self.assertIn("ComplicationUpdates.requestAll(applicationContext)", worker)
        self.assertIn('"beyondrep_complication_trailing"', worker)
        self.assertIn("ExistingWorkPolicy.KEEP", worker)
        self.assertIn("setInitialDelay(", worker)

    def test_no_log_calls_in_passive_complication_and_tile_code(self):
        for folder in ("passive", "complication", "tiles"):
            files = sorted((SOURCES / folder).glob("*.kt"))
            self.assertTrue(files, folder)
            for path in files:
                with self.subTest(file=path.name):
                    self.assertIsNone(re.search(r"\bLog\.", path.read_text(encoding="utf-8")))


if __name__ == "__main__":
    unittest.main()
