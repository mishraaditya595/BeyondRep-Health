"""Widget snapshot contract checks (phone -> home screen widgets); run from repository root.

Dependencies: python3 -m pip install -r tool/requirements-ci.txt
"""

import copy
import json
import unittest
from datetime import date, datetime, timedelta
from pathlib import Path

from jsonschema import Draft202012Validator

try:
    from contract_validation import ContractValidator, format_checker
except ImportError:  # run as `python3 -m unittest tool.<module>` from the root
    from tool.contract_validation import ContractValidator, format_checker

ROOT = Path(__file__).resolve().parents[1]
WIDGET = ROOT / "contracts" / "widget_snapshot" / "v1"
MAX_BYTES = 8192

# Invalid fixture stem -> (jsonschema keyword, error path) it must produce.
SCHEMA_RULES = {
    "schema_version_2": ("const", "schema_version"),
    "unknown_top_key": ("additionalProperties", ""),
    "unknown_health_key": ("additionalProperties", "health"),
    "energy_score_101": ("oneOf", "health/energy"),
    "steps_negative": ("minimum", "health/activity/steps"),
    "recovery_nine_groups": ("maxItems", "training/recovery"),
    "day_counts_six": ("minItems", "training/week/day_counts"),
    "health_without_connection": ("required", "health"),
    "account_key_short": ("pattern", "account_key"),
    "null_value": ("type", "training/week/volume"),
    "over_byte_cap": ("maxLength", "training/latest_workout/title"),
}
CROSS_RULES = {
    "expires_before_generated": "expires_at_utc not after generated_at_utc",
    "over_byte_cap": "over byte cap",
}


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def _parse_utc(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def cross_field_errors(snapshot):
    """Rules JSON Schema cannot express (see README)."""
    errors = []
    size = len(
        json.dumps(snapshot, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    )
    if size > MAX_BYTES:
        errors.append("over byte cap")
    try:
        if _parse_utc(snapshot["expires_at_utc"]) <= _parse_utc(
            snapshot["generated_at_utc"]
        ):
            errors.append("expires_at_utc not after generated_at_utc")
        week = snapshot["training"]["week"]
        start = date.fromisoformat(week["week_start_local_date"])
        local = date.fromisoformat(snapshot["local_date"])
        if start.weekday() != 6:
            errors.append("week does not start on Sunday")
        if not start <= local < start + timedelta(days=7):
            errors.append("local_date outside the week")
        nxt = snapshot["training"].get("next_workout")
        if nxt and nxt["position"] > nxt["round_length"]:
            errors.append("position beyond round_length")
    except (KeyError, TypeError, ValueError):
        errors.append("unreadable cross-field input")
    return errors


def walk(value):
    yield value
    if isinstance(value, dict):
        for v in value.values():
            yield from walk(v)
    elif isinstance(value, list):
        for v in value:
            yield from walk(v)


class WidgetSnapshotContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        schema = load(WIDGET / "snapshot.schema.json")
        Draft202012Validator.check_schema(schema)
        cls.validator = ContractValidator(schema, format_checker=format_checker())

    def schema_errors(self, snapshot):
        return list(self.validator.iter_errors(snapshot))

    def test_valid_fixtures_pass(self):
        fixtures = sorted((WIDGET / "fixtures/valid").glob("*.json"))
        self.assertEqual(
            {p.stem for p in fixtures},
            {
                "full",
                "training_only",
                "no_program",
                "watch_session",
                "energy_learning",
                "variants",
            },
        )
        for path in fixtures:
            with self.subTest(file=path.name):
                snapshot = load(path)
                self.assertEqual(self.schema_errors(snapshot), [])
                self.assertEqual(cross_field_errors(snapshot), [])

    def test_valid_fixtures_cover_the_variants(self):
        def fx(name):
            return load(WIDGET / "fixtures/valid" / f"{name}.json")

        self.assertIn("score", fx("full")["health"]["energy"])
        self.assertIn("learning_days_left", fx("energy_learning")["health"]["energy"])
        self.assertEqual(
            fx("watch_session")["training"]["active_session"]["source"], "watch"
        )
        self.assertNotIn("next_workout", fx("no_program")["training"])
        self.assertNotIn("target", fx("no_program")["training"]["week"])
        self.assertNotIn("health", fx("training_only"))
        variants = fx("variants")
        self.assertEqual(variants["units"]["load"], "lb")
        self.assertFalse(variants["locale_hints"]["uses_24h"])
        self.assertTrue(variants["health"]["stale"])
        session = variants["training"]["active_session"]
        self.assertEqual((session["source"], session["paused"]), ("phone", True))
        for key in ("sleep", "heart", "activity"):
            self.assertTrue(variants["health"][key])
        self.assertNotIn("score", variants["health"]["sleep"])
        self.assertNotIn("hrv_ms", variants["health"]["heart"])
        self.assertNotIn("active_kcal", variants["health"]["activity"])

    def test_invalid_fixtures_fail(self):
        fixtures = sorted((WIDGET / "fixtures/invalid").glob("*.json"))
        self.assertEqual(len(fixtures), 12)
        readme = (WIDGET / "README.md").read_text(encoding="utf-8")
        for path in fixtures:
            with self.subTest(file=path.name):
                snapshot = load(path)
                self.assertTrue(
                    self.schema_errors(snapshot) or cross_field_errors(snapshot),
                    "fixture is accepted",
                )
                self.assertIn(path.stem, readme, "README must name the rule it breaks")

    def test_invalid_fixtures_fail_for_their_rule(self):
        stems = {p.stem for p in (WIDGET / "fixtures/invalid").glob("*.json")}
        self.assertEqual(stems, set(SCHEMA_RULES) | set(CROSS_RULES))
        for stem, (keyword, path) in SCHEMA_RULES.items():
            with self.subTest(file=stem):
                snapshot = load(WIDGET / "fixtures/invalid" / f"{stem}.json")
                found = [
                    (e.validator, "/".join(str(x) for x in e.path))
                    for e in self.schema_errors(snapshot)
                ]
                self.assertIn((keyword, path), found)
        for stem, message in CROSS_RULES.items():
            with self.subTest(file=stem):
                snapshot = load(WIDGET / "fixtures/invalid" / f"{stem}.json")
                self.assertIn(message, cross_field_errors(snapshot))

    def test_cross_field_rules(self):
        base = load(WIDGET / "fixtures/valid/full.json")
        monday = copy.deepcopy(base)
        monday["training"]["week"]["week_start_local_date"] = "2026-11-30"
        self.assertIn("week does not start on Sunday", cross_field_errors(monday))
        saturday = copy.deepcopy(base)
        saturday["local_date"] = "2026-12-05"
        self.assertEqual(cross_field_errors(saturday), [])
        next_week = copy.deepcopy(base)
        next_week["local_date"] = "2026-12-06"
        self.assertIn("local_date outside the week", cross_field_errors(next_week))
        beyond = copy.deepcopy(base)
        beyond["training"]["next_workout"]["position"] = 5
        self.assertIn("position beyond round_length", cross_field_errors(beyond))

    def test_fixtures_are_synthetic(self):
        for path in sorted((WIDGET / "fixtures").rglob("*.json")):
            with self.subTest(file=path.name):
                text = path.read_text(encoding="utf-8")
                self.assertNotIn("@", text)
                key = json.loads(text).get("account_key")
                if key is not None and path.parent.name == "valid":
                    self.assertRegex(key, r"^(.)\1{63}$")

    def test_no_null_values(self):
        for path in sorted((WIDGET / "fixtures/valid").glob("*.json")):
            with self.subTest(file=path.name):
                for node in walk(load(path)):
                    self.assertIsNotNone(node)


if __name__ == "__main__":
    unittest.main()
