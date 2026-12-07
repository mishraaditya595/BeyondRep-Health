"""Tests for the Daylight route map style generator and committed assets."""
import json
import re
import sys
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "scripts"))

import map_styles  # noqa: E402

ASSETS = REPO / "apps" / "mobile" / "assets" / "map"
NAMES = ("route_light", "route_dark")


def load(name):
    return json.loads((ASSETS / f"{name}.json").read_text(encoding="utf-8"))


def layer(style, layer_id):
    return next(item for item in style["layers"] if item["id"] == layer_id)


class MapStylesTest(unittest.TestCase):
    def test_committed_styles_match_generator(self):
        built = map_styles.build_styles()
        for name in NAMES:
            with self.subTest(name=name):
                self.assertEqual(built[name], load(name))

    def test_placeholders_only(self):
        for name in NAMES:
            with self.subTest(name=name):
                text = (ASSETS / f"{name}.json").read_text(encoding="utf-8")
                self.assertNotIn("http", text)
                style = json.loads(text)
                self.assertNotIn("sprite", style)
                self.assertEqual(style["glyphs"], "{{GLYPHS_URL}}")
                self.assertEqual(
                    style["sources"],
                    {"openmaptiles": {"type": "vector", "url": "{{TILEJSON_URL}}"}},
                )
                self.assertEqual(set(re.findall(r"\{\{\w+\}\}", text)),
                                 {"{{TILEJSON_URL}}", "{{GLYPHS_URL}}"})

    def test_fonts(self):
        allowed = {"Noto Sans Regular", "Noto Sans Bold"}
        for name in NAMES:
            with self.subTest(name=name):
                for item in load(name)["layers"]:
                    fonts = item.get("layout", {}).get("text-font")
                    if fonts is not None:
                        self.assertTrue(set(fonts) <= allowed, item["id"])

    def test_layers(self):
        for name in NAMES:
            with self.subTest(name=name):
                layers = load(name)["layers"]
                ids = [item["id"] for item in layers]
                self.assertEqual(len(ids), len(set(ids)))
                for item in layers:
                    if item.get("source-layer") == "poi":
                        self.assertEqual(item["id"], "park-label")
                    if item.get("source-layer") == "place":
                        self.assertFalse(
                            {"city", "town", "country", "state"}
                            & set(json.dumps(item.get("filter", [])).split('"')),
                            item["id"],
                        )

    def test_labels_and_buildings_start_at_zoom_13(self):
        built = map_styles.build_styles()
        for name in NAMES:
            with self.subTest(name=name):
                style = built[name]
                building = layer(style, "building")
                self.assertEqual(building["minzoom"], 13)
                self.assertEqual(
                    building["paint"]["fill-opacity"],
                    ["interpolate", ["linear"], ["zoom"], 13, 0, 14, 1],
                )
                for layer_id in ("road-label", "water-label", "park-label"):
                    self.assertEqual(layer(style, layer_id)["minzoom"], 13, layer_id)

    def test_palette(self):
        expected = {
            "route_light": ("#F5F4F0", "#A8D4F2", "#D9ECCB"),
            "route_dark": ("#171513", "#0D2438", "#132419"),
        }
        for name, (land, water, park) in expected.items():
            with self.subTest(name=name):
                style = load(name)
                self.assertEqual(layer(style, "bg")["paint"]["background-color"], land)
                self.assertEqual(layer(style, "water")["paint"]["fill-color"], water)
                self.assertEqual(layer(style, "park")["paint"]["fill-color"], park)
                self.assertEqual(style["name"], {
                    "route_light": "BeyondRep route light",
                    "route_dark": "BeyondRep route dark",
                }[name])


if __name__ == "__main__":
    unittest.main()
