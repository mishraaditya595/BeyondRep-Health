"""Rule-by-rule tests for the catalogue snapshot validator."""
import copy
import unittest

from scripts import catalog_validate
from scripts.catalog_validate import EMPTY_LOCK, validate_snapshot


def valid_snapshot():
    return {
        "schemaVersion": 2,
        "minAppCatalogSchema": 1,
        "release": 1,
        "publishedAt": "2026-11-26T00:00:00Z",
        "provenance": {
            "source": "BeyondRep original",
            "license": "MPL-2.0",
            "attribution": "",
        },
        "exercises": [
            {
                "id": "builtin.v1.squat",
                "name": "Barbell back squat",
                "aliases": [],
                "muscleGroup": "Legs",
                "primaryMuscles": ["quads"],
                "secondaryMuscles": ["glutes"],
                "equipment": ["barbell"],
                "category": "squat",
                "mode": "reps_load",
                "cues": ["Brace before you descend"],
                "status": "active",
            },
            {
                "id": "builtin.v1.plank",
                "name": "Plank",
                "aliases": [],
                "muscleGroup": "Core",
                "primaryMuscles": ["abs"],
                "secondaryMuscles": [],
                "equipment": ["bodyweight"],
                "category": "core",
                "mode": "duration",
                "cues": ["Ribs down"],
                "status": "active",
            },
        ],
        "templates": [
            {
                "id": "tpl.test",
                "name": "Test",
                "description": "A test template.",
                "tags": {
                    "goal": ["strength"],
                    "level": "beginner",
                    "equipment": ["barbell"],
                },
                "estimatedMinutes": 45,
                "standalone": True,
                "exercises": [
                    {
                        "exerciseId": "builtin.v1.squat",
                        "sets": 3,
                        "repsMin": 5,
                        "repsMax": 8,
                        "restSeconds": 120,
                        "note": "",
                    },
                    {
                        "exerciseId": "builtin.v1.plank",
                        "sets": 3,
                        "durationSeconds": 45,
                        "restSeconds": 60,
                    },
                ],
            }
        ],
        "programs": [
            {
                "id": "prog.test",
                "name": "Test program",
                "description": "A test program.",
                "goals": ["strength"],
                "level": "beginner",
                "daysPerWeek": 1,
                "estimatedMinutes": 45,
                "equipment": ["barbell"],
                "workouts": ["tpl.test"],
            }
        ],
    }


def lock_with(**release):
    entry = {
        "release": 1,
        "sha256": "a" * 64,
        "exercises": {},
        "retired": [],
        "templates": [],
        "programs": [],
    }
    entry.update(release)
    return {"releases": [entry]}


def mutated(fn):
    snap = valid_snapshot()
    fn(snap)
    return snap


def has_error(errors, text):
    return any(text in e for e in errors)


def mobility_exercise(**overrides):
    exercise = {
        "id": "builtin.v1.hamstring-stretch",
        "name": "Standing hamstring stretch",
        "aliases": [],
        "muscleGroup": "Legs",
        "primaryMuscles": [],
        "secondaryMuscles": [],
        "targetMuscles": ["hamstrings"],
        "equipment": ["bodyweight"],
        "category": "mobility",
        "mode": "duration",
        "cues": ["Hinge at the hips with a long back"],
        "status": "active",
    }
    exercise.update(overrides)
    return exercise


def with_mobility(**overrides):
    return mutated(lambda s: s["exercises"].append(mobility_exercise(**overrides)))


class ValidatorTest(unittest.TestCase):
    def test_valid_snapshot_has_no_errors(self):
        self.assertEqual(validate_snapshot(valid_snapshot(), EMPTY_LOCK), [])

    def test_schema_violation_reported(self):
        snap = valid_snapshot()
        del snap["exercises"]
        errors = validate_snapshot(snap, EMPTY_LOCK)
        self.assertTrue(errors)
        self.assertTrue(has_error(errors, "exercises"))

    def test_float_anywhere_rejected(self):
        snap = mutated(lambda s: s["templates"][0].update(estimatedMinutes=45.0))
        errors = validate_snapshot(snap, EMPTY_LOCK)
        self.assertTrue(has_error(errors, "float"))

    def test_duplicate_id_within_validator(self):
        def f(s):
            s["exercises"].append(copy.deepcopy(s["exercises"][0]))

        errors = validate_snapshot(mutated(f), EMPTY_LOCK)
        self.assertTrue(has_error(errors, "duplicate id builtin.v1.squat"))

    def test_duplicate_id_across_kinds_rejected(self):
        snap = mutated(lambda s: s["templates"][0].update(id="builtin.v1.squat"))
        self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))

    def test_schema_enforces_id_patterns(self):
        for key, bad in (("exercises", "builtin.v1.Bad"), ("templates", "tpl-x"),
                         ("programs", "prog_x")):
            with self.subTest(key):
                snap = mutated(lambda s: s[key][0].update(id=bad))
                errors = validate_snapshot(snap, EMPTY_LOCK)
                self.assertTrue(has_error(errors, "schema:"), errors)

    def test_published_at_must_be_utc_rfc3339(self):
        for bad in ("2026-11-26", "2026-11-26T00:00:00+01:00",
                    "2026-11-26 00:00:00Z", "2026-13-40T00:00:00Z"):
            with self.subTest(bad):
                snap = mutated(lambda s: s.update(publishedAt=bad))
                self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))
        snap = mutated(lambda s: s.update(publishedAt="2026-11-26T00:00:00.5Z"))
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])

    def test_muscle_both_primary_and_secondary(self):
        snap = mutated(lambda s: s["exercises"][0].update(
            primaryMuscles=["quads"], secondaryMuscles=["quads", "glutes"]))
        errors = validate_snapshot(snap, EMPTY_LOCK)
        self.assertTrue(has_error(errors, "builtin.v1.squat"))
        self.assertTrue(has_error(errors, "primary and secondary"))

    def test_control_characters_rejected(self):
        for bad in ("Squat\nrow", "Tab\there", "Nul\u0000", "Del\u007f"):
            with self.subTest(repr(bad)):
                snap = mutated(lambda s: s["exercises"][0].update(name=bad))
                errors = validate_snapshot(snap, EMPTY_LOCK)
                self.assertTrue(has_error(errors, "control character"), errors)

    def test_snapshot_size_limit(self):
        self.assertEqual(catalog_validate.MAX_SNAPSHOT_BYTES, 2 * 1024 * 1024)
        old = catalog_validate.MAX_SNAPSHOT_BYTES
        catalog_validate.MAX_SNAPSHOT_BYTES = 100
        try:
            errors = validate_snapshot(valid_snapshot(), EMPTY_LOCK)
        finally:
            catalog_validate.MAX_SNAPSHOT_BYTES = old
        self.assertTrue(has_error(errors, "snapshot size"))

    def test_bad_id_prefix_or_slug(self):
        snap = mutated(lambda s: s["exercises"][0].update(id="builtin.v1.Bad_Slug"))
        self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))
        snap = mutated(lambda s: s["templates"][0].update(id="tpl-x"))
        self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))

    def test_unknown_muscle(self):
        snap = mutated(lambda s: s["exercises"][0].update(primaryMuscles=["quadz"]))
        self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))

    def test_no_primary_muscle(self):
        snap = mutated(lambda s: s["exercises"][0].update(primaryMuscles=[]))
        self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))

    def test_unknown_equipment(self):
        snap = mutated(lambda s: s["exercises"][0].update(equipment=["jetpack"]))
        self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))

    def test_unknown_group(self):
        snap = mutated(lambda s: s["exercises"][0].update(muscleGroup="Neck"))
        self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))

    def test_unknown_exercise_reference(self):
        snap = mutated(
            lambda s: s["templates"][0]["exercises"][0].update(
                exerciseId="builtin.v1.ghost"
            )
        )
        errors = validate_snapshot(snap, EMPTY_LOCK)
        self.assertTrue(has_error(errors, "builtin.v1.ghost"))

    def test_unknown_template_reference(self):
        snap = mutated(
            lambda s: s["programs"][0].update(
                workouts=["tpl.ghost"]
            )
        )
        errors = validate_snapshot(snap, EMPTY_LOCK)
        self.assertTrue(has_error(errors, "tpl.ghost"))

    def test_template_references_retired_exercise(self):
        snap = mutated(lambda s: s["exercises"][0].update(status="retired"))
        errors = validate_snapshot(snap, EMPTY_LOCK)
        self.assertTrue(has_error(errors, "retired"))
        self.assertTrue(has_error(errors, "builtin.v1.squat"))

    def test_status_is_optional_and_defaults_to_active(self):
        snap = valid_snapshot()
        self.assertNotIn("status", snap["templates"][0])
        self.assertNotIn("status", snap["programs"][0])
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])
        snap["templates"][0]["status"] = "active"
        snap["programs"][0]["status"] = "active"
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])

    def test_status_must_be_active_or_retired(self):
        for key in ("templates", "programs"):
            snap = mutated(lambda s, k=key: s[k][0].update(status="archived"))
            errors = validate_snapshot(snap, EMPTY_LOCK)
            self.assertTrue(has_error(errors, "status"), key)

    def test_active_program_cannot_use_retired_template(self):
        snap = mutated(lambda s: s["templates"][0].update(status="retired"))
        errors = validate_snapshot(snap, EMPTY_LOCK)
        self.assertTrue(has_error(errors, "prog.test"))
        self.assertTrue(has_error(errors, "tpl.test"))
        self.assertTrue(has_error(errors, "retired"))

    def test_retired_program_may_keep_its_retired_template(self):
        def retire(s):
            s["templates"][0]["status"] = "retired"
            s["programs"][0]["status"] = "retired"

        self.assertEqual(validate_snapshot(mutated(retire), EMPTY_LOCK), [])

    def test_retired_program_may_use_an_active_template(self):
        snap = mutated(lambda s: s["programs"][0].update(status="retired"))
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])

    def test_retired_template_must_still_use_active_exercises(self):
        # Older apps ignore status and still reject retired exercises.
        def retire(s):
            s["templates"][0]["status"] = "retired"
            s["programs"][0]["status"] = "retired"
            s["exercises"][0]["status"] = "retired"

        errors = validate_snapshot(mutated(retire), EMPTY_LOCK)
        self.assertTrue(has_error(errors, "retired exercise"))
        self.assertTrue(has_error(errors, "builtin.v1.squat"))

    def test_program_needs_a_workout(self):
        snap = mutated(lambda s: s["programs"][0].update(workouts=[], daysPerWeek=0))
        self.assertTrue(has_error(validate_snapshot(snap, EMPTY_LOCK), "workouts"))

    def test_program_workouts_must_be_unique(self):
        snap = mutated(
            lambda s: s["programs"][0].update(workouts=["tpl.test", "tpl.test"])
        )
        self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))

    def test_program_allows_at_most_30_workouts(self):
        snap = mutated(
            lambda s: s["programs"][0].update(
                workouts=[f"tpl.t{i}" for i in range(31)]
            )
        )
        self.assertTrue(validate_snapshot(snap, EMPTY_LOCK))

    def test_days_per_week_is_advice_only(self):
        snap = mutated(lambda s: s["programs"][0].update(daysPerWeek=3))
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])

    def test_schema_2_rejects_week(self):
        def week_only(s):
            s["schemaVersion"] = 2
            program = s["programs"][0]
            del program["workouts"]
            program["week"] = ["tpl.test"] + [None] * 6

        errors = validate_snapshot(mutated(week_only), EMPTY_LOCK)
        self.assertTrue(has_error(errors, "week"))

    def test_schema_1_requires_a_week_and_rejects_workouts(self):
        def schema_1_with_workouts(s):
            s["schemaVersion"] = 1

        errors = validate_snapshot(mutated(schema_1_with_workouts), EMPTY_LOCK)
        self.assertTrue(has_error(errors, "week"))

    def test_a_program_cannot_have_both_week_and_workouts_in_the_schema(self):
        def both(s):
            s["programs"][0]["week"] = ["tpl.test"] + [None] * 6

        self.assertTrue(validate_snapshot(mutated(both), EMPTY_LOCK))

    def test_schema_1_still_validates_a_week(self):
        def legacy(s):
            s["schemaVersion"] = 1
            program = s["programs"][0]
            del program["workouts"]
            program["week"] = ["tpl.test"] + [None] * 6

        self.assertEqual(validate_snapshot(mutated(legacy), EMPTY_LOCK), [])

    def test_ranges(self):
        def set_ex(i, **kw):
            def f(s):
                s["templates"][0]["exercises"][i].update(kw)
            return f

        cases = {
            "sets 0": set_ex(0, sets=0),
            "sets 31": set_ex(0, sets=31),
            "repsMin 0": set_ex(0, repsMin=0),
            "repsMin > repsMax": set_ex(0, repsMin=9, repsMax=8),
            "reps over 1000": set_ex(0, repsMax=1001),
            "rest 3601": set_ex(0, restSeconds=3601),
            "duration 0": set_ex(1, durationSeconds=0),
            "duration 3601": set_ex(1, durationSeconds=3601),
        }
        for label, fn in cases.items():
            with self.subTest(label):
                self.assertTrue(validate_snapshot(mutated(fn), EMPTY_LOCK))

    def test_reps_on_duration_exercise(self):
        def f(s):
            ex = s["templates"][0]["exercises"][1]
            del ex["durationSeconds"]
            ex.update(repsMin=5, repsMax=8)

        errors = validate_snapshot(mutated(f), EMPTY_LOCK)
        self.assertTrue(has_error(errors, "builtin.v1.plank"))

    def test_duration_on_reps_exercise(self):
        def f(s):
            ex = s["templates"][0]["exercises"][0]
            del ex["repsMin"], ex["repsMax"]
            ex["durationSeconds"] = 30

        errors = validate_snapshot(mutated(f), EMPTY_LOCK)
        self.assertTrue(has_error(errors, "builtin.v1.squat"))

    def test_both_reps_and_duration(self):
        snap = mutated(
            lambda s: s["templates"][0]["exercises"][0].update(durationSeconds=30)
        )
        errors = validate_snapshot(snap, EMPTY_LOCK)
        self.assertTrue(has_error(errors, "builtin.v1.squat"))

    def test_mobility_exercise_without_muscles_is_valid(self):
        self.assertEqual(validate_snapshot(with_mobility(), EMPTY_LOCK), [])
        snap = with_mobility(targetMuscles=[])
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])
        snap = mutated(lambda s: s["exercises"].append(
            {k: v for k, v in mobility_exercise().items() if k != "targetMuscles"}))
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])

    def test_mobility_exercise_rejects_primary_or_secondary_muscles(self):
        for key in ("primaryMuscles", "secondaryMuscles"):
            with self.subTest(key):
                snap = with_mobility(**{key: ["hamstrings"]})
                self.assertTrue(has_error(validate_snapshot(snap, EMPTY_LOCK), "schema:"))

    def test_mobility_exercise_must_be_timed(self):
        for mode in ("reps_load", "reps", "duration_load"):
            with self.subTest(mode):
                snap = with_mobility(mode=mode)
                self.assertTrue(has_error(validate_snapshot(snap, EMPTY_LOCK), "schema:"))

    def test_training_exercise_still_needs_a_primary_muscle(self):
        snap = mutated(lambda s: s["exercises"][1].update(primaryMuscles=[]))
        self.assertTrue(has_error(validate_snapshot(snap, EMPTY_LOCK), "schema:"))

    def test_target_muscles_only_on_mobility(self):
        snap = mutated(lambda s: s["exercises"][1].update(targetMuscles=["abs"]))
        self.assertTrue(has_error(validate_snapshot(snap, EMPTY_LOCK), "schema:"))

    def test_target_muscles_at_most_three_known_and_unique(self):
        cases = {
            "four": ["hamstrings", "glutes", "calves", "quads"],
            "unknown": ["hammies"],
            "repeated": ["calves", "calves"],
        }
        for label, muscles in cases.items():
            with self.subTest(label):
                snap = with_mobility(targetMuscles=muscles)
                self.assertTrue(has_error(validate_snapshot(snap, EMPTY_LOCK), "schema:"))
        snap = with_mobility(targetMuscles=["hamstrings", "glutes", "calves"])
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])

    def test_full_body_group_only_on_mobility(self):
        snap = with_mobility(muscleGroup="Full body")
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])
        snap = mutated(lambda s: s["exercises"][1].update(muscleGroup="Full body"))
        self.assertTrue(has_error(validate_snapshot(snap, EMPTY_LOCK), "schema:"))

    def test_foam_roller_equipment_accepted(self):
        snap = with_mobility(equipment=["foam_roller"])
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])

    def test_template_cannot_use_a_mobility_exercise(self):
        def f(s):
            s["exercises"].append(mobility_exercise())
            s["templates"][0]["exercises"].append({
                "exerciseId": "builtin.v1.hamstring-stretch",
                "sets": 2,
                "durationSeconds": 30,
                "restSeconds": 30,
            })

        errors = validate_snapshot(mutated(f), EMPTY_LOCK)
        self.assertTrue(has_error(errors, "template tpl.test"))
        self.assertTrue(has_error(errors, "non-training exercise builtin.v1.hamstring-stretch"))

    def distance_snapshot(self, schema=3, minimum=3):
        def f(s):
            s["schemaVersion"] = schema
            s["minAppCatalogSchema"] = minimum
            s["exercises"].append({
                "id": "builtin.v1.sled-push",
                "name": "Sled push",
                "aliases": [],
                "muscleGroup": "Legs",
                "primaryMuscles": ["quads", "glutes"],
                "secondaryMuscles": [],
                "equipment": ["other"],
                "category": "conditioning",
                "mode": "distance_load",
                "cues": ["Use a sled on a clear lane"],
                "status": "active",
            })

        return mutated(f)

    def test_distance_load_is_a_known_mode_from_schema_3(self):
        self.assertIn("distance_load", catalog_validate.MODES)
        self.assertEqual(validate_snapshot(self.distance_snapshot(), EMPTY_LOCK), [])

    def test_distance_load_needs_schema_and_min_app_schema_3(self):
        for schema, minimum in ((2, 2), (3, 2), (2, 3)):
            with self.subTest(schema=schema, minimum=minimum):
                errors = validate_snapshot(
                    self.distance_snapshot(schema, minimum), EMPTY_LOCK
                )
                self.assertTrue(has_error(errors, "builtin.v1.sled-push"), errors)
                self.assertTrue(has_error(errors, "schema 3"), errors)

    def test_duration_load_needs_no_bump(self):
        snap = mutated(lambda s: s["exercises"][1].update(mode="duration_load"))
        snap["minAppCatalogSchema"] = 2
        self.assertEqual(validate_snapshot(snap, EMPTY_LOCK), [])

    def test_template_cannot_prescribe_a_distance_exercise(self):
        snap = self.distance_snapshot()
        snap["templates"][0]["exercises"].append(
            {"exerciseId": "builtin.v1.sled-push", "sets": 3, "restSeconds": 90}
        )
        errors = validate_snapshot(snap, EMPTY_LOCK)
        self.assertEqual(
            errors,
            ["template tpl.test exercise builtin.v1.sled-push: "
             "a distance exercise cannot be prescribed in a template"],
        )

    def test_mode_change_against_lock(self):
        lock = lock_with(exercises={"builtin.v1.squat": "reps"})
        snap = valid_snapshot()
        snap["release"] = 2
        errors = validate_snapshot(snap, lock)
        self.assertTrue(has_error(errors, "builtin.v1.squat"))
        self.assertTrue(has_error(errors, "mode"))

    def test_removed_id_against_lock(self):
        lock = lock_with(
            exercises={"builtin.v1.squat": "reps_load", "builtin.v1.deadlift": "reps_load"}
        )
        snap = valid_snapshot()
        snap["release"] = 2
        errors = validate_snapshot(snap, lock)
        self.assertTrue(has_error(errors, "builtin.v1.deadlift"))
        self.assertTrue(has_error(errors, "removed"))

    def test_retired_slug_reused(self):
        lock = lock_with(retired=["builtin.v1.old"])
        snap = valid_snapshot()
        snap["release"] = 2
        snap["exercises"].append(
            dict(copy.deepcopy(snap["exercises"][0]), id="builtin.v1.old")
        )
        errors = validate_snapshot(snap, lock)
        self.assertTrue(has_error(errors, "builtin.v1.old"))
        self.assertTrue(has_error(errors, "retired"))

    def test_kind_change_against_lock(self):
        lock = lock_with(
            exercises={"builtin.v1.squat": "reps_load", "builtin.v1.plank": "duration"},
            programs=["tpl.test"],
        )
        snap = valid_snapshot()
        snap["release"] = 2
        errors = validate_snapshot(snap, lock)
        self.assertTrue(has_error(errors, "tpl.test"))
        self.assertTrue(has_error(errors, "kind"))

    def test_training_id_cannot_become_non_training(self):
        lock = lock_with(
            exercises={"builtin.v1.squat": "reps_load", "builtin.v1.plank": "duration"},
            nonTraining=[],
        )
        snap = mutated(lambda s: s["exercises"][1].update(
            category="mobility", primaryMuscles=[]))
        snap["release"] = 2
        errors = validate_snapshot(snap, lock)
        self.assertIn(
            "builtin.v1.plank: non-training status changed; use a new id", errors
        )

    def test_old_lock_entries_without_the_key_lock_ids_as_training(self):
        lock = lock_with(
            exercises={"builtin.v1.squat": "reps_load", "builtin.v1.plank": "duration"}
        )
        snap = mutated(lambda s: s["exercises"][1].update(
            category="mobility", primaryMuscles=[]))
        snap["release"] = 2
        errors = validate_snapshot(snap, lock)
        self.assertIn(
            "builtin.v1.plank: non-training status changed; use a new id", errors
        )

    def test_non_training_id_cannot_become_training(self):
        lock = lock_with(
            exercises={
                "builtin.v1.squat": "reps_load",
                "builtin.v1.plank": "duration",
                "builtin.v1.hamstring-stretch": "duration",
            },
            nonTraining=["builtin.v1.hamstring-stretch"],
        )
        snap = with_mobility(
            category="core", primaryMuscles=["hamstrings"], muscleGroup="Legs")
        del snap["exercises"][2]["targetMuscles"]
        snap["release"] = 2
        errors = validate_snapshot(snap, lock)
        self.assertIn(
            "builtin.v1.hamstring-stretch: non-training status changed; use a new id",
            errors,
        )

    def test_unchanged_non_training_status_passes_the_lock(self):
        lock = lock_with(
            exercises={
                "builtin.v1.squat": "reps_load",
                "builtin.v1.plank": "duration",
                "builtin.v1.hamstring-stretch": "duration",
            },
            nonTraining=["builtin.v1.hamstring-stretch"],
        )
        snap = with_mobility()
        snap["release"] = 2
        self.assertEqual(validate_snapshot(snap, lock), [])

    def test_release_must_exceed_lock(self):
        lock = lock_with(
            exercises={"builtin.v1.squat": "reps_load", "builtin.v1.plank": "duration"}
        )
        errors = validate_snapshot(valid_snapshot(), lock)
        self.assertTrue(has_error(errors, "release"))


if __name__ == "__main__":
    unittest.main()
