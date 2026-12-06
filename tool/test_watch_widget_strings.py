"""Watch complication wording (#83 PR 4): the Apple Watch string table carries the phone's English
for every key it shares with the phone widgets, adds only the listed watch-only keys, avoids the
forbidden wording, and allows exactly the reference's tap links. The Wear OS core table
(`WatchWidgetStrings.kt`) has the same keys in UPPER_SNAKE with the same English, and the Wear
`WatchLink` the same links. Run from the repository root.
"""

import re
import unittest
from pathlib import Path

try:
    from test_watch_complication_cases import ALLOWED_LINKS
    from test_widget_strings import FORBIDDEN
except ImportError:  # run as `python3 -m unittest tool.<module>` from the root
    from tool.test_watch_complication_cases import ALLOWED_LINKS
    from tool.test_widget_strings import FORBIDDEN

ROOT = Path(__file__).resolve().parents[1]
WATCH_CORE = (
    ROOT / "apps" / "watch_os" / "Packages" / "BeyondRepWatchCore" / "Sources" / "BeyondRepWatchCore"
    / "Complication"
)
PHONE_STRINGS = (
    ROOT / "apps" / "mobile" / "ios" / "Packages" / "BeyondRepWidgetCore" / "Sources"
    / "BeyondRepWidgetCore" / "WidgetStrings.swift"
)
WEAR_CORE = (
    ROOT / "apps" / "wear_os" / "core" / "src" / "main" / "kotlin" / "in" / "beyondrep" / "wear" / "core"
    / "complication"
)
KOTLIN_LINE = re.compile(r'^\s*WatchWidgetText\.(\w+) -> "((?:[^"\\]|\\.)*)"\s*$', re.MULTILINE)
CASE_LINE = re.compile(r'^\s*case \.(\w+): return "([^"]*)"\s*$', re.MULTILINE)

# Keys the phone table does not have, with their English.
WATCH_ONLY = {
    "openApp": "Open BeyondRep",
    "train": "Train",
    "fraction": "%1$s/%2$s",
    "inlineKcal": "%1$s kcal",
    "recoveredOf": "%1$s of %2$s recovered",
    "labelNotAvailable": "%1$s not available",
    "sleepScoreLine": "Sleep score %1$s",
    "heartNow": "%1$s bpm at %2$s",
    "labelHeartNow": "Heart rate",
    "exerciseOne": "1 exercise",
    "exerciseMany": "%1$s exercises",
    "setOne": "1 set",
    "setMany": "%1$s sets",
    "countPair": "%1$s, %2$s",
}


def english(path):
    pairs = CASE_LINE.findall(path.read_text(encoding="utf-8"))
    table = dict(pairs)
    assert len(table) == len(pairs), f"duplicate key in {path}"
    return table


def watch_english():
    return english(WATCH_CORE / "WatchWidgetStrings.swift")


def watch_text_cases():
    """`case name` lines of `enum WatchWidgetText` (one per line)."""
    src = (WATCH_CORE / "WatchWidgetStrings.swift").read_text(encoding="utf-8")
    body = src[src.index("enum WatchWidgetText") :]
    body = body[: body.index("}")]
    return re.findall(r"^\s*case (\w+)\s*$", body, re.MULTILINE)


def kotlin_english():
    """`WatchWidgetText.NAME -> "english"` lines of the Wear table, with Kotlin's `\\$` unescaped."""
    pairs = KOTLIN_LINE.findall((WEAR_CORE / "WatchWidgetStrings.kt").read_text(encoding="utf-8"))
    table = {name: text.replace("\\$", "$") for name, text in pairs}
    assert len(table) == len(pairs), "duplicate key in WatchWidgetStrings.kt"
    return table


def upper_snake(name):
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).upper()


class WatchWidgetStringsTest(unittest.TestCase):
    def test_every_text_case_has_one_english_entry(self):
        self.assertEqual(sorted(watch_text_cases()), sorted(watch_english()))

    def test_shared_keys_equal_the_phone_english(self):
        phone = english(PHONE_STRINGS)
        for key, text in watch_english().items():
            if key in phone:
                with self.subTest(key=key):
                    self.assertEqual(text, phone[key])

    def test_watch_only_keys_are_listed(self):
        phone = english(PHONE_STRINGS)
        only = {k: v for k, v in watch_english().items() if k not in phone}
        self.assertEqual(only, WATCH_ONLY)

    def test_forbidden_wording(self):
        for key, text in watch_english().items():
            for pattern in FORBIDDEN:
                with self.subTest(key=key):
                    self.assertIsNone(pattern.search(text))

    def test_links_match_reference(self):
        src = (WATCH_CORE / "WatchLink.swift").read_text(encoding="utf-8")
        body = src[src.index("enum WatchLink") :]
        body = body[: body.index("}")]
        names = re.findall(r"\bcase\s+([\w, ]+)", body)
        cases = [n.strip() for line in names for n in line.split(",") if n.strip()]
        self.assertEqual(tuple(cases), ALLOWED_LINKS)

    def test_kotlin_table_equals_swift(self):
        swift = {upper_snake(k): v for k, v in watch_english().items()}
        self.assertEqual(kotlin_english(), swift)

    def test_kotlin_enum_lists_every_key_once(self):
        src = (WEAR_CORE / "WatchWidgetStrings.kt").read_text(encoding="utf-8")
        body = src[src.index("enum class WatchWidgetText") :]
        body = body[body.index("{") + 1 : body.index("}")]
        names = [n.strip() for n in body.replace(";", ",").split(",") if n.strip()]
        self.assertEqual(sorted(names), sorted(kotlin_english()))

    def test_kotlin_forbidden_wording(self):
        for key, text in kotlin_english().items():
            for pattern in FORBIDDEN:
                with self.subTest(key=key):
                    self.assertIsNone(pattern.search(text))

    def test_kotlin_links_match_reference(self):
        src = (WEAR_CORE / "WatchLink.kt").read_text(encoding="utf-8")
        body = src[src.index("enum class WatchLink") :]
        body = body[: body.index(";")]
        self.assertEqual(tuple(re.findall(r'\b[A-Z]+\("(\w+)"\)', body)), ALLOWED_LINKS)
        self.assertIn('const val ROUTE_EXTRA = "in.beyondrep.wear.ROUTE"', src)


if __name__ == "__main__":
    unittest.main()
