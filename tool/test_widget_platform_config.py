"""Guards the native wiring of home screen widget links and the snapshot file (#83)."""
from pathlib import Path
import plistlib
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "apps" / "mobile"
ANDROID_NS = "{http://schemas.android.com/apk/res/android}"
WIDGET_RECEIVERS = {
    "Today": "today",
    "NextWorkout": "next_workout",
    "Energy": "energy",
    "Weekly": "weekly",
    "Recovery": "recovery",
    "Sleep": "sleep",
    "HealthOverview": "health_overview",
    "Volume": "volume",
    "Streak": "streak",
    "Activity": "activity",
    "Heart": "heart",
    "Body": "body",
    "Metric": "metric",
}


class WidgetPlatformConfigTest(unittest.TestCase):
    def test_manifest_has_the_beyondrep_open_intent_filter_on_main_activity(self):
        tree = ET.parse(APP / "android/app/src/main/AndroidManifest.xml")
        main = next(
            a
            for a in tree.iter("activity")
            if a.get(ANDROID_NS + "name") == ".MainActivity"
        )
        found = False
        for f in main.findall("intent-filter"):
            actions = {e.get(ANDROID_NS + "name") for e in f.findall("action")}
            cats = {e.get(ANDROID_NS + "name") for e in f.findall("category")}
            data = [
                (e.get(ANDROID_NS + "scheme"), e.get(ANDROID_NS + "host"))
                for e in f.findall("data")
            ]
            if (
                "android.intent.action.VIEW" in actions
                and "android.intent.category.DEFAULT" in cats
                and "android.intent.category.BROWSABLE" not in cats
                and data == [("beyondrep", "open")]
            ):
                found = True
        self.assertTrue(found)

    def test_info_plist_has_the_beyondrep_url_scheme(self):
        with (APP / "ios/Runner/Info.plist").open("rb") as f:
            info = plistlib.load(f)
        types = info.get("CFBundleURLTypes", [])
        self.assertTrue(
            any(
                t.get("CFBundleURLSchemes") == ["beyondrep"]
                and t.get("CFBundleURLName") == "in.beyondrep.app.open"
                for t in types
            )
        )

    def test_widget_bridge_writes_under_no_backup_dir_with_temp_then_rename(self):
        src = (
            APP / "android/app/src/main/kotlin/in/beyondrep/app/WidgetBridge.kt"
        ).read_text()
        self.assertIn("noBackupFilesDir", src)
        self.assertIn("snapshot.json.tmp", src)
        self.assertIn("renameTo", src)
        self.assertLess(src.index("snapshot.json.tmp"), src.index("renameTo"))
        self.assertIn('"beyondrep/widgets"', src)
        self.assertNotIn("context.filesDir", src)
        self.assertNotIn(" filesDir", src)
        self.assertIn("FileOutputStream", src)
        self.assertIn(".sync()", src)
        self.assertLess(src.index(".sync()"), src.index("renameTo"))

    def test_runner_entitlements_declare_the_widget_app_group(self):
        with (APP / "ios/Runner/Runner.entitlements").open("rb") as f:
            ent = plistlib.load(f)
        self.assertEqual(
            ent.get("com.apple.security.application-groups"), ["group.in.beyondrep.app"]
        )
        self.assertTrue(ent.get("com.apple.developer.healthkit"))

    def test_ios_widget_bridge_writes_the_snapshot_into_the_app_group(self):
        src = (APP / "ios/Runner/SceneDelegate.swift").read_text()
        self.assertEqual(src.count('"group.in.beyondrep.app"'), 1)
        for needle in (
            "containerURL(",
            "forSecurityApplicationGroupIdentifier:",
            ".atomic",
            "completeFileProtectionUntilFirstUserAuthentication",
            "isExcludedFromBackup",
            "reloadAllTimelines",
            "import WidgetKit",
            "#available(iOS 14.0, *)",
            '"publish"',
            '"clear"',
            'FlutterError(code: "failed", message: nil, details: nil)',
        ):
            self.assertIn(needle, src, needle)
        self.assertNotIn("Android only", src)
        self.assertNotIn("answer not implemented", src)
        for banned in ("print(", "NSLog", "os_log", "Logger("):
            self.assertNotIn(banned, src, banned)

    def test_flutter_deep_linking_is_off_so_links_reach_the_dart_allowlist(self):
        tree = ET.parse(APP / "android/app/src/main/AndroidManifest.xml")
        main = next(
            a
            for a in tree.iter("activity")
            if a.get(ANDROID_NS + "name") == ".MainActivity"
        )
        values = {
            m.get(ANDROID_NS + "name"): m.get(ANDROID_NS + "value")
            for m in main.findall("meta-data")
        }
        self.assertEqual(values.get("flutter_deeplinking_enabled"), "false")
        with (APP / "ios/Runner/Info.plist").open("rb") as f:
            info = plistlib.load(f)
        self.assertIs(info.get("FlutterDeepLinkingEnabled"), False)

    def test_main_activity_offers_the_launch_link_when_the_engine_is_configured(self):
        src = (
            APP / "android/app/src/main/kotlin/in/beyondrep/app/MainActivity.kt"
        ).read_text()
        start = src.index("override fun configureFlutterEngine")
        end = src.index("override fun", start + 10)
        self.assertIn("offerLaunch(intent)", src[start:end])
        create = src[src.index("override fun onCreate") : start]
        self.assertNotIn("offerLaunch", create)

    def test_manifest_declares_the_13_widget_receivers(self):
        tree = ET.parse(APP / "android/app/src/main/AndroidManifest.xml")
        receivers = {
            r.get(ANDROID_NS + "name"): r for r in tree.iter("receiver")
        }
        names = {f".widgets.{k}WidgetReceiver": v for k, v in WIDGET_RECEIVERS.items()}
        self.assertEqual(
            {n for n in receivers if n.startswith(".widgets.")}, set(names)
        )
        for name, kind in names.items():
            r = receivers[name]
            self.assertEqual(r.get(ANDROID_NS + "exported"), "true", name)
            self.assertEqual(
                r.get(ANDROID_NS + "label"), f"@string/widget_{kind}_label", name
            )
            filters = r.findall("intent-filter")
            actions = {
                a.get(ANDROID_NS + "name") for f in filters for a in f.findall("action")
            }
            cats = {
                c.get(ANDROID_NS + "name") for f in filters for c in f.findall("category")
            }
            self.assertEqual(actions, {"android.appwidget.action.APPWIDGET_UPDATE"})
            self.assertNotIn("android.intent.category.BROWSABLE", cats)
            meta = {
                m.get(ANDROID_NS + "name"): m.get(ANDROID_NS + "resource")
                for m in r.findall("meta-data")
            }
            self.assertEqual(
                meta, {"android.appwidget.provider": f"@xml/widget_{kind}"}, name
            )
        src = (
            APP
            / "android/app/src/main/kotlin/in/beyondrep/app/widgets/BeyondRepWidgets.kt"
        ).read_text()
        for k in WIDGET_RECEIVERS:
            self.assertIn(f"class {k}WidgetReceiver : GlanceAppWidgetReceiver()", src)
            self.assertIn(f"class {k}Widget : BeyondRepWidget(", src)

    def test_widget_bridge_refreshes_widgets_only_after_success(self):
        src = (
            APP / "android/app/src/main/kotlin/in/beyondrep/app/WidgetBridge.kt"
        ).read_text()
        run = src[src.index("private fun runOffMain") :]
        self.assertIn("WidgetRefresher.refresh(context)", run)
        self.assertLess(run.index("work()"), run.index("WidgetRefresher.refresh(context)"))
        self.assertIn("if (ok)", run[: run.index("WidgetRefresher.refresh(context)")])

    def test_widget_taps_open_main_activity_with_an_explicit_view_intent(self):
        src = (
            APP / "android/app/src/main/kotlin/in/beyondrep/app/widgets/ui/Strings.kt"
        ).read_text()
        self.assertIn("actionStartActivity(", src)
        self.assertIn("Intent(Intent.ACTION_VIEW, Uri.parse(link))", src)
        self.assertIn(".setClass(context, MainActivity::class.java)", src)

    def test_widget_ui_never_concatenates_user_visible_text(self):
        ui = APP / "android/app/src/main/kotlin/in/beyondrep/app/widgets/ui"
        for path in sorted(ui.glob("*.kt")):
            src = path.read_text()
            self.assertNotIn('+ " "', src, path.name)
            self.assertNotIn('" · "', src, path.name)

    def test_metric_widget_is_configurable_through_its_setup_activity(self):
        res = APP / "android/app/src/main/res/xml/widget_metric.xml"
        provider = ET.parse(res).getroot()
        self.assertEqual(
            provider.get(ANDROID_NS + "configure"),
            "in.beyondrep.app.widgets.MetricConfigActivity",
        )
        self.assertEqual(
            provider.get(ANDROID_NS + "widgetFeatures"),
            "reconfigurable|configuration_optional",
        )
        for other in (APP / "android/app/src/main/res/xml").glob("widget_*.xml"):
            if other.name != "widget_metric.xml":
                self.assertIsNone(
                    ET.parse(other).getroot().get(ANDROID_NS + "configure"), other.name
                )
        tree = ET.parse(APP / "android/app/src/main/AndroidManifest.xml")
        act = next(
            a
            for a in tree.iter("activity")
            if a.get(ANDROID_NS + "name") == ".widgets.MetricConfigActivity"
        )
        self.assertEqual(act.get(ANDROID_NS + "exported"), "true")
        self.assertEqual(act.get(ANDROID_NS + "excludeFromRecents"), "true")
        self.assertEqual(act.get(ANDROID_NS + "taskAffinity"), "")
        actions = {
            e.get(ANDROID_NS + "name")
            for f in act.findall("intent-filter")
            for e in f.findall("action")
        }
        self.assertEqual(actions, {"android.appwidget.action.APPWIDGET_CONFIGURE"})

    def test_metric_config_activity_only_accepts_its_own_widgets(self):
        src = (
            APP
            / "android/app/src/main/kotlin/in/beyondrep/app/widgets/MetricConfigActivity.kt"
        ).read_text()
        create = src[src.index("override fun onCreate") : src.index("private fun row")]
        self.assertLess(create.index("setResult(RESULT_CANCELED)"), create.index("finish()"))
        self.assertIn("getAppWidgetInfo(appWidgetId)", create)
        self.assertIn("MetricWidgetReceiver::class.java.name", create)
        self.assertIn("packageName", create)
        choose = src[src.index("private fun choose") : src.index("override fun onDestroy")]
        self.assertIn("try {", choose)
        self.assertIn("catch (e: CancellationException)", choose)
        self.assertIn("saving", choose)
        self.assertLess(choose.index("MetricStore.save"), choose.index("RESULT_OK"))

    def test_expiry_worker_is_unique_and_replaces(self):
        src = (
            APP / "android/app/src/main/kotlin/in/beyondrep/app/widgets/ExpiryWorker.kt"
        ).read_text()
        self.assertIn('"beyondrep_widget_expiry"', src)
        self.assertIn("ExistingWorkPolicy.REPLACE", src)
        self.assertIn("RefreshTime.next(", src)


if __name__ == "__main__":
    unittest.main()
