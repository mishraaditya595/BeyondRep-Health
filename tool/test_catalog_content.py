"""Checks on the repository's catalogue source content."""
import json
import re
import unittest
from pathlib import Path

from scripts.catalog_build import (
    assemble,
    canonical_bytes,
    digest,
    load_lock,
    lock_entry,
)
from scripts.catalog_validate import (
    DISTANCE_MIN_SCHEMA,
    EQUIPMENT,
    MODES,
    MUSCLE_GROUPS,
    MUSCLES,
    validate_snapshot,
)

ROOT = Path(__file__).resolve().parent.parent
DART_EXERCISES = (
    ROOT / "apps/mobile/lib/features/workouts/data/built_in_exercises.dart"
)
NEW_MUSCLES = frozenset(["adductors", "neck", "hipFlexors"])
DART_MUSCLES = ROOT / "apps/mobile/lib/features/progress/muscle_recovery.dart"


def source_exercises():
    items = []
    for path in sorted((ROOT / "catalog/exercises").glob("*.json")):
        items.extend(json.loads(path.read_text(encoding="utf-8")))
    return items


def next_release_versions(lock, exercises):
    """The schema versions the next release is published with: the newest
    lock entry's, raised to schema 3 when the source holds distance content
    (the only way it may be published)."""
    newest = lock["releases"][-1] if lock["releases"] else {}
    schema = newest.get("schemaVersion", 2)
    minimum = newest.get("minAppCatalogSchema", 1)
    if any(ex["mode"] == "distance_load" for ex in exercises):
        schema = max(schema, DISTANCE_MIN_SCHEMA)
        minimum = max(minimum, DISTANCE_MIN_SCHEMA)
    return schema, minimum


class ContentTest(unittest.TestCase):
    def test_repo_catalog_validates(self):
        lock = load_lock(ROOT / "catalog/releases.lock.json")
        nxt = 1 + max((r["release"] for r in lock["releases"]), default=0)
        schema, minimum = next_release_versions(lock, source_exercises())
        snap = assemble(
            ROOT / "catalog", nxt, "2026-11-26T00:00:00Z", schema, minimum
        )
        self.assertEqual(validate_snapshot(snap, lock), [])

    def test_next_release_versions(self):
        lock = {"releases": [{"schemaVersion": 2, "minAppCatalogSchema": 2}]}
        reps = [{"mode": "reps_load"}, {"mode": "duration_load"}]
        self.assertEqual(next_release_versions(lock, reps), (2, 2))
        distance = reps + [{"mode": "distance_load"}]
        self.assertEqual(next_release_versions(lock, distance), (3, 3))
        lock = {"releases": [{"schemaVersion": 3, "minAppCatalogSchema": 3}]}
        self.assertEqual(next_release_versions(lock, reps), (3, 3))

    def test_every_locked_distance_exercise_is_in_a_schema_3_release(self):
        lock = load_lock(ROOT / "catalog/releases.lock.json")
        for entry in lock["releases"]:
            if "distance_load" in entry["exercises"].values():
                with self.subTest(release=entry["release"]):
                    self.assertGreaterEqual(entry["schemaVersion"], DISTANCE_MIN_SCHEMA)
                    self.assertGreaterEqual(
                        entry["minAppCatalogSchema"], DISTANCE_MIN_SCHEMA
                    )

    def test_every_copy_of_the_mode_list_agrees(self):
        schema = json.loads(
            (ROOT / "catalog/schema/catalog.schema.json").read_text(encoding="utf-8")
        )
        parser = (
            ROOT / "apps/mobile/lib/features/catalog/domain/catalog_parser.dart"
        ).read_text(encoding="utf-8")
        start = parser.index("const _modes = {")
        dart = set(re.findall(r"'([a-z_]+)'", parser[start : parser.index("};", start)]))
        self.assertEqual(set(schema["$defs"]["mode"]["enum"]), set(MODES))
        self.assertEqual(dart, set(MODES))
        self.assertLessEqual(LOGGABLE_MODES, set(MODES))
        self.assertLessEqual(TEMPLATE_MODES, LOGGABLE_MODES)

    def test_loggable_modes_match_the_phone(self):
        dart = (
            ROOT / "apps/mobile/lib/features/workouts/domain/exercise_measure.dart"
        ).read_text(encoding="utf-8")
        start = dart.index("const exerciseInputModes = {")
        body = dart[start : dart.index("};", start)]
        self.assertEqual(set(re.findall(r"'([a-z_]+)'", body)), LOGGABLE_MODES)

    def test_legacy_ids_present_with_same_names_and_modes(self):
        text = DART_EXERCISES.read_text(encoding="utf-8")
        legacy = re.findall(
            r"id:\s*'([^']+)',\s*name:\s*'([^']+)',\s*muscle:\s*'([^']+)',"
            r"(?:.|\n)*?mode:\s*'([^']+)'",
            text,
        )
        self.assertEqual(len(legacy), 18)
        by_id = {e["id"]: e for e in source_exercises()}
        for slug, name, muscle, mode in legacy:
            with self.subTest(slug):
                ex = by_id[f"builtin.v1.{slug}"]
                self.assertEqual(ex["name"], name)
                self.assertEqual(ex["muscleGroup"], muscle)
                self.assertEqual(ex["mode"], mode)

    def test_muscle_vocabulary_matches_dart_enum(self):
        body = re.search(
            r"enum Muscle\s*\{([^}]*)\}", DART_MUSCLES.read_text(encoding="utf-8")
        ).group(1)
        members = {m.strip() for m in body.split(",") if m.strip()}
        self.assertEqual(members, set(MUSCLES))

    def test_aliases_do_not_name_a_different_movement(self):
        by_id = {e["id"]: e for e in source_exercises()}
        # A chin-up is a different (supinated) lift than the pull-up, and a
        # stiff-leg deadlift differs from the Romanian deadlift.
        self.assertNotIn("Chin-up", by_id["builtin.v1.pull-up"]["aliases"])
        self.assertNotIn("Stiff-leg deadlift", by_id["builtin.v1.rdl"]["aliases"])

    def test_no_media_or_url_fields(self):
        bad_key = re.compile(r"image|video|gif|url|media", re.I)

        def walk(node):
            if isinstance(node, dict):
                for key, value in node.items():
                    self.assertIsNone(bad_key.search(key), key)
                    walk(value)
            elif isinstance(node, list):
                for value in node:
                    walk(value)
            elif isinstance(node, str):
                self.assertNotIn("http", node)

        walk(source_exercises())


# Every mode the phone logs (the carry, sled and sprint build added the last
# two). Catalogue templates and programs stay with the first two: there is
# no distance target yet, and stage 3 adds no loaded-time template rows.
LOGGABLE_MODES = {"reps_load", "duration", "duration_load", "distance_load"}
TEMPLATE_MODES = {"reps_load", "duration"}
OUTCOME_CLAIM = re.compile(
    r"\b(burn\w*|fat loss|tone[sd]?|toning|prevent\w* injur\w*|cure[sd]?|"
    r"guarantee\w*|knots?|trigger points?|flush\w*|detox\w*|"
    r"releas\w* tension|improv\w* flexibility)\b",
    re.I,
)
WEEKDAY = re.compile(
    r"\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|wed|"
    r"thu|fri|sat|sun)\b",
    re.I,
)
REST_DAY = re.compile(r"\brest days?\b|\bdays? \d\b", re.I)
STANDALONE_SHA256 = "51d5e033e9266da4e9824bebd6957ee06c1065bbe2f6bd2373ca8d28f8a5a106"
LEGACY_SHA256 = "c0dd24bb15ce2319dc3478f50b6be8fc25a626075c8e5348eb6f7d34da8d3509"


FOAM_ROLLER_NAME = "Foam roller"
STRETCH = re.compile(r"\bstretch\b", re.I)


def is_non_training(ex):
    return ex["category"] == "mobility"


def primary_count_errors(exercises):
    """Training exercises have 1 to 3 primary muscles, mobility ones none."""
    errors = []
    for ex in exercises:
        count = len(ex["primaryMuscles"])
        if is_non_training(ex):
            if count:
                errors.append(f"{ex['id']}: mobility exercise has a primary muscle")
        elif not 1 <= count <= 3:
            errors.append(f"{ex['id']}: needs 1 to 3 primary muscles, has {count}")
    return errors


def non_training_errors(exercises):
    """Rules for mobility (non-training) exercises and the fields only they use."""
    errors = []
    for ex in exercises:
        eid = ex["id"]
        targets = ex.get("targetMuscles")
        foam_name = ex["name"].startswith(FOAM_ROLLER_NAME)
        foam_kit = "foam_roller" in ex["equipment"]
        if foam_name and not foam_kit:
            errors.append(f"{eid}: a Foam roller name needs foam_roller equipment")
        if foam_kit and not foam_name:
            errors.append(f"{eid}: foam_roller equipment needs a name starting {FOAM_ROLLER_NAME}")
        if not is_non_training(ex):
            if targets is not None:
                errors.append(f"{eid}: targetMuscles are for mobility exercises only")
            if ex["muscleGroup"] == "Full body":
                errors.append(f"{eid}: Full body is for mobility exercises only")
            continue
        if ex["mode"] != "duration":
            errors.append(f"{eid}: a mobility exercise must use duration")
        if ex["primaryMuscles"] or ex["secondaryMuscles"]:
            errors.append(f"{eid}: a mobility exercise lists no muscles")
        if (STRETCH.search(ex["name"]) or foam_name) and not targets:
            errors.append(f"{eid}: stretches and foam-roller moves need targetMuscles")
    return errors


# Mobility exercises that stretch or roll no one muscle: the warm-up, balance
# drills, knee circles and the massage moves for the foot and shin.
NO_TARGET_MOBILITY = {
    "builtin.v1.warm-up",
    "builtin.v1.single-leg-balance",
    "builtin.v1.balance-board-stand",
    "builtin.v1.knee-circle",
    "builtin.v1.massage-ball-foot-roll",
    "builtin.v1.massage-stick-shin-roll",
}


def mobility_target_errors(exercises):
    """Every mobility exercise names 1 to 3 target muscles, except the ones in
    NO_TARGET_MOBILITY, which name none."""
    errors = []
    for ex in exercises:
        if not is_non_training(ex):
            continue
        count = len(ex.get("targetMuscles") or [])
        if ex["id"] in NO_TARGET_MOBILITY:
            if count:
                errors.append(f"{ex['id']}: listed as having no target muscles")
        elif not 1 <= count <= 3:
            errors.append(f"{ex['id']}: needs 1 to 3 target muscles, has {count}")
    return errors


CARRY_LOAD_CUE = re.compile(r"^Log (the weight in one hand|the total load)\b")
LOADED_MODES = {"duration_load", "distance_load"}


def loaded_mode_errors(exercises):
    """Rules for loaded holds, carries, sleds and sprints (stage 3):

    - a carry is logged by time or distance with a load, never by reps
    - a loaded hold names something to hold, not bodyweight alone
    - a distance exercise is a carry or conditioning (sleds, sprints, rowing)
    - a carry says in a cue whether its load is one hand or the total
    """
    errors = []
    for ex in exercises:
        eid, mode, category = ex["id"], ex["mode"], ex["category"]
        if category == "carry" and mode not in LOADED_MODES:
            errors.append(f"{eid}: a carry uses duration_load or distance_load")
        if mode == "duration_load" and set(ex["equipment"]) <= {"bodyweight"}:
            errors.append(f"{eid}: a loaded hold needs equipment to hold")
        if mode == "distance_load" and category not in ("carry", "conditioning"):
            errors.append(f"{eid}: a distance exercise is a carry or conditioning")
        if category == "carry" and not any(CARRY_LOAD_CUE.match(c) for c in ex["cues"]):
            errors.append(f"{eid}: a carry cue says to log one hand or the total load")
    return errors


# Release 9: the first exercises logged by distance (schema 3).
RELEASE_9_DISTANCE = {
    f"builtin.v1.{slug}" for slug in (
        "dumbbell-farmers-carry", "trap-bar-farmers-carry", "kettlebell-farmers-carry",
        "frame-carry", "dumbbell-suitcase-carry", "kettlebell-front-rack-carry",
        "kettlebell-overhead-carry", "yoke-carry", "sandbag-bear-hug-carry",
        "barbell-zercher-carry", "plate-pinch-carry",
        "sled-push", "sled-harness-drag", "sled-backward-drag", "sled-bear-crawl-drag",
        "sled-rope-pull",
        "sprint", "hill-sprint", "shuttle-run",
        "rowing-machine",
    )
}
SAFETY_FIRST_CUE = re.compile(r"^(Start (light|easy)|Clear|Warm up)\b")
PER_SIDE_DISTANCE_CUE = re.compile(r"\bthe distance on each side; one set covers both sides$")


def distance_safety_errors(exercises):
    """Distance conditioning (sleds, sprints, rowing) opens with a safety cue
    (start light or easy, clear the lane, warm up); a one-hand carry says the
    distance is per side."""
    errors = []
    for ex in exercises:
        if ex["mode"] != "distance_load":
            continue
        eid, cues = ex["id"], ex["cues"]
        if ex["category"] == "conditioning" and not SAFETY_FIRST_CUE.match(cues[0]):
            errors.append(f"{eid}: a distance conditioning exercise opens with a safety cue")
        one_side = any("one hand" in c and not c.startswith("Log") for c in cues)
        if one_side and not any(PER_SIDE_DISTANCE_CUE.search(c) for c in cues):
            errors.append(f"{eid}: a one-hand carry logs the distance on each side")
    return errors


def non_training_template_errors(templates, exercises):
    non_training = {ex["id"] for ex in exercises if is_non_training(ex)}
    return [
        f"{tpl['id']}: uses non-training exercise {row['exerciseId']}"
        for tpl in templates
        for row in tpl["exercises"]
        if row["exerciseId"] in non_training
    ]


class ExerciseStyleTest(unittest.TestCase):
    """Style and safety rules for every source exercise (stage 5 content)."""

    def test_new_exercises_use_loggable_modes(self):
        for ex in source_exercises():
            with self.subTest(ex["id"]):
                self.assertIn(ex["mode"], LOGGABLE_MODES)

    def test_names_and_aliases_are_unique(self):
        exercises = source_exercises()
        names = {}
        for ex in exercises:
            key = ex["name"].casefold()
            self.assertNotIn(key, names, f"duplicate name {ex['name']}")
            names[key] = ex["id"]
        seen = {}
        for ex in exercises:
            for alias in ex["aliases"]:
                key = alias.casefold()
                self.assertNotIn(key, seen, f"duplicate alias {alias}")
                seen[key] = ex["id"]
                if key in names:
                    self.assertEqual(names[key], ex["id"], f"alias {alias} is another exercise")
                    self.fail(f"alias {alias} repeats its own exercise name")

    def test_cue_style(self):
        for ex in source_exercises():
            with self.subTest(ex["id"]):
                # Legacy exercises have 3 cues each, so the same bounds apply.
                self.assertGreaterEqual(len(ex["cues"]), 2)
                self.assertLessEqual(len(ex["cues"]), 4)
                for cue in ex["cues"]:
                    self.assertFalse(cue.endswith("."), cue)
                    self.assertNotIn("http", cue)

    def test_no_outcome_claims(self):
        for ex in source_exercises():
            for text in [ex["name"], *ex["aliases"], *ex["cues"]]:
                with self.subTest(ex["id"], text=text):
                    self.assertIsNone(OUTCOME_CLAIM.search(text))

    def test_outcome_claim_matches_whole_words_only(self):
        self.assertIsNone(OUTCOME_CLAIM.search("Secure the pin"))
        self.assertIsNone(OUTCOME_CLAIM.search("Stone grip"))
        self.assertIsNotNone(OUTCOME_CLAIM.search("Burn fat"))
        self.assertIsNotNone(OUTCOME_CLAIM.search("Tone your arms"))
        self.assertIsNotNone(OUTCOME_CLAIM.search("Helps prevent injury"))
        for claim in ("Works out knots", "Hits trigger points", "Flush the legs",
                      "A detox for the hips", "Releases tension",
                      "Release tension in the neck", "Improve flexibility",
                      "Improves flexibility"):
            with self.subTest(claim):
                self.assertIsNotNone(OUTCOME_CLAIM.search(claim))
        self.assertIsNone(OUTCOME_CLAIM.search("Release the bar slowly"))

    def test_generic_closing_cues_are_not_overused(self):
        generic = ("lower slowly", "return slowly", "lower under control")
        counts = {g: 0 for g in generic}
        for ex in source_exercises():
            for cue in ex["cues"]:
                if cue.casefold() in counts:
                    counts[cue.casefold()] += 1
        for cue, n in counts.items():
            with self.subTest(cue):
                self.assertLessEqual(n, 5)

    def test_warm_up_is_a_timed_full_body_mobility_exercise(self):
        by_id = {e["id"]: e for e in source_exercises()}
        warm_up = by_id["builtin.v1.warm-up"]
        self.assertEqual(warm_up["name"], "Warm-up")
        self.assertEqual(warm_up["category"], "mobility")
        self.assertEqual(warm_up["mode"], "duration")
        self.assertEqual(warm_up["muscleGroup"], "Full body")
        self.assertEqual(warm_up["equipment"], ["bodyweight"])
        self.assertEqual(warm_up["primaryMuscles"], [])
        self.assertEqual(warm_up["secondaryMuscles"], [])
        self.assertNotIn("targetMuscles", warm_up)
        self.assertEqual(warm_up["status"], "active")

    def test_primary_count(self):
        self.assertEqual(primary_count_errors(source_exercises()), [])

    def test_non_training_exercise_rules(self):
        self.assertEqual(non_training_errors(source_exercises()), [])

    def test_mobility_target_count(self):
        self.assertEqual(mobility_target_errors(source_exercises()), [])

    def test_mobility_without_targets_are_known_exercises(self):
        by_id = {e["id"]: e for e in source_exercises()}
        for eid in sorted(NO_TARGET_MOBILITY):
            with self.subTest(eid):
                self.assertIn(eid, by_id)
                self.assertTrue(is_non_training(by_id[eid]))
                self.assertFalse(by_id[eid].get("targetMuscles"))

    def test_mobility_target_count_rejects_bad_fixtures(self):
        def ex(eid, targets):
            row = {"id": eid, "category": "mobility", "targetMuscles": targets}
            if targets is None:
                del row["targetMuscles"]
            return row

        good = [
            ex("builtin.v1.calf-stretch", ["calves"]),
            ex("builtin.v1.hip-stretch", ["glutes", "hipFlexors", "adductors"]),
            ex("builtin.v1.warm-up", None),
            {"id": "builtin.v1.squat", "category": "squat"},
        ]
        self.assertEqual(mobility_target_errors(good), [])
        cases = {
            "no targets": ex("builtin.v1.knee-roll", None),
            "empty targets": ex("builtin.v1.knee-roll", []),
            "four targets": ex(
                "builtin.v1.hip-stretch", ["glutes", "hipFlexors", "adductors", "quads"]
            ),
            "exempt with targets": ex("builtin.v1.warm-up", ["quads"]),
        }
        for label, row in cases.items():
            with self.subTest(label):
                errors = mobility_target_errors([row])
                self.assertTrue(any(row["id"] in e for e in errors), errors)

    def test_loaded_mode_rules(self):
        self.assertEqual(loaded_mode_errors(source_exercises()), [])

    def test_loaded_mode_checks_reject_bad_fixtures(self):
        def ex(slug, mode, category, equipment, cues):
            return {"id": f"builtin.v1.{slug}", "mode": mode, "category": category,
                    "equipment": equipment, "cues": cues}

        hand = "Log the weight in one hand"
        good = [
            ex("farmer-carry", "distance_load", "carry", ["dumbbell"], [hand]),
            ex("farmer-hold", "duration_load", "carry", ["dumbbell"], [hand]),
            ex("yoke-carry", "distance_load", "carry", ["other"],
               ["Log the total load on the yoke"]),
            ex("sled-push", "distance_load", "conditioning", ["other"], ["Push"]),
            ex("sprint", "distance_load", "conditioning", ["bodyweight"], ["Run"]),
            ex("weighted-plank", "duration_load", "core", ["plate"], ["Brace"]),
            ex("squat", "reps_load", "squat", ["barbell"], ["Brace"]),
        ]
        self.assertEqual(loaded_mode_errors(good), [])
        cases = {
            "carry by reps": ex("carry", "reps_load", "carry", ["dumbbell"], [hand]),
            "carry by time alone": ex("carry", "duration", "carry", ["dumbbell"], [hand]),
            "carry without a load cue": ex(
                "carry", "distance_load", "carry", ["dumbbell"], ["Walk tall"]),
            "bodyweight loaded hold": ex(
                "hold", "duration_load", "core", ["bodyweight"], ["Brace"]),
            "distance squat": ex("squat", "distance_load", "squat", ["barbell"], ["Go"]),
        }
        for label, row in cases.items():
            with self.subTest(label):
                errors = loaded_mode_errors([row])
                self.assertTrue(any(row["id"] in e for e in errors), errors)

    def test_release_9_distance_exercises(self):
        distance = {ex["id"] for ex in source_exercises() if ex["mode"] == "distance_load"}
        self.assertEqual(distance, RELEASE_9_DISTANCE)

    def test_distance_safety_rules(self):
        self.assertEqual(distance_safety_errors(source_exercises()), [])

    def test_distance_safety_checks_reject_bad_fixtures(self):
        def ex(slug, category, cues):
            return {"id": f"builtin.v1.{slug}", "mode": "distance_load",
                    "category": category, "cues": cues}

        good = [
            ex("sled-push", "conditioning", ["Start light on a clear lane", "Push"]),
            ex("sprint", "conditioning", ["Warm up first", "Run"]),
            ex("suitcase", "carry", ["Hold a dumbbell in one hand",
                                     "Carry the distance on each side; one set covers both sides",
                                     "Log the weight in one hand"]),
            ex("farmer", "carry", ["Hold a dumbbell in each hand", "Log the weight in one hand"]),
        ]
        self.assertEqual(distance_safety_errors(good), [])
        cases = {
            "sled without a safety cue": ex("sled-push", "conditioning", ["Push", "Start light"]),
            "one-hand carry without per side": ex(
                "suitcase", "carry", ["Hold a dumbbell in one hand", "Log the weight in one hand"]),
        }
        for label, row in cases.items():
            with self.subTest(label):
                errors = distance_safety_errors([row])
                self.assertTrue(any(row["id"] in e for e in errors), errors)

    def test_templates_do_not_use_non_training_exercises(self):
        self.assertEqual(
            non_training_template_errors(source_templates(), source_exercises()), []
        )

    def test_non_training_checks_reject_bad_fixtures(self):
        def ex(slug, **extra):
            base = {
                "id": f"builtin.v1.{slug}",
                "name": slug,
                "muscleGroup": "Legs",
                "primaryMuscles": [],
                "secondaryMuscles": [],
                "targetMuscles": ["hamstrings"],
                "equipment": ["bodyweight"],
                "category": "mobility",
                "mode": "duration",
            }
            base.update(extra)
            if base.get("targetMuscles") is None:
                del base["targetMuscles"]
            return base

        good = [
            ex("Standing hamstring stretch"),
            ex("Foam roller upper back", equipment=["foam_roller"],
               targetMuscles=["traps"]),
            ex("Warm-up", muscleGroup="Full body", targetMuscles=None),
            ex("Single-leg balance", targetMuscles=None),
            ex("Squat", category="squat", mode="reps_load",
               primaryMuscles=["quads"], targetMuscles=None),
        ]
        self.assertEqual(non_training_errors(good), [])
        self.assertEqual(primary_count_errors(good), [])
        cases = {
            "mobility primary": (
                [ex("Hip stretch", primaryMuscles=["glutes"])], "builtin.v1.Hip stretch"),
            "mobility secondary": (
                [ex("Hip stretch", secondaryMuscles=["glutes"])], "muscles"),
            "mobility not timed": ([ex("Hip stretch", mode="reps_load")], "duration"),
            "training no primary": (
                [ex("Squat", category="squat", mode="reps_load", targetMuscles=None)],
                "primary"),
            "training four primaries": (
                [ex("Squat", category="squat", mode="reps_load", targetMuscles=None,
                    primaryMuscles=["quads", "glutes", "hamstrings", "calves"])],
                "primary"),
            "training target muscles": (
                [ex("Squat", category="squat", mode="reps_load",
                    primaryMuscles=["quads"])], "targetMuscles"),
            "stretch without targets": (
                [ex("Calf stretch", targetMuscles=None)], "targetMuscles"),
            "stretch with empty targets": (
                [ex("Calf stretch", targetMuscles=[])], "targetMuscles"),
            "foam roll without targets": (
                [ex("Foam roller quads", equipment=["foam_roller"], targetMuscles=None)],
                "targetMuscles"),
            "full body training": (
                [ex("Burpee", category="conditioning", mode="reps_load",
                    primaryMuscles=["quads"], targetMuscles=None,
                    muscleGroup="Full body")], "Full body"),
            "foam roller name without equipment": (
                [ex("Foam roller quads")], "foam_roller"),
            "foam roller equipment without name": (
                [ex("Quad roll", equipment=["foam_roller"])], "Foam roller"),
        }
        for label, (items, text) in cases.items():
            with self.subTest(label):
                errors = non_training_errors(items) + primary_count_errors(items)
                self.assertTrue(any(text in e for e in errors), errors)

        templates = [{"id": "tpl.x", "exercises": [
            {"exerciseId": "builtin.v1.Standing hamstring stretch"},
            {"exerciseId": "builtin.v1.Squat"},
        ]}]
        errors = non_training_template_errors(templates, good)
        self.assertEqual(
            errors,
            ["tpl.x: uses non-training exercise builtin.v1.Standing hamstring stretch"],
        )

    @unittest.skipUnless(len(source_exercises()) > 200, "full library not landed yet")
    def test_every_muscle_is_well_covered(self):
        # All 17 muscles, including adductors, neck and hip flexors from
        # release 7, are primary in at least 5 active exercises.
        counts = {m: 0 for m in MUSCLES}
        for ex in source_exercises():
            if ex["status"] == "active":
                for m in ex["primaryMuscles"]:
                    if m in counts:
                        counts[m] += 1
        for muscle, n in counts.items():
            with self.subTest(muscle):
                self.assertGreaterEqual(n, 5)

    def test_new_muscles_are_in_the_vocabulary(self):
        self.assertEqual(len(MUSCLES), 17)
        self.assertLessEqual(NEW_MUSCLES, MUSCLES)

    def test_every_copy_of_the_muscle_list_agrees(self):
        def quoted(text):
            return set(re.findall(r"""["']([A-Za-z]+)["']""", text))

        def between(text, start, end):
            i = text.index(start)
            return text[i : text.index(end, i)]

        def read(rel):
            return (ROOT / rel).read_text(encoding="utf-8")

        schema = json.loads(read("catalog/schema/catalog.schema.json"))
        link = json.loads(read("contracts/watch_link/v1/message.schema.json"))
        link_enums = []

        def walk(node):
            if isinstance(node, dict):
                for key in ("primary_muscles", "secondary_muscles"):
                    if key in node and "items" in node[key]:
                        link_enums.append(set(node[key]["items"]["enum"]))
                for value in node.values():
                    walk(value)
            elif isinstance(node, list):
                for value in node:
                    walk(value)

        walk(link)
        migrations = sorted((ROOT / "supabase/migrations").glob("*.sql"))
        latest = [
            m for m in migrations if "v_muscle_vocabulary" in m.read_text(encoding="utf-8")
        ][-1]
        copies = {
            "catalog schema": set(schema["$defs"]["muscle"]["enum"]),
            "catalog parser": quoted(
                between(
                    read("apps/mobile/lib/features/catalog/domain/catalog_parser.dart"),
                    "const _muscles = {",
                    "};",
                )
            ),
            "phone vocabulary": quoted(
                between(
                    read("apps/mobile/lib/features/workouts/domain/muscles.dart"),
                    "const muscleVocabulary",
                    "};",
                )
            ),
            "latest validate_workout_v1": quoted(
                between(latest.read_text(encoding="utf-8"), "v_muscle_vocabulary", "];")
            ),
            "Swift knownMuscles": quoted(
                between(
                    read(
                        "apps/watch_os/Packages/BeyondRepWatchCore/Sources/"
                        "BeyondRepWatchCore/Session/CompletedWorkoutBuilder.swift"
                    ),
                    "knownMuscles",
                    "]",
                )
            ),
            "Kotlin knownMuscles": quoted(
                between(
                    read(
                        "apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/"
                        "session/CompletedWorkoutBuilder.kt"
                    ),
                    "knownMuscles",
                    ")",
                )
            ),
        }
        for i, names in enumerate(link_enums):
            copies[f"watch_link enum {i}"] = names
        self.assertEqual(len(link_enums), 2)
        for where, names in copies.items():
            with self.subTest(where):
                self.assertEqual(names, set(MUSCLES))

    def test_every_copy_of_the_group_and_equipment_lists_agrees(self):
        def read(rel):
            return (ROOT / rel).read_text(encoding="utf-8")

        def between(text, start, end):
            i = text.index(start)
            return text[i : text.index(end, i)]

        def quoted(text):
            return set(re.findall(r"'([^']+)'", text))

        schema = json.loads(read("catalog/schema/catalog.schema.json"))["$defs"]
        parser = read("apps/mobile/lib/features/catalog/domain/catalog_parser.dart")
        choices = read("apps/mobile/lib/features/catalog/domain/exercise_choices.dart")
        labels = between(choices, "const _equipmentLabels = {", "};")
        groups = {
            "catalog schema": set(schema["muscleGroup"]["enum"]),
            "validator": set(MUSCLE_GROUPS),
            "catalog parser": quoted(between(parser, "const _muscleGroups = {", "};")),
        }
        equipment = {
            "catalog schema": set(schema["equipment"]["enum"]),
            "validator": set(EQUIPMENT),
            "catalog parser": quoted(between(parser, "const _equipment = {", "};")),
            "equipment labels": set(re.findall(r"'([a-z_]+)':", labels)),
        }
        for where, names in groups.items():
            with self.subTest(groups=where):
                self.assertEqual(names, groups["catalog schema"])
        for where, names in equipment.items():
            with self.subTest(equipment=where):
                self.assertEqual(names, equipment["catalog schema"])
        self.assertIn("Full body", groups["catalog schema"])
        self.assertIn("foam_roller", equipment["catalog schema"])

    def test_legacy_file_unchanged(self):
        import hashlib

        data = (ROOT / "catalog/exercises/legacy.json").read_bytes()
        self.assertEqual(hashlib.sha256(data).hexdigest(), LEGACY_SHA256)


def source_templates():
    items = []
    for path in sorted((ROOT / "catalog/templates").glob("*.json")):
        items.extend(json.loads(path.read_text(encoding="utf-8")))
    return items


class TemplateContentTest(unittest.TestCase):
    """Shape and safety rules for every source workout template (stage 6)."""

    def setUp(self):
        self.exercises = {e["id"]: e for e in source_exercises()}

    def test_templates_reference_loggable_active_exercises(self):
        for tpl in source_templates():
            for row in tpl["exercises"]:
                with self.subTest(msg=f"{tpl['id']} {row['exerciseId']}"):
                    ex = self.exercises[row["exerciseId"]]
                    self.assertEqual(ex["status"], "active")
                    self.assertIn(ex["mode"], TEMPLATE_MODES)

    def test_template_shape(self):
        for tpl in source_templates():
            with self.subTest(tpl["id"]):
                ids = [r["exerciseId"] for r in tpl["exercises"]]
                self.assertTrue(4 <= len(ids) <= 7, "4 to 7 exercises")
                self.assertEqual(len(ids), len(set(ids)), "exercise repeated")
                self.assertTrue(20 <= tpl["estimatedMinutes"] <= 75)
                text = tpl["description"].strip()
                self.assertTrue(text, "description is empty")
                sentences = [x for x in re.split(r"(?<=[.!?])\s+", text) if x]
                self.assertLessEqual(len(sentences), 2)
                for value in (tpl["name"], text, *(r.get("note", "") for r in tpl["exercises"])):
                    self.assertIsNone(OUTCOME_CLAIM.search(value), value)

    def test_template_prescriptions_are_conservative(self):
        for tpl in source_templates():
            with self.subTest(tpl["id"]):
                total = sum(r["sets"] for r in tpl["exercises"])
                limit = 18 if tpl["tags"]["level"] == "beginner" else 24
                self.assertLessEqual(total, limit)
                for row in tpl["exercises"]:
                    if row.get("repsMax", 99) <= 8:
                        self.assertGreaterEqual(row["restSeconds"], 60)

    def test_template_equipment_tag_matches_exercises(self):
        for tpl in source_templates():
            with self.subTest(tpl["id"]):
                used = set()
                for row in tpl["exercises"]:
                    used |= set(self.exercises[row["exerciseId"]]["equipment"])
                if len(used) > 1:
                    used.discard("bodyweight")
                self.assertEqual(set(tpl["tags"]["equipment"]), used)


def source_programs():
    items = []
    for path in sorted((ROOT / "catalog/programs").glob("*.json")):
        items.extend(json.loads(path.read_text(encoding="utf-8")))
    return items


LEVEL_RANK = {"beginner": 0, "intermediate": 1, "advanced": 2}


def used_templates(program, templates_by_id):
    return [templates_by_id[day] for day in program["workouts"]]


def program_shape_errors(programs, templates_by_id):
    errors = []
    for prog in programs:
        pid = prog["id"]
        days = used_templates(prog, templates_by_id)
        if not 2 <= prog["daysPerWeek"] <= 6:
            errors.append(f"{pid}: daysPerWeek outside 2 to 6")
        hardest = max((LEVEL_RANK[t["tags"]["level"]] for t in days), default=0)
        if LEVEL_RANK[prog["level"]] < hardest:
            errors.append(f"{pid}: level is easier than its hardest template")
        average = sum(t["estimatedMinutes"] for t in days) / max(len(days), 1)
        if abs(prog["estimatedMinutes"] - average) > 5:
            errors.append(f"{pid}: estimatedMinutes is not within 5 of {average:.0f}")
        text = prog["description"].strip()
        sentences = [x for x in re.split(r"(?<=[.!?])\s+", text) if x]
        if not text or len(sentences) > 5:
            errors.append(f"{pid}: description must be 1 to 5 sentences")
        if len(set(prog["workouts"])) != len(prog["workouts"]):
            errors.append(f"{pid}: a workout appears more than once")
        if not 1 <= len(prog["workouts"]) <= 30:
            errors.append(f"{pid}: needs 1 to 30 workouts")
        if WEEKDAY.search(text) or REST_DAY.search(text):
            errors.append(f"{pid}: the description names a weekday or a rest day")
        if re.search(r"next week|week \d|this week|seven day week|fixed week", text, re.I):
            errors.append(f"{pid}: the description describes a fixed week")
        for value in (prog["name"], text):
            if OUTCOME_CLAIM.search(value):
                errors.append(f"{pid}: outcome claim in {value!r}")
    return errors


def program_equipment_errors(programs, templates_by_id):
    errors = []
    for prog in programs:
        used = set()
        for tpl in used_templates(prog, templates_by_id):
            used |= set(tpl["tags"]["equipment"])
        if len(used) > 1:
            used.discard("bodyweight")
        if set(prog["equipment"]) != used:
            errors.append(f"{prog['id']}: equipment {sorted(prog['equipment'])} != {sorted(used)}")
    return errors


def orphan_template_errors(programs, templates):
    used = {day for prog in programs for day in prog["workouts"]}
    return [
        f"{tpl['id']}: program-only template is used by no program"
        for tpl in templates
        if tpl.get("standalone", True) is False and tpl["id"] not in used
    ]


class ProgramContentTest(unittest.TestCase):
    """Shape and safety rules for every source program (stage 7)."""

    def setUp(self):
        self.programs = source_programs()
        self.templates = source_templates()
        self.by_id = {t["id"]: t for t in self.templates}
        self.exercises = {e["id"]: e for e in source_exercises()}

    def test_programs_exist(self):
        self.assertGreaterEqual(len(self.programs), 8)

    def test_program_templates_loggable(self):
        for prog in self.programs:
            for day in prog["workouts"]:
                with self.subTest(msg=f"{prog['id']} {day}"):
                    self.assertIn(day, self.by_id)
                    for row in self.by_id[day]["exercises"]:
                        ex = self.exercises[row["exerciseId"]]
                        self.assertEqual(ex["status"], "active")
                        self.assertIn(ex["mode"], TEMPLATE_MODES)

    def test_program_shape(self):
        self.assertEqual(program_shape_errors(self.programs, self.by_id), [])

    def test_program_equipment_matches_templates(self):
        self.assertEqual(program_equipment_errors(self.programs, self.by_id), [])

    def test_no_orphan_program_templates(self):
        self.assertEqual(orphan_template_errors(self.programs, self.templates), [])

    def test_program_only_templates_are_flagged(self):
        used = {d for p in self.programs for d in p["workouts"]}
        standalone_ids = {
            t["id"]
            for t in json.loads(
                (ROOT / "catalog/templates/standalone.json").read_text(encoding="utf-8")
            )
        }
        for tpl in self.templates:
            if tpl["id"] not in standalone_ids:
                with self.subTest(tpl["id"]):
                    self.assertIs(tpl.get("standalone"), False)
                    self.assertIn(tpl["id"], used)

    def test_pull_up_notes_match_the_rep_floor(self):
        for tpl in self.templates:
            for row in tpl["exercises"]:
                if row["exerciseId"] not in (
                    "builtin.v1.pull-up",
                    "builtin.v1.chin-up",
                ):
                    continue
                with self.subTest(msg=f"{tpl['id']} {row['exerciseId']}"):
                    note = row.get("note", "")
                    self.assertIn("assisted", note)
                    self.assertIn(f"{row['repsMin']} clean reps", note)

    def program_only(self):
        standalone_ids = {
            t["id"]
            for t in json.loads(
                (ROOT / "catalog/templates/standalone.json").read_text(encoding="utf-8")
            )
        }
        return [t for t in self.templates if t["id"] not in standalone_ids]

    def test_standalone_templates_are_unchanged_since_release_3(self):
        import hashlib

        data = (ROOT / "catalog/templates/standalone.json").read_bytes()
        self.assertEqual(hashlib.sha256(data).hexdigest(), STANDALONE_SHA256)

    def test_program_only_barbell_presses_name_safeties(self):
        for tpl in self.program_only():
            for row in tpl["exercises"]:
                if row["exerciseId"] in (
                    "builtin.v1.bench-press",
                    "builtin.v1.incline-bench-press",
                ):
                    with self.subTest(msg=f"{tpl['id']} {row['exerciseId']}"):
                        self.assertIn("safeties or a spotter", row.get("note", ""))

    def test_program_only_squats_name_the_rack(self):
        for tpl in self.program_only():
            for row in tpl["exercises"]:
                if row["exerciseId"] == "builtin.v1.squat":
                    with self.subTest(tpl["id"]):
                        self.assertIn("rack", row.get("note", ""))

    def test_program_only_assisted_notes_need_a_band_or_machine(self):
        for tpl in self.program_only():
            for row in tpl["exercises"]:
                if row["exerciseId"] in ("builtin.v1.pull-up", "builtin.v1.chin-up"):
                    with self.subTest(msg=f"{tpl['id']} {row['exerciseId']}"):
                        self.assertIn("band or machine", row.get("note", ""))

    def test_unilateral_rows_say_per_side(self):
        side = {
            "builtin.v1.reverse-lunge", "builtin.v1.walking-lunge",
            "builtin.v1.db-reverse-lunge", "builtin.v1.db-walking-lunge",
            "builtin.v1.single-leg-glute-bridge", "builtin.v1.bird-dog",
            "builtin.v1.dead-bug", "builtin.v1.side-plank",
            "builtin.v1.kb-single-leg-deadlift", "builtin.v1.kb-row",
            "builtin.v1.kb-press", "builtin.v1.kb-push-press",
            "builtin.v1.single-arm-cable-row", "builtin.v1.cable-glute-kickback",
            "builtin.v1.cable-lateral-raise",
        }
        for tpl in self.templates:
            for row in tpl["exercises"]:
                if row["exerciseId"] in side:
                    with self.subTest(msg=f"{tpl['id']} {row['exerciseId']}"):
                        self.assertIn("per side", row.get("note", ""))

    def test_checks_reject_bad_fixtures(self):
        tpl = {
            "id": "tpl.x",
            "tags": {"level": "advanced", "equipment": ["barbell", "bodyweight"]},
            "estimatedMinutes": 40,
            "standalone": False,
        }
        good = {
            "id": "prog.x", "name": "X", "description": "One. Two.",
            "level": "advanced", "daysPerWeek": 3, "estimatedMinutes": 40,
            "equipment": ["barbell"],
            "workouts": ["tpl.x"],
        }
        by_id = {"tpl.x": tpl}
        self.assertEqual(program_shape_errors([good], by_id), [])
        repeated = {**good, "workouts": ["tpl.x", "tpl.x"]}
        self.assertNotEqual(program_shape_errors([repeated], by_id), [])
        self.assertEqual(program_equipment_errors([good], by_id), [])
        self.assertEqual(orphan_template_errors([good], [tpl]), [])
        for change in (
            {"daysPerWeek": 1},
            {"level": "beginner"},
            {"estimatedMinutes": 50},
            {"description": "One. Two. Three. Four. Five. Six."},
            {"description": "Burns fat fast."},
            {"description": "Start the next week with B."},
            {"description": "Train on Monday."},
            {"description": "Day 4 is a rest day."},
            {"workouts": []},
        ):
            with self.subTest(change=change):
                self.assertNotEqual(
                    program_shape_errors([{**good, **change}], by_id), []
                )
        self.assertNotEqual(
            program_equipment_errors([{**good, "equipment": ["barbell", "band"]}], by_id), []
        )
        self.assertNotEqual(orphan_template_errors([], [tpl]), [])


# Releases 1 to 4 predate the recorded schema versions, and releases 1 to 6
# predate the recorded non-training ids; later entries must carry them.
_LAST_RELEASE_WITHOUT = {
    "schemaVersion": 4,
    "minAppCatalogSchema": 4,
    "nonTraining": 6,
}


def expected_lock_entry(snapshot, sha, entry):
    """The lock entry `snapshot` should have, leaving out a key that `entry`
    lacks only where its release predates that key."""
    expected = lock_entry(snapshot, sha)
    for key, last in _LAST_RELEASE_WITHOUT.items():
        if key not in entry and snapshot["release"] <= last:
            expected.pop(key)
    return expected


class PublishedReleaseTest(unittest.TestCase):
    """Each committed release migration must be exactly what the lock records."""

    def release_files(self):
        found = {}
        for path in sorted((ROOT / "supabase/migrations").glob("*_catalog_release_*.sql")):
            number = int(re.search(r"_catalog_release_(\d+)\.sql$", path.name).group(1))
            self.assertNotIn(number, found, f"two migrations publish release {number}")
            found[number] = path
        return found

    def test_only_releases_up_to_6_may_lack_non_training(self):
        snapshot = {
            "release": 6,
            "schemaVersion": 2,
            "minAppCatalogSchema": 1,
            "exercises": [
                {"id": "builtin.v1.squat", "mode": "reps_load",
                 "status": "active", "category": "squat"},
            ],
            "templates": [],
            "programs": [],
        }
        entry = lock_entry(snapshot, "0" * 64)
        entry.pop("nonTraining")
        self.assertEqual(expected_lock_entry(snapshot, "0" * 64, entry), entry)
        seven = {**snapshot, "release": 7}
        entry7 = {**entry, "release": 7}
        self.assertNotEqual(expected_lock_entry(seven, "0" * 64, entry7), entry7)

    def test_release_migrations_match_lock_one_to_one(self):
        lock = load_lock(ROOT / "catalog/releases.lock.json")
        entries = {}
        for entry in lock["releases"]:
            self.assertNotIn(entry["release"], entries, "duplicate lock entry")
            entries[entry["release"]] = entry
        files = self.release_files()
        self.assertEqual(set(files), set(entries))
        for number, path in files.items():
            with self.subTest(release=number):
                text = path.read_text(encoding="utf-8")
                match = re.search(
                    r"\$catalog\$(.*)\$catalog\$::jsonb,\n  '([0-9a-f]{64})',\n"
                    r"  (\d+),\n  '([^']+)'::timestamptz\n\);\n$",
                    text, re.S,
                )
                self.assertIsNotNone(match, "unexpected migration shape")
                body, call_sha, call_size, call_at = match.groups()
                header_sha = re.search(r"^-- sha256: ([0-9a-f]{64})$", text, re.M).group(1)
                snapshot = json.loads(body)
                self.assertEqual(canonical_bytes(snapshot), body.encode("utf-8"))
                sha, size = digest(snapshot)
                self.assertEqual({sha}, {header_sha, call_sha, entries[number]["sha256"]})
                self.assertEqual(size, int(call_size))
                self.assertEqual(snapshot["release"], number)
                self.assertEqual(snapshot["publishedAt"], call_at)
                self.assertEqual(
                    expected_lock_entry(snapshot, sha, entries[number]),
                    entries[number],
                )


if __name__ == "__main__":
    unittest.main()
