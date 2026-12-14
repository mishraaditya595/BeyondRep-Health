"""Program backup v2 fixtures and v1 conversion cases (ADR-0019); run from the repository root.

A deliberately small mirror of the shape rules. The server
(`northstar_private.validate_program_v2` and `program_v1_to_v2`) is the authority;
`supabase/tests/program_routine_v2.test.sql` repeats the conversion cases.
"""

import json
import re
import unittest
from pathlib import Path

try:  # run as `unittest tool.test_...` from the root or by discovery in tool/
    from tool.test_program_backup_contract import WORKOUT, program_errors
except ImportError:
    from test_program_backup_contract import WORKOUT, program_errors

ROOT = Path(__file__).resolve().parents[1]
V2 = ROOT / "contracts" / "program_backup" / "v2"
FIXTURES = V2 / "fixtures"
CONVERSION = V2 / "conversion"
LOWER_UUID = re.compile(r"^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$")

PROGRAM_V2 = {"schema_version", "program_id", "name", "description", "source_id",
              "source_release", "order", "workouts"}


def program_v2_errors(doc):
    """Return a list of rule violations (empty means valid v2)."""
    if not isinstance(doc, dict) or set(doc) != PROGRAM_V2:
        return ["program keys"]
    errors = []
    if type(doc["schema_version"]) is not int or doc["schema_version"] != 2:
        errors.append("schema_version")
    # The workouts, text and size rules are v1's, shared with the server's
    # validate_program_workouts. Reuse the v1 mirror on a v1-shaped stand-in.
    standin = {k: doc[k] for k in ("program_id", "name", "description", "source_id",
                                   "source_release", "workouts")}
    standin.update(schema_version=1, first_day_weekday=1,
                   days=[{"day_index": i, "workout_id": None} for i in range(7)])
    errors += program_errors(standin)
    workouts = doc["workouts"]
    order = doc["order"]
    if not (isinstance(order, list) and len(order) <= 30
            and all(isinstance(i, str) and LOWER_UUID.match(i) for i in order)):
        return errors + ["order"]
    if len(set(order)) != len(order):
        errors.append("order duplicate")
    if not isinstance(workouts, list) or not all(
            isinstance(w, dict) and set(w) == WORKOUT for w in workouts):
        return errors
    ids = [w["workout_id"].lower() for w in workouts if isinstance(w["workout_id"], str)]
    if set(order) - set(ids):
        errors.append("order refers to an unknown workout")
    if set(ids) - set(order):
        errors.append("workout missing from order")
    return errors


def convert_v1_to_v2(doc):
    """The conversion rule; assumes a valid v1 document."""
    used = [d["workout_id"].lower() for d in sorted(doc["days"], key=lambda d: d["day_index"])
            if d["workout_id"] is not None]
    order = []
    for wid in used + [w["workout_id"].lower() for w in doc["workouts"]]:
        if wid not in order:
            order.append(wid)
    out = {k: v for k, v in doc.items() if k not in ("first_day_weekday", "days")}
    out["schema_version"] = 2
    out["order"] = order
    return {k: out[k] for k in ("schema_version", "program_id", "name", "description",
                                "source_id", "source_release", "order", "workouts")}


def _load(path):
    return json.loads(path.read_text(encoding="utf-8"))


class ProgramBackupV2Test(unittest.TestCase):
    def test_valid_fixtures(self):
        files = sorted((FIXTURES / "valid").glob("*.json"))
        self.assertGreaterEqual(len(files), 4)
        # valid_server_only/: valid for the server and this mirror, not yet for
        # the phone decoder (the phone data-layer PR moves them into valid/).
        files += sorted((FIXTURES / "valid_server_only").glob("*.json"))
        for path in files:
            with self.subTest(file=path.name):
                doc = _load(path)
                self.assertEqual(program_v2_errors(doc), [])
                self.assertLessEqual(len(json.dumps(doc).encode("utf-8")), 524288)

    def test_invalid_fixtures(self):
        files = sorted((FIXTURES / "invalid").glob("*.json"))
        self.assertGreaterEqual(len(files), 14)
        for path in files:
            with self.subTest(file=path.name):
                self.assertTrue(program_v2_errors(_load(path)), path.name)

    def test_input_modes(self):
        # The four loggable modes are accepted; anything else is not.
        doc = _load(FIXTURES / "valid_server_only" / "carry_and_sled_rows.json")
        modes = [r["exercise"]["input_mode"] for r in doc["workouts"][0]["exercises"]]
        self.assertEqual(modes, ["duration_load", "distance_load"])
        for mode in ("reps_load", "duration", "duration_load", "distance_load",
                     "timed", "reps", "Distance_Load", "", None):
            with self.subTest(mode=mode):
                changed = json.loads(json.dumps(doc))
                changed["workouts"][0]["exercises"][1]["exercise"]["input_mode"] = mode
                errors = program_v2_errors(changed)
                if mode in ("reps_load", "duration", "duration_load", "distance_load"):
                    self.assertEqual(errors, [])
                else:
                    self.assertEqual(errors, ["exercise values"])

    def test_conversion_cases(self):
        files = sorted(CONVERSION.glob("*.json"))
        self.assertGreaterEqual(len(files), 7)
        for path in files:
            with self.subTest(file=path.name):
                case = _load(path)
                self.assertEqual(set(case), {"v1", "v2"})
                self.assertEqual(program_errors(case["v1"]), [])
                self.assertEqual(program_v2_errors(case["v2"]), [])
                self.assertEqual(convert_v1_to_v2(case["v1"]), case["v2"])

    def test_conversion_growth_is_bounded(self):
        # Conversion drops `days` and `first_day_weekday` but appends one 38-character
        # id per unused workout (at most 30), so a payload can grow by at most
        # 30 * 38 bytes. Sizes use PostgreSQL's jsonb text form, as the server's cap does.
        separators = (", ", ": ")
        grew = []
        for path in sorted(CONVERSION.glob("*.json")):
            with self.subTest(file=path.name):
                case = _load(path)
                before = len(json.dumps(case["v1"], separators=separators).encode("utf-8"))
                after = len(json.dumps(case["v2"], separators=separators).encode("utf-8"))
                self.assertLessEqual(after - before, 30 * 38)
                if after > before:
                    grew.append(path.name)
        self.assertEqual(grew, ["many_unused_grows.json"])

    def test_fixtures_are_synthetic(self):
        for path in V2.rglob("*.json"):
            text = path.read_text(encoding="utf-8")
            self.assertNotIn("@", text, path.name)
            self.assertNotRegex(text, r"supabase\.co", path.name)
            for match in re.findall(r'"[0-9a-f]{8}-[0-9a-f-]{27}"', text):
                self.assertTrue(match.startswith('"00000000-0000-4000-8000-'), path.name)


if __name__ == "__main__":
    unittest.main()
