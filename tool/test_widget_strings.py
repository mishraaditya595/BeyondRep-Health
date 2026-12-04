"""Guards Android home screen widget wording and provider resources (#83 PR 2).

Matches the app's wording guards: no "plan"/"planned", no "readiness", no
weekday-program wording and no "Rest day" in any user-visible widget string.
"""
from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ANDROID = ROOT / "apps" / "mobile" / "android" / "app" / "src" / "main"
RES = ANDROID / "res"
WIDGETS = ANDROID / "kotlin" / "in" / "beyondrep" / "app" / "widgets"
ANDROID_NS = "{http://schemas.android.com/apk/res/android}"

KINDS = (
    "today",
    "next_workout",
    "energy",
    "weekly",
    "recovery",
    "sleep",
    "health_overview",
    "volume",
    "streak",
    "activity",
    "heart",
    "body",
    "metric",
)
METRIC_KEYS = (
    "energy",
    "sleep",
    "steps",
    "active_kcal",
    "resting_hr",
    "hrv",
    "weight",
    "volume",
    "streak",
    "workouts_week",
)
FORBIDDEN = (
    re.compile(r"\bplan(ned|s)?\b", re.IGNORECASE),
    re.compile(r"readiness", re.IGNORECASE),
    re.compile(r"rest day", re.IGNORECASE),
    re.compile(
        r"\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)s?\b",
        re.IGNORECASE,
    ),
)


def widget_strings():
    tree = ET.parse(RES / "values" / "strings.xml")
    return {
        e.get("name"): "".join(e.itertext())
        for e in tree.getroot().iter("string")
        if e.get("name", "").startswith("widget_")
    }


def text_res_english():
    """TextRes entries and the English in their doc comments (WidgetContent.kt)."""
    src = (WIDGETS / "WidgetContent.kt").read_text()
    body = src[src.index("enum class TextRes") :]
    body = body[: body.index("\n}")]
    return dict(
        (name, english)
        for english, name in re.findall(r'/\*\* "([^"]*)"[^*]*\*/ ([A-Z_]+),', body)
    )


class WidgetStringsTest(unittest.TestCase):
    def test_widget_strings_avoid_forbidden_wording(self):
        strings = widget_strings()
        self.assertTrue(strings)
        for name, value in strings.items():
            for pattern in FORBIDDEN:
                self.assertIsNone(
                    pattern.search(value), f"{name}: {value!r} matches {pattern.pattern}"
                )

    def test_every_text_res_entry_has_its_english_string(self):
        strings = widget_strings()
        entries = text_res_english()
        self.assertGreaterEqual(len(entries), 39)
        for name, english in entries.items():
            key = "widget_" + name.lower()
            self.assertIn(key, strings)
            self.assertEqual(strings[key], english, key)

    def test_text_res_maps_to_the_matching_string_resource(self):
        src = (WIDGETS / "ui" / "Strings.kt").read_text()
        pairs = re.findall(r"TextRes\.([A-Z_]+) -> R\.string\.(widget_[a-z_]+)", src)
        self.assertEqual({p[0] for p in pairs}, set(text_res_english()))
        for name, res in pairs:
            self.assertEqual(res, "widget_" + name.lower())

    def test_every_kind_has_a_label_description_and_preview(self):
        strings = widget_strings()
        for kind in KINDS:
            self.assertIn(f"widget_{kind}_label", strings)
            self.assertIn(f"widget_{kind}_description", strings)
            self.assertTrue((RES / "layout" / f"widget_preview_{kind}.xml").exists(), kind)

    def test_every_metric_has_a_label(self):
        strings = widget_strings()
        for key in METRIC_KEYS:
            self.assertIn(f"widget_metric_{key}", strings)

    def test_providers_never_poll_and_never_reach_the_lock_screen(self):
        providers = sorted((RES / "xml").glob("widget_*.xml"))
        self.assertEqual(
            sorted(p.stem for p in providers), sorted(f"widget_{k}" for k in KINDS)
        )
        for path in providers:
            text = path.read_text()
            self.assertIn('android:updatePeriodMillis="0"', text, path.name)
            self.assertNotIn("keyguard", text, path.name)
            root = ET.parse(path).getroot()
            self.assertEqual(root.tag, "appwidget-provider")
            self.assertEqual(root.get(ANDROID_NS + "widgetCategory"), "home_screen")
            kind = path.stem[len("widget_") :]
            self.assertEqual(
                root.get(ANDROID_NS + "description"), f"@string/widget_{kind}_description"
            )
            self.assertEqual(
                root.get(ANDROID_NS + "previewLayout"), f"@layout/widget_preview_{kind}"
            )


if __name__ == "__main__":
    unittest.main()
