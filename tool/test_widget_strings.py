"""Guards Android home screen widget wording and provider resources (#83 PR 2),
and that the iOS WidgetStrings.swift table carries the same English (#83 PR 3).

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
SWIFT_CORE = (
    ROOT / "apps" / "mobile" / "ios" / "Packages" / "BeyondRepWidgetCore" / "Sources" / "BeyondRepWidgetCore"
)
# TextRes entries that exist only on iOS (Lock Screen inline family), with their English.
SWIFT_ONLY = {
    "INLINE_ENERGY": "Energy %1$s · %2$s",
    "INLINE_SLEPT": "Slept %1$s",
    "INLINE_STEPS": "%1$s steps",
    "INLINE_RESTING": "Resting %1$s bpm",
    "INLINE_HRV": "HRV %1$s ms",
}
SWIFT_ACCESSORY_KINDS = ("train", "steps", "restingHR", "hrv")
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


def snake(camel):
    """connectHealth -> CONNECT_HEALTH."""
    return re.sub(r"(?<!^)(?=[A-Z])", "_", camel).upper()


def swift_text_res_cases():
    src = (SWIFT_CORE / "TextRes.swift").read_text()
    body = src[src.index("enum TextRes") :]
    return [snake(n) for n in re.findall(r"^\s*case (\w+)\s*$", body, re.MULTILINE)]


def swift_english():
    """UPPER_SNAKE name -> English from the `case .name: return "..."` lines of WidgetStrings.swift."""
    src = (SWIFT_CORE / "WidgetStrings.swift").read_text()
    body = src[src.index("static func template") :]
    return {
        snake(name): english
        for name, english in re.findall(r'^\s*case \.(\w+): return "([^"]*)"\s*$', body, re.MULTILINE)
    }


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


class SwiftWidgetStringsTest(unittest.TestCase):
    def test_every_swift_text_res_case_has_one_english_entry(self):
        cases = swift_text_res_cases()
        self.assertEqual(len(cases), len(set(cases)))
        english = swift_english()
        self.assertEqual(sorted(cases), sorted(english))

    def test_swift_text_res_is_android_plus_the_listed_swift_only_cases(self):
        self.assertEqual(
            set(swift_text_res_cases()), set(text_res_english()) | set(SWIFT_ONLY)
        )

    def test_swift_english_equals_android_english(self):
        strings = widget_strings()
        english = swift_english()
        for name, text in text_res_english().items():
            self.assertEqual(english[name], text, name)
            self.assertEqual(english[name], strings["widget_" + name.lower()], name)
        for name, text in SWIFT_ONLY.items():
            self.assertEqual(english[name], text, name)

    def test_swift_strings_avoid_forbidden_wording(self):
        english = swift_english()
        self.assertGreaterEqual(len(english), 44)
        for name, value in english.items():
            for pattern in FORBIDDEN:
                self.assertIsNone(
                    pattern.search(value), f"{name}: {value!r} matches {pattern.pattern}"
                )

    def test_swift_metric_and_kind_lists_match_android(self):
        src = (SWIFT_CORE / "ContentTypes.swift").read_text()
        metric = src[src.index("enum Metric") :]
        metric = metric[: metric.index("\n}")]
        self.assertEqual(re.findall(r'case \w+ = "(\w+)"', metric), list(METRIC_KEYS))
        kinds = src[src.index("enum WidgetKind") :]
        kinds = kinds[: kinds.index("\n}")]
        lines = [l for l in kinds.splitlines()[1:] if not l.strip().startswith("//")]
        cases = re.findall(r"[a-z][A-Za-z]*", " ".join(l.replace("case ", "") for l in lines))
        def camel(key):
            head, *rest = key.split("_")
            return head + "".join(p.title() for p in rest)
        self.assertEqual(cases, [camel(k) for k in KINDS] + list(SWIFT_ACCESSORY_KINDS))


if __name__ == "__main__":
    unittest.main()
