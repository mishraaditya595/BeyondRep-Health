"""Checks on the Free Exercise DB coverage map (catalogue release 6)."""
import json
import re
import unittest
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COVERAGE = ROOT / "catalog/coverage/free-exercise-db.json"
OUTCOMES = {"covered", "alias", "new", "stage2", "stage3", "duplicate"}
CATEGORIES = {"strength", "powerlifting", "olympic weightlifting", "plyometrics"}
KEYS = {"source", "category", "outcome", "target", "alias", "note", "borderline"}
NEEDS_NOTE = {"stage2", "stage3", "duplicate"}
EXPECTED_COUNTS = {
    "strength": 584,
    "powerlifting": 38,
    "olympic weightlifting": 35,
    "plyometrics": 61,
}
QUALIFIER = re.compile(
    r"wide[- ]grip|close[- ]grip|reverse[- ]grip|one[- ]arm|single[- ]arm|"
    r"one[- ]leg|single[- ]leg|incline|decline|deficit|from blocks|with bands|"
    r"with chains|neutral|hammer|palms[- ]in|pronated|supinated|smith|"
    r"behind[- ]the[- ]neck|push press",
    re.I,
)
IGNORED_WORDS = {"standing", "seated", "the", "a", "with"}
# Seated and standing versions that are different lifts (soleus versus
# gastrocnemius for calf raises, a seated hinge that cannot use the legs for
# the good morning), so the pairs below are the only allowed collisions.
SEATED_AND_STANDING = {
    frozenset({"builtin.v1.db-calf-raise", "builtin.v1.db-seated-calf-raise"}),
    frozenset({"builtin.v1.barbell-calf-raise", "builtin.v1.barbell-seated-calf-raise"}),
    frozenset({"builtin.v1.good-morning", "builtin.v1.barbell-seated-good-morning"}),
}


def coverage_rows():
    return json.loads(COVERAGE.read_text(encoding="utf-8"))


def exercises():
    items = {}
    for path in sorted((ROOT / "catalog/exercises").glob("*.json")):
        for item in json.loads(path.read_text(encoding="utf-8")):
            items[item["id"]] = item
    return items


def legacy_ids():
    path = ROOT / "catalog/exercises/legacy.json"
    return {e["id"] for e in json.loads(path.read_text(encoding="utf-8"))}


EQUIPMENT_LABELS = {
    "barbell": "Barbell", "dumbbell": "Dumbbell", "kettlebell": "Kettlebell",
    "machine": "Machine", "cable": "Cable", "band": "Band",
    "bodyweight": "Bodyweight", "bench": "Bench", "pull_up_bar": "Pull-up bar",
    "ez_bar": "EZ bar", "trap_bar": "Trap bar", "plate": "Plate", "box": "Box",
    "rings": "Rings", "foam_roller": "Foam roller", "other": "Other",
}
MUSCLE_NAMES = {
    "chest": "Chest", "shoulders": "Shoulders", "biceps": "Biceps",
    "forearms": "Forearms", "abs": "Abs", "obliques": "Obliques",
    "quads": "Quads", "calves": "Calves", "traps": "Traps", "lats": "Lats",
    "lowerBack": "Lower back", "triceps": "Triceps", "glutes": "Glutes",
    "hamstrings": "Hamstrings", "adductors": "Adductors", "neck": "Neck",
    "hipFlexors": "Hip flexors",
}
_NON_WORD = re.compile(r"[\W_]+", re.UNICODE)


def compact(text):
    return _NON_WORD.sub("", text.lower())


def matches_exercise_query(ex, query):
    """Port of `matchesExerciseQuery` in exercise_choices.dart: every word of
    the query is contained in the name, an alias, the muscle group, the
    equipment label, a primary or target muscle name or, for non-training
    (mobility) exercises, "Mobility"."""
    words = [compact(w) for w in _NON_WORD.split(query)]
    words = [w for w in words if w]
    if not words:
        return True
    fields = [
        ex["name"],
        *ex["aliases"],
        ex["muscleGroup"],
        ", ".join(EQUIPMENT_LABELS[e] for e in ex["equipment"]),
        *(MUSCLE_NAMES[m] for m in ex["primaryMuscles"]),
        *(MUSCLE_NAMES[m] for m in ex.get("targetMuscles", [])),
        *(["Mobility"] if ex.get("category") == "mobility" else []),
    ]
    fields = [compact(f) for f in fields]
    return all(any(w in f for f in fields) for w in words)


def normalize(text):
    """Lower case, hyphens as spaces, one and single treated alike."""
    text = text.casefold().replace("-", " ")
    text = re.sub(r"\bsingle (arm|leg)\b", r"one \1", text)
    return re.sub(r"\s+", " ", text)


class CoverageMapTest(unittest.TestCase):
    def test_query_port_matches_non_training_rows(self):
        stretch = {
            "name": "Foam roller quads",
            "aliases": [],
            "muscleGroup": "Legs",
            "equipment": ["foam_roller"],
            "primaryMuscles": [],
            "targetMuscles": ["quads"],
            "category": "mobility",
        }
        squat = dict(stretch, name="Squat", equipment=["barbell"],
                     primaryMuscles=["glutes"], category="squat")
        del squat["targetMuscles"]
        self.assertTrue(matches_exercise_query(stretch, "quads"))
        self.assertTrue(matches_exercise_query(stretch, "mobility"))
        self.assertTrue(matches_exercise_query(stretch, "foam roller"))
        self.assertFalse(matches_exercise_query(squat, "mobility"))

    def test_equipment_labels_match_the_app(self):
        dart = (
            ROOT / "apps/mobile/lib/features/catalog/domain/exercise_choices.dart"
        ).read_text(encoding="utf-8")
        start = dart.index("const _equipmentLabels = {")
        body = dart[start : dart.index("};", start)]
        self.assertEqual(
            dict(re.findall(r"'([a-z_]+)': '([^']+)'", body)), EQUIPMENT_LABELS
        )

    def test_coverage_rows_are_well_formed(self):
        rows = coverage_rows()
        sources = set()
        for row in rows:
            with self.subTest(row.get("source")):
                self.assertEqual(set(row), KEYS)
                self.assertIn(row["outcome"], OUTCOMES)
                self.assertIn(row["category"], CATEGORIES)
                self.assertNotIn(row["source"], sources, "duplicate source")
                sources.add(row["source"])
                self.assertIsInstance(row["borderline"], bool)
                if row["outcome"] in NEEDS_NOTE or row["borderline"]:
                    self.assertTrue((row["note"] or "").strip(), "note required")

    def test_coverage_targets_exist_and_carry_aliases(self):
        by_id = exercises()
        legacy = legacy_ids()
        for row in coverage_rows():
            with self.subTest(row["source"]):
                outcome = row["outcome"]
                if outcome in NEEDS_NOTE:
                    self.assertIsNone(row["target"])
                    self.assertIsNone(row["alias"])
                    continue
                self.assertIn(row["target"], by_id, "target missing")
                self.assertEqual(by_id[row["target"]]["status"], "active")
                if outcome == "alias":
                    self.assertNotIn(row["target"], legacy, "alias on legacy")
                    wanted = row["alias"].casefold()
                    have = {a.casefold() for a in by_id[row["target"]]["aliases"]}
                    self.assertIn(wanted, have, "alias not on target")
                else:
                    self.assertIsNone(row["alias"])

    def test_coverage_is_complete(self):
        rows = coverage_rows()
        self.assertEqual(len(rows), 718)
        self.assertEqual(Counter(r["category"] for r in rows), EXPECTED_COUNTS)

    def test_alias_outcomes_do_not_change_grip_or_implement(self):
        by_id = exercises()
        for row in coverage_rows():
            if row["outcome"] != "alias":
                continue
            qualifiers = {normalize(m.group(0)) for m in QUALIFIER.finditer(row["source"])}
            if not qualifiers:
                continue
            text = normalize(by_id[row["target"]]["name"])
            for qualifier in qualifiers:
                with self.subTest(row["source"], qualifier=qualifier):
                    self.assertIn(qualifier, text)

    def test_every_new_and_alias_source_is_findable(self):
        by_id = exercises()
        for row in coverage_rows():
            if row["outcome"] not in ("new", "alias"):
                continue
            with self.subTest(row["source"]):
                self.assertTrue(
                    matches_exercise_query(by_id[row["target"]], row["source"]),
                    f"{row['source']} does not find {row['target']}",
                )

    def test_no_two_exercises_share_a_movement_key(self):
        groups = {}
        for ex_id, ex in exercises().items():
            if ex["status"] != "active":
                continue
            words = [w for w in ex["name"].casefold().split() if w not in IGNORED_WORDS]
            groups.setdefault(tuple(sorted(words)), set()).add(ex_id)
        for key, ids in groups.items():
            with self.subTest(" ".join(key)):
                if len(ids) > 1:
                    self.assertIn(frozenset(ids), SEATED_AND_STANDING, sorted(ids))

    def test_plyometrics_are_conditioning_reps(self):
        by_id = exercises()
        for row in coverage_rows():
            if row["outcome"] != "new" or row["category"] != "plyometrics":
                continue
            with self.subTest(row["source"]):
                ex = by_id[row["target"]]
                self.assertEqual(ex["category"], "conditioning")
                self.assertEqual(ex["mode"], "reps_load")
                implements = {"dumbbell", "kettlebell", "box", "bench", "other"}
                self.assertTrue(
                    "bodyweight" in ex["equipment"] or implements & set(ex["equipment"]),
                    ex["equipment"],
                )


if __name__ == "__main__":
    unittest.main()
