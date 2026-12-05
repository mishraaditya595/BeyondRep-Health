"""The Swift widget links must equal the Kotlin ones (and so the Dart widgetRouteFor list)."""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
KOTLIN = ROOT / "apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/widgets/Links.kt"
SWIFT = ROOT / "apps/mobile/ios/Packages/BeyondRepWidgetCore/Sources/BeyondRepWidgetCore/Links.swift"


def kotlin_links(text):
    prefix = re.search(r'const val PREFIX = "([^"]+)"', text).group(1)
    static = re.findall(r'fun (\w+)\(\) = "\$\{PREFIX\}([^"]+)"', text)
    nxt = re.search(r'fun next\(\w+: String\) = "\$\{PREFIX\}([^"$]+)\$\w+"', text).group(1)
    all_block = re.search(r"ALL_STATIC: List<String> = listOf\((.*?)\)\n", text, re.S).group(1)
    order = re.findall(r"(\w+)\(\)", all_block)
    return prefix, static, nxt, order


def swift_links(text):
    prefix = re.search(r'static let prefix = "([^"]+)"', text).group(1)
    static = re.findall(r'static func (\w+)\(\) -> String \{ prefix \+ "([^"]+)" \}', text)
    nxt = re.search(r'static func next\(planUuid: String\) -> String \{ prefix \+ "([^"]+)" \+ planUuid \}', text).group(1)
    all_block = re.search(r"static let allStatic: \[String\] = \[(.*?)\]", text, re.S).group(1)
    order = re.findall(r"Links\.(\w+)\(\)", all_block)
    return prefix, static, nxt, order


class SwiftLinksMatchKotlin(unittest.TestCase):
    def test_swift_links_match_kotlin(self):
        k = kotlin_links(KOTLIN.read_text(encoding="utf-8"))
        s = swift_links(SWIFT.read_text(encoding="utf-8"))
        self.assertEqual(k[0], s[0], "prefix")
        self.assertEqual(11, len(k[1]))
        self.assertEqual(k[1], s[1], "static link functions and suffixes")
        self.assertEqual(k[2], s[2], "next link template")
        self.assertEqual(k[3], s[3], "allStatic order")
        self.assertEqual([name for name, _ in k[1]], k[3], "allStatic lists every static link in order")


if __name__ == "__main__":
    unittest.main()
