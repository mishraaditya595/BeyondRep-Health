"""Tests for scripts/exercise_images_build.py (exercise drawings pipeline)."""
import io
import json
import sys
import unittest
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import exercise_images_build as eib  # noqa: E402

TWO = ["0.jpg", "1.jpg"]
FEDB = [
    {"id": "Pullups", "name": "Pullups", "images": TWO},
    {"id": "Wide-Grip_Pullup", "name": "Wide-Grip Pullup", "images": TWO},
    {"id": "Face_Pull", "name": "Face Pull", "images": TWO},
    {"id": "Stretch_X", "name": "Stretch X", "images": TWO},
    {"id": "Halo", "name": "Halo", "images": []},
    {"id": "Wide-Grip_Lat_Pulldown", "name": "Wide-Grip Lat Pulldown", "images": TWO},
    {"id": "Full_Lat_Pulldown", "name": "Full Lat Pulldown", "images": TWO},
]


def row(source, outcome, target):
    return {"source": source, "outcome": outcome, "target": target}


class MappingTest(unittest.TestCase):
    def test_covered_beats_alias_and_unknown_or_skipped_are_dropped(self):
        coverage = [
            row("Wide-Grip Pullup", "alias", "builtin.v1.pull-up"),
            row("Pullups", "covered", "builtin.v1.pull-up"),
            row("Face Pull", "new", "builtin.v1.face-pull"),
            row("Stretch X", "stage2", None),
            row("Pullups", "covered", "builtin.v1.gone"),
        ]
        ids = {"builtin.v1.pull-up", "builtin.v1.face-pull"}
        self.assertEqual(
            eib.build_mapping(coverage, FEDB, ids),
            {"builtin.v1.pull-up": "Pullups", "builtin.v1.face-pull": "Face_Pull"},
        )

    def test_owner_chosen_drawing_beats_the_coverage_match(self):
        coverage = [row("Full Lat Pulldown", "covered", "builtin.v1.lat-pulldown")]
        self.assertEqual(
            eib.build_mapping(coverage, FEDB, {"builtin.v1.lat-pulldown"}),
            {"builtin.v1.lat-pulldown": "Wide-Grip_Lat_Pulldown"},
        )

    def test_alias_only_target_is_mapped(self):
        coverage = [row("Wide-Grip Pullup", "alias", "builtin.v1.pull-up")]
        self.assertEqual(
            eib.build_mapping(coverage, FEDB, {"builtin.v1.pull-up"}),
            {"builtin.v1.pull-up": "Wide-Grip_Pullup"},
        )


class ReleaseEightDrawingsTest(unittest.TestCase):
    def test_atlas_stone_load_shows_a_stone_not_the_trainer(self):
        self.assertEqual(eib.OVERRIDES["builtin.v1.atlas-stone-load"], "Atlas_Stones")

    def test_crucifix_hold_drawing_shows_clubs_not_dumbbells(self):
        self.assertIn("builtin.v1.dumbbell-crucifix-hold", eib.NO_DRAWING)


class ReleaseNineDrawingsTest(unittest.TestCase):
    def test_zercher_carry_does_not_show_conans_wheel(self):
        self.assertIn("builtin.v1.barbell-zercher-carry", eib.NO_DRAWING)

    def test_sandbag_bear_hug_carry_reuses_the_sandbag_load_drawing(self):
        # One drawing may serve two exercises: frames are stored per exercise.
        self.assertEqual(eib.OVERRIDES["builtin.v1.sandbag-bear-hug-carry"], "Sandbag_Load")

    def test_owner_chosen_drawing_may_reuse_another_exercises_drawing(self):
        coverage = [row("Sandbag Load", "new", "builtin.v1.sandbag-load")]
        ids = {"builtin.v1.sandbag-load", "builtin.v1.sandbag-bear-hug-carry"}
        fedb = FEDB + [{"id": "Sandbag_Load", "name": "Sandbag Load", "images": TWO}]
        self.assertEqual(
            eib.build_mapping(coverage, fedb, ids),
            {
                "builtin.v1.sandbag-bear-hug-carry": "Sandbag_Load",
                "builtin.v1.sandbag-load": "Sandbag_Load",
            },
        )


class NoDrawingsTest(unittest.TestCase):
    def test_exercise_whose_drawing_misleads_is_not_mapped(self):
        coverage = [row("Face Pull", "new", "builtin.v1.reverse-lunge")]
        self.assertIn("builtin.v1.reverse-lunge", eib.NO_DRAWING)
        self.assertEqual(
            eib.build_mapping(coverage, FEDB, {"builtin.v1.reverse-lunge"}), {}
        )

    def test_dataset_entry_without_drawings_is_not_mapped(self):
        coverage = [row("Halo", "covered", "builtin.v1.halo")]
        self.assertEqual(eib.build_mapping(coverage, FEDB, {"builtin.v1.halo"}), {})


class EncodeTest(unittest.TestCase):
    def test_frame_is_small_webp(self):
        src = io.BytesIO()
        Image.effect_noise((850, 567), 40).convert("RGB").save(src, "JPEG")
        out = eib.encode_frame(src.getvalue())
        image = Image.open(io.BytesIO(out))
        self.assertEqual(image.format, "WEBP")
        self.assertLessEqual(max(image.size), 360)
        self.assertLessEqual(len(out), 40 * 1024)


class UploadHeadersTest(unittest.TestCase):
    def test_frames_are_immutable_but_the_index_is_not(self):
        frame = eib.upload_headers("t", "image/webp")
        index = eib.upload_headers("t", "application/json")
        self.assertIn("immutable", frame["Cache-Control"])
        self.assertNotIn("immutable", index["Cache-Control"])
        self.assertEqual(index["Cache-Control"], "public, max-age=300")


class IndexTest(unittest.TestCase):
    def test_index_shape(self):
        self.assertEqual(
            eib.build_index({"builtin.v1.a": "A", "builtin.v1.b": "B"}),
            {"version": 1, "frames": {"builtin.v1.a": 2, "builtin.v1.b": 2}},
        )


class CommittedMappingTest(unittest.TestCase):
    def test_committed_mapping_matches_coverage(self):
        coverage = json.loads(
            (ROOT / "catalog/coverage/free-exercise-db.json").read_text("utf-8")
        )
        expected = {
            r["target"]
            for r in coverage
            if r["outcome"] in ("covered", "alias", "new") and r["target"]
        }
        # Exercises with no drawings upstream stay on the fallback.
        expected -= {
            "builtin.v1.kb-halo",
            "builtin.v1.kb-overhead-triceps-extension",
            "builtin.v1.kettlebell-halo-overhead-extension",
            # Release 8: Burpees, Jumping Jacks and Shadow Boxing have none.
            "builtin.v1.burpee",
            "builtin.v1.jumping-jack",
            "builtin.v1.shadow-boxing",
        }
        # Five whose matched drawing shows a different movement (owner review).
        expected -= {
            "builtin.v1.band-hip-adduction",
            "builtin.v1.spiderman-lunge",
            "builtin.v1.couch-stretch",
            "builtin.v1.foam-roller-biceps",
            "builtin.v1.reverse-lunge",
        }
        # Release 8: the crucifix drawing holds clubs, not dumbbells.
        expected -= {"builtin.v1.dumbbell-crucifix-hold"}
        # Release 9: the Conan's wheel drawing shows a pivot arm, not a barbell.
        expected -= {"builtin.v1.barbell-zercher-carry"}
        # Owner-chosen drawings for exercises with no source row of their own.
        expected |= {"builtin.v1.sandbag-bear-hug-carry"}
        mapping = json.loads((ROOT / "catalog/images/mapping.json").read_text("utf-8"))
        self.assertEqual(set(mapping), expected)
        self.assertTrue(all(v and "/" not in v for v in mapping.values()))


if __name__ == "__main__":
    unittest.main()
