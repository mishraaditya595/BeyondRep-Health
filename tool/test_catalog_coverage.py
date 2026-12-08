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
    r"with chains",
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


def normalize(text):
    """Lower case, hyphens as spaces, one and single treated alike."""
    text = text.casefold().replace("-", " ")
    text = re.sub(r"\bsingle (arm|leg)\b", r"one \1", text)
    return re.sub(r"\s+", " ", text)


class CoverageMapTest(unittest.TestCase):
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
            target = by_id[row["target"]]
            others = [
                a for a in target["aliases"] if a.casefold() != row["alias"].casefold()
            ]
            text = normalize(" | ".join([target["name"], *others]))
            for qualifier in qualifiers:
                with self.subTest(row["source"], qualifier=qualifier):
                    self.assertIn(qualifier, text)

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
