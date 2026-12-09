"""Source pins for the phone widgets' background refresh of steps and active energy
(ADR-0024 amendment). The Swift and Kotlin behaviour itself runs on CI (SwiftPM, Gradle)."""
from pathlib import Path
import plistlib
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "apps" / "mobile" / "ios"
ANDROID = ROOT / "apps" / "mobile" / "android" / "app" / "src" / "main"
KOTLIN = ANDROID / "kotlin" / "in" / "beyondrep" / "app"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


class IosWidgetHealthRefreshTest(unittest.TestCase):
    REFRESHER = read(IOS / "Runner" / "WidgetHealthRefresher.swift")

    def test_background_delivery_entitlement_on_the_phone(self):
        ent = plistlib.loads((IOS / "Runner" / "Runner.entitlements").read_bytes())
        self.assertIs(ent.get("com.apple.developer.healthkit.background-delivery"), True)

    def test_observers_start_at_launch(self):
        self.assertIn("WidgetHealthRefresher.shared.start()", read(IOS / "Runner" / "AppDelegate.swift"))

    def test_observes_steps_and_active_energy_and_always_calls_completion(self):
        for needle in ("HKObserverQuery", "enableBackgroundDelivery", ".stepCount", ".activeEnergyBurned",
                       "SnapshotPatcher.patched", "SnapshotPatcher.hasConnectedHealth", "completion()", "defer { done() }"):
            self.assertIn(needle, self.REFRESHER)

    def test_writes_with_the_snapshot_protections_on_the_shared_queue(self):
        self.assertIn("completeFileProtectionUntilFirstUserAuthentication", self.REFRESHER)
        self.assertIn("isExcludedFromBackup", self.REFRESHER)
        self.assertIn("WidgetLinkBridge.io", self.REFRESHER)
        self.assertIn("static let io", read(IOS / "Runner" / "SceneDelegate.swift"))

    def test_no_logging(self):
        for token in ("print(", "NSLog", "os_log", "Logger("):
            self.assertNotIn(token, self.REFRESHER)

    def test_patcher_is_self_contained_for_the_runner_target(self):
        patcher = read(IOS / "Packages" / "BeyondRepWidgetCore" / "Sources" / "BeyondRepWidgetCore" / "SnapshotPatcher.swift")
        self.assertNotIn("LocalDate", patcher)
        pbx = read(IOS / "Runner.xcodeproj" / "project.pbxproj")
        self.assertEqual(len(re.findall(r"SnapshotPatcher\.swift in Sources", pbx)), 4)  # Runner + extension, each defined and listed
        self.assertIn("WidgetHealthRefresher.swift in Sources", pbx)


class AndroidWidgetHealthRefreshTest(unittest.TestCase):
    WORKER = read(KOTLIN / "widgets" / "HealthSnapshotWorker.kt")

    def test_manifest_asks_for_background_read(self):
        self.assertIn("android.permission.health.READ_HEALTH_DATA_IN_BACKGROUND", read(ANDROID / "AndroidManifest.xml"))

    def test_worker_is_periodic_and_needs_the_permission(self):
        self.assertIn("PeriodicWorkRequestBuilder", self.WORKER)
        self.assertIn("15, TimeUnit.MINUTES", self.WORKER)
        self.assertIn("READ_HEALTH_DATA_IN_BACKGROUND", self.WORKER)
        self.assertIn("SnapshotPatcher.patch", self.WORKER)

    def test_publish_and_patch_share_one_lock(self):
        self.assertIn("synchronized(SnapshotFileLock)", self.WORKER)
        self.assertIn("synchronized(SnapshotFileLock)", read(KOTLIN / "WidgetBridge.kt"))

    def test_scheduled_from_the_refresher(self):
        self.assertIn("HealthSnapshotWorker.schedule", read(KOTLIN / "widgets" / "WidgetRefresher.kt"))

    def test_no_logging_of_values(self):
        for token in ("Log.", "println", "print("):
            self.assertNotIn(token, self.WORKER)

    def test_dart_asks_for_the_background_permission_on_android_only(self):
        src = read(ROOT / "apps" / "mobile" / "lib" / "features" / "health" / "data" / "platform_health_reader.dart")
        self.assertIn("requestHealthDataInBackgroundAuthorization", src)


if __name__ == "__main__":
    unittest.main()
