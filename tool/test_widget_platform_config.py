"""Guards the native wiring of home screen widget links and the snapshot file (#83)."""
from pathlib import Path
import plistlib
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "apps" / "mobile"
ANDROID_NS = "{http://schemas.android.com/apk/res/android}"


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
                and "android.intent.category.BROWSABLE" in cats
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


if __name__ == "__main__":
    unittest.main()
