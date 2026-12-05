"""Offline tests for the check that the iOS export options name a watch profile."""
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "codemagic_check_watch_profile.py"


def run(profiles):
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "export_options.plist"
        path.write_bytes(plistlib.dumps({"method": "app-store", "provisioningProfiles": profiles}))
        return subprocess.run(
            [sys.executable, str(SCRIPT), str(path)], capture_output=True, text=True
        )


ALL = {
    "in.beyondrep.app": "phone",
    "in.beyondrep.app.watchkitapp": "watch",
    "in.beyondrep.app.widgets": "widgets",
    "in.beyondrep.app.watchkitapp.widgets": "watch widgets",
}


def without(bundle):
    return {key: value for key, value in ALL.items() if key != bundle}


class WatchProfileCheckTest(unittest.TestCase):
    def test_passes_when_all_four_bundle_ids_have_a_profile(self):
        result = run(ALL)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_fails_without_a_watch_profile_and_points_to_the_fallback(self):
        result = run(without("in.beyondrep.app.watchkitapp"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("in.beyondrep.app.watchkitapp", result.stderr)
        self.assertIn("docs/IOS_TESTFLIGHT_CODEMAGIC.md", result.stderr)

    def test_fails_without_a_phone_profile(self):
        result = run(without("in.beyondrep.app"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("No signing profile for in.beyondrep.app.", result.stderr)
        self.assertNotIn("watchkitapp", result.stderr)
        self.assertNotIn("widgets", result.stderr)

    def test_fails_without_a_watch_widget_profile_and_names_it(self):
        result = run(without("in.beyondrep.app.watchkitapp.widgets"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("in.beyondrep.app.watchkitapp.widgets", result.stderr)

    def test_fails_without_a_phone_widget_profile_and_names_it(self):
        result = run(without("in.beyondrep.app.widgets"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("in.beyondrep.app.widgets", result.stderr)

    def test_missing_file_fails(self):
        result = subprocess.run(
            [sys.executable, str(SCRIPT), "/nonexistent/export_options.plist"],
            capture_output=True, text=True,
        )
        self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
