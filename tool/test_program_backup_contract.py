"""Program backup v1 fixtures (ADR-0017); run from the repository root.

A deliberately small mirror of the shape rules. The server
(`northstar_private.validate_program_v1`) is the authority and the Dart codec
runs the same fixtures in `apps/mobile/test/programs/program_payload_test.dart`.
"""

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "contracts" / "program_backup" / "v1" / "fixtures"
UUID = re.compile(r"^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$")

PROGRAM = {"schema_version", "program_id", "name", "description", "source_id",
           "source_release", "first_day_weekday", "days", "workouts"}
DAY = {"day_index", "workout_id"}
WORKOUT = {"workout_id", "name", "description", "exercises"}
ROW = {"row_id", "position", "target_sets", "target_reps_min", "target_reps_max",
       "target_duration_seconds", "rest_seconds", "notes", "exercise"}
EXERCISE = {"exercise_id", "name", "muscle_group", "equipment", "movement_category",
            "input_mode", "primary_muscles", "secondary_muscles", "is_built_in"}
# The four loggable exercise modes (validate_program_workouts, shared by v1 and v2).
INPUT_MODES = ("reps_load", "duration", "duration_load", "distance_load")


def _int(v, lo, hi):
    return type(v) is int and lo <= v <= hi


def _text(v, lo, hi):
    return isinstance(v, str) and lo <= len(v) <= hi


def _opt(v, lo, hi):
    return v is None or _int(v, lo, hi)


def program_errors(doc):
    """Return a list of rule violations (empty means valid)."""
    if not isinstance(doc, dict) or set(doc) != PROGRAM:
        return ["program keys"]
    errors = []
    if doc["schema_version"] != 1 or type(doc["schema_version"]) is not int:
        errors.append("schema_version")
    if not (isinstance(doc["program_id"], str) and UUID.match(doc["program_id"])):
        errors.append("program_id")
    if not _text(doc["name"], 1, 100):
        errors.append("name")
    if not _text(doc["description"], 0, 1000):
        errors.append("description")
    if not _text(doc["source_id"], 1, 100):
        errors.append("source_id")
    if not _int(doc["source_release"], 0, 100000):
        errors.append("source_release")
    if not _int(doc["first_day_weekday"], 1, 7):
        errors.append("first_day_weekday")
    workouts = doc["workouts"]
    if not (isinstance(workouts, list) and 0 <= len(workouts) <= 30):
        return errors + ["workouts length"]
    ids, rows = set(), set()
    for w in workouts:
        if not isinstance(w, dict) or set(w) != WORKOUT:
            return errors + ["workout keys"]
        if not (isinstance(w["workout_id"], str) and UUID.match(w["workout_id"])):
            errors.append("workout_id")
        elif w["workout_id"].lower() in ids:
            errors.append("duplicate workout")
        else:
            ids.add(w["workout_id"].lower())
        if not _text(w["name"], 1, 100) or not _text(w["description"], 0, 1000):
            errors.append("workout text")
        exercises = w["exercises"]
        if not (isinstance(exercises, list) and 1 <= len(exercises) <= 100):
            return errors + ["exercises length"]
        for r in exercises:
            if not isinstance(r, dict) or set(r) != ROW:
                return errors + ["row keys"]
            if not (isinstance(r["row_id"], str) and UUID.match(r["row_id"])) \
                    or r["row_id"].lower() in rows:
                errors.append("row_id")
            else:
                rows.add(r["row_id"].lower())
            if not _int(r["position"], 0, 10000) or not _int(r["target_sets"], 1, 30):
                errors.append("position or sets")
            lo, hi = r["target_reps_min"], r["target_reps_max"]
            dur = r["target_duration_seconds"]
            if not (_opt(lo, 1, 1000) and _opt(hi, 1, 1000) and _opt(dur, 1, 3600)
                    and _opt(r["rest_seconds"], 0, 3600)):
                errors.append("prescription")
            elif lo is not None and hi is not None and hi < lo:
                errors.append("reps range")
            elif dur is not None and (lo is not None or hi is not None):
                errors.append("reps with duration")
            if not _text(r["notes"], 0, 1000):
                errors.append("notes")
            x = r["exercise"]
            if not isinstance(x, dict) or set(x) != EXERCISE:
                return errors + ["exercise keys"]
            if not (_text(x["exercise_id"], 1, 128) and _text(x["name"], 1, 100)
                    and _text(x["muscle_group"], 0, 64) and _text(x["equipment"], 0, 64)
                    and _text(x["movement_category"], 0, 64)
                    and x["input_mode"] in INPUT_MODES
                    and isinstance(x["is_built_in"], bool)):
                errors.append("exercise values")
            for key in ("primary_muscles", "secondary_muscles"):
                m = x[key]
                if not (isinstance(m, list) and len(m) <= 12
                        and all(_text(i, 0, 64) for i in m)):
                    errors.append(key)
    days = doc["days"]
    if not (isinstance(days, list) and len(days) == 7):
        return errors + ["days length"]
    seen = set()
    for d in days:
        if not isinstance(d, dict) or set(d) != DAY:
            return errors + ["day keys"]
        if not _int(d["day_index"], 0, 6) or d["day_index"] in seen:
            errors.append("day_index")
        else:
            seen.add(d["day_index"])
        wid = d["workout_id"]
        if wid is not None and not (isinstance(wid, str) and wid.lower() in ids):
            errors.append("day workout")
    return errors


class ProgramBackupFixturesTest(unittest.TestCase):
    def test_valid_fixtures(self):
        files = sorted((FIXTURES / "valid").glob("*.json"))
        self.assertGreaterEqual(len(files), 3)
        for path in files:
            with self.subTest(file=path.name):
                doc = json.loads(path.read_text(encoding="utf-8"))
                self.assertEqual(program_errors(doc), [])
                self.assertLess(len(json.dumps(doc).encode("utf-8")), 524288)

    def test_invalid_fixtures(self):
        files = sorted((FIXTURES / "invalid").glob("*.json"))
        self.assertGreaterEqual(len(files), 8)
        for path in files:
            with self.subTest(file=path.name):
                doc = json.loads(path.read_text(encoding="utf-8"))
                self.assertTrue(program_errors(doc), path.name)

    def test_input_modes(self):
        # The server's shared workouts rules take the four loggable modes in v1 too.
        doc = json.loads((FIXTURES / "valid" / "minimal.json").read_text(encoding="utf-8"))
        for mode in ("reps_load", "duration", "duration_load", "distance_load", "timed", "reps"):
            with self.subTest(mode=mode):
                changed = json.loads(json.dumps(doc))
                row = changed["workouts"][0]["exercises"][0]
                row["exercise"]["input_mode"] = mode
                errors = program_errors(changed)
                self.assertEqual(errors, [] if mode in INPUT_MODES else ["exercise values"])
        self.assertEqual(INPUT_MODES, ("reps_load", "duration", "duration_load", "distance_load"))

    def test_fixtures_are_synthetic(self):
        for path in FIXTURES.rglob("*.json"):
            text = path.read_text(encoding="utf-8")
            self.assertNotIn("@", text, path.name)
            self.assertNotRegex(text, r"supabase\.co", path.name)


if __name__ == "__main__":
    unittest.main()
