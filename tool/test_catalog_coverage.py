"""Checks on the Free Exercise DB coverage map (catalogue releases 6 to 9)."""
import json
import re
import unittest
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COVERAGE = ROOT / "catalog/coverage/free-exercise-db.json"
# activity: steady-state cardio, logged as a phone activity, not a set.
# stage3 (rows that waited for distance logging) is gone since release 9.
OUTCOMES = {"covered", "alias", "new", "deferred", "duplicate", "activity"}
CATEGORIES = {
    "strength", "powerlifting", "olympic weightlifting", "plyometrics", "stretching",
    "strongman", "cardio",
}
KEYS = {"source", "category", "outcome", "target", "alias", "note", "borderline"}
NEEDS_NOTE = {"deferred", "duplicate", "activity"}
EXPECTED_COUNTS = {
    "strength": 584,
    "powerlifting": 38,
    "olympic weightlifting": 35,
    "plyometrics": 61,
    "stretching": 123,
    "strongman": 21,
    "cardio": 25,
}
# Self-massage rows that need a stick or a ball rather than a foam roller.
SMR_WITHOUT_FOAM_ROLLER = {"Anterior Tibialis-SMR", "Foot-SMR", "Neck-SMR"}
# Rows that waited for adductors, neck and hip flexors (release 7).
NEW_MUSCLE_ROWS = {
    "Band Hip Adductions": "adductors",
    "Cable Hip Adduction": "adductors",
    "Thigh Adductor": "adductors",
    "Hip Flexion with Band": "hipFlexors",
    "Isometric Neck Exercise - Front And Back": "neck",
    "Isometric Neck Exercise - Sides": "neck",
    "Lying Face Down Plate Neck Resistance": "neck",
    "Lying Face Up Plate Neck Resistance": "neck",
    "Seated Head Harness Neck Resistance": "neck",
}
# Left out on purpose (each row's note says why).
DEFERRED = {
    "Smith Machine Reverse Calf Raises",
    "Carioca Quick Step",
    "Heavy Bag Thrust",
    "Kneeling Arm Drill",
    "Linear 3-Part Start Technique",
    "Linear Acceleration Wall Drill",
    "London Bridges",
    "Moving Claw Series",
    "Single-Cone Sprint Drill",
    "Forward Drag with Press",
    "Power Stairs",
}
# Carries, sleds and rowing that waited for distance logging; release 9
# (schema 3) logs each by distance.
DISTANCE_ROWS = {
    "Backward Drag",
    "Bear Crawl Sled Drags",
    "Conan's Wheel",
    "Farmer's Walk",
    "Prowler Sprint",
    "Rickshaw Carry",
    "Rowing, Stationary",
    "Sled Drag - Harness",
    "Sled Overhead Backward Walk",
    "Sled Push",
    "Yoke Walk",
}
# Timed non-training rows from the strength and plyometrics lists.
MOBILITY_ROWS = {"Balance Board", "Downward Facing Balance", "Isometric Chest Squeezes"}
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


def row_errors(row):
    """Shape rules for one coverage row."""
    errors = []
    if set(row) != KEYS:
        return [f"keys {sorted(row)}"]
    if row["outcome"] not in OUTCOMES:
        errors.append(f"unknown outcome {row['outcome']}")
    if row["category"] not in CATEGORIES:
        errors.append(f"unknown category {row['category']}")
    if not isinstance(row["borderline"], bool):
        errors.append("borderline must be true or false")
    if (row["outcome"] in NEEDS_NOTE or row["borderline"] is True) and not (
        row["note"] or ""
    ).strip():
        errors.append("note required")
    if row["outcome"] == "activity" and row["category"] != "cardio":
        errors.append("only cardio rows are logged as an activity")
    return errors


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
                self.assertEqual(row_errors(row), [])
                self.assertNotIn(row["source"], sources, "duplicate source")
                sources.add(row["source"])

    def test_row_errors_reject_bad_fixtures(self):
        good = {
            "source": "Treadmill", "category": "cardio", "outcome": "activity",
            "target": None, "alias": None, "note": "Log it as a Run activity",
            "borderline": False,
        }
        self.assertEqual(row_errors(good), [])
        for change, text in (
            ({"note": ""}, "note"),
            ({"note": None}, "note"),
            ({"category": "strength"}, "cardio"),
            ({"category": "aerobics"}, "category"),
            ({"outcome": "maybe"}, "outcome"),
            ({"borderline": "no"}, "borderline"),
        ):
            with self.subTest(change=change):
                errors = row_errors({**good, **change})
                self.assertTrue(any(text in e for e in errors), errors)
        extra = {**good, "extra": 1}
        self.assertTrue(row_errors(extra))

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
        self.assertEqual(len(rows), 887)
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

    def test_only_the_listed_rows_are_deferred(self):
        deferred = {r["source"] for r in coverage_rows() if r["outcome"] == "deferred"}
        self.assertEqual(deferred, DEFERRED)

    def test_distance_rows_are_logged_by_distance(self):
        rows = {r["source"]: r for r in coverage_rows()}
        by_id = exercises()
        for source in sorted(DISTANCE_ROWS):
            with self.subTest(source):
                row = rows[source]
                self.assertIn(row["outcome"], ("new", "alias", "covered"))
                self.assertEqual(by_id[row["target"]]["mode"], "distance_load")

    def test_steady_cardio_is_an_activity(self):
        rows = [r for r in coverage_rows() if r["category"] == "cardio"]
        activity = {r["source"] for r in rows if r["outcome"] == "activity"}
        self.assertEqual(len(activity), 19)
        for row in rows:
            if row["outcome"] == "activity":
                with self.subTest(row["source"]):
                    self.assertRegex(row["note"], r"log it as an? [A-Z]")

    def test_strongman_and_conditioning_rows_land_on_their_mode(self):
        by_id = exercises()
        for row in coverage_rows():
            if row["category"] not in ("strongman", "cardio") or row["target"] is None:
                continue
            with self.subTest(row["source"]):
                ex = by_id[row["target"]]
                self.assertNotEqual(ex["category"], "mobility")
                self.assertIn(ex["mode"], ("reps_load", "duration", "duration_load",
                                           "distance_load"))

    def test_new_muscle_rows_train_that_muscle(self):
        rows = {r["source"]: r for r in coverage_rows()}
        by_id = exercises()
        for source, muscle in NEW_MUSCLE_ROWS.items():
            with self.subTest(source):
                row = rows[source]
                self.assertIn(row["outcome"], ("new", "alias"))
                self.assertIn(muscle, by_id[row["target"]]["primaryMuscles"])

    def test_timed_stage_two_rows_are_mobility(self):
        rows = {r["source"]: r for r in coverage_rows()}
        by_id = exercises()
        for source in MOBILITY_ROWS:
            with self.subTest(source):
                self.assertEqual(rows[source]["outcome"], "new")
                self.assertEqual(by_id[rows[source]["target"]]["category"], "mobility")

    def test_stretching_rows_land_on_mobility_unless_borderline(self):
        by_id = exercises()
        for row in coverage_rows():
            if row["category"] != "stretching" or row["target"] is None:
                continue
            with self.subTest(row["source"]):
                if by_id[row["target"]]["category"] != "mobility":
                    self.assertTrue(row["borderline"], "training target must be borderline")
                    self.assertTrue((row["note"] or "").strip(), "note required")

    def test_smr_rows_use_the_foam_roller(self):
        by_id = exercises()
        rows = [
            r for r in coverage_rows()
            if r["category"] == "stretching"
            and ("SMR" in r["source"] or r["source"] == "Adductor")
        ]
        self.assertEqual(len(rows), 14)
        for row in rows:
            with self.subTest(row["source"]):
                ex = by_id[row["target"]]
                if row["source"] in SMR_WITHOUT_FOAM_ROLLER:
                    self.assertNotIn("foam_roller", ex["equipment"])
                    self.assertIn("other", ex["equipment"])
                else:
                    self.assertIn("foam_roller", ex["equipment"])
                self.assertEqual(ex["category"], "mobility")

    def test_plyometrics_are_conditioning_reps(self):
        by_id = exercises()
        for row in coverage_rows():
            if row["outcome"] != "new" or row["category"] != "plyometrics":
                continue
            if row["source"] in MOBILITY_ROWS:
                continue  # a timed non-training move, checked above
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
