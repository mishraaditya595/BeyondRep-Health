"""Golden watch complication cases and their Python reference; run from the repository root.

The Swift (BeyondRepWatchCore) and Kotlin (wear core) complication code is tested against the
same JSON cases in contracts/watch_link/v1/cases/complications. The reference below shares no
code with them; the rules are in the contract README, section "Complication cases".
"""

import json
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

from jsonschema import Draft202012Validator
from referencing import Registry, Resource

try:
    from contract_validation import ContractValidator, format_checker
    from test_watch_link_contract import BASE, LINK, V2, cross_field_errors, load
    from test_widget_strings import FORBIDDEN
except ImportError:  # run as `python3 -m unittest tool.<module>` from the root
    from tool.contract_validation import ContractValidator, format_checker
    from tool.test_watch_link_contract import BASE, LINK, V2, cross_field_errors, load
    from tool.test_widget_strings import FORBIDDEN

CASES = LINK / "cases" / "complications"
KINDS = ("energy", "next_workout", "train", "weekly", "sleep", "resting_hr", "hrv",
         "steps", "active_kcal", "recovery")
ALLOWED_LINKS = ("home", "train", "workout", "today", "energy", "sleep", "heart", "hrv",
                 "steps", "recovery")
LABELS = {
    "energy": "Energy", "next_workout": "Next workout", "train": "Train",
    "weekly": "Weekly training", "sleep": "Sleep", "resting_hr": "Resting HR", "hrv": "HRV",
    "steps": "Steps", "active_kcal": "Active kcal", "recovery": "Muscle recovery",
}
LINKS = {"energy": "energy", "next_workout": "today", "train": "train", "weekly": "train",
         "sleep": "sleep", "resting_hr": "heart", "hrv": "hrv", "steps": "steps",
         "active_kcal": "home", "recovery": "recovery"}
DASH = "—"
BAND_WORDS = {"good": "Good", "fair": "Fair", "low": "Low"}
SESSION_LIMIT = timedelta(hours=6)
ACCOUNT_KEY = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"


def _utc(text):
    return datetime.strptime(text, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)


def _sleep_text(minutes):
    hours, rest = divmod(minutes, 60)
    return f"{hours}h {rest}m" if hours else f"{rest}m"


def _time_text(moment, uses_24h):
    if uses_24h:
        return f"{moment.hour:02d}:{moment.minute:02d}"
    hour = moment.hour % 12 or 12
    return f"{hour}:{moment.minute:02d} {'AM' if moment.hour < 12 else 'PM'}"


def _ready(kind, short, long, **extra):
    content = {"state": "ready", "short": short, "long": long, "description": long,
               "link": LINKS[kind]}
    content.update(extra)
    return content


def _missing(kind, long=DASH, link=None):
    return {"state": "ready", "short": DASH, "long": long,
            "description": f"{LABELS[kind]} not available", "link": link or LINKS[kind]}


def _count_text(plan):
    exercises = plan.get("exercises", [])
    sets = sum(len(e.get("sets", [])) for e in exercises)
    word = lambda n, one, many: f"{n} {one if n == 1 else many}"
    return f"{word(len(exercises), 'exercise', 'exercises')}, {word(sets, 'set', 'sets')}"


def reference_content(case, platform=None):
    """Expected content per kind for `case`; `platform` is apple or wear (default: the case's)."""
    platform = platform or case.get("only") or "apple"
    data = case["input"]
    if "binding" not in data:
        return {k: {"state": "open_app", "short": "", "long": "Open BeyondRep",
                    "description": "Open BeyondRep", "link": "home"} for k in KINDS}
    now = _utc(case["now"])
    today = now.astimezone(ZoneInfo(case["zone"])).date().isoformat()
    health = data.get("health")
    health = health if health and health["local_date"] == today else {}
    device = data.get("device")
    device = device if device and device["local_date"] == today else {}
    plans = data.get("plans") or {}
    training = plans.get("training")
    out = {}

    session = data.get("session")
    active = bool(session) and now - _utc(session["started_at_utc"]) < SESSION_LIMIT

    readiness = health.get("readiness")
    if readiness:
        score = readiness["score"]
        word = BAND_WORDS[readiness["band"]]
        as_of = _time_text(_utc(health["as_of_utc"]).astimezone(ZoneInfo(case["zone"])),
                           case["uses_24h"])
        out["energy"] = _ready("energy", str(score), f"Energy {score} · {word}",
                               gauge={"value": score, "max": 100},
                               lines=[str(score), word, f"As of {as_of}"])
    else:
        out["energy"] = _missing("energy")

    if active:
        title = session["title"]
        out["next_workout"] = _ready("next_workout", "Resume", f"Resume · {title}",
                                     lines=["Resume", title])
        out["next_workout"]["link"] = "workout"
        out["train"] = _ready("train", "Resume", f"Resume · {title}")
        out["train"]["link"] = "workout"
    else:
        out["train"] = _ready("train", "Train", "Train")
        up_next = plans.get("today")
        if up_next and up_next["local_date"] == today:
            label = up_next["label"]
            position = (training or {}).get("next_position")
            length = (training or {}).get("round_length")
            lines = [label]
            if position is None:
                short, long = DASH, label
            else:
                short, long = f"{position}/{length}", f"{label} · {position} of {length}"
                lines.append(f"{position} of {length}")
            listed = [p for p in plans.get("plans", []) if p["plan_id"] == up_next["plan_id"]]
            if listed:
                lines.append(_count_text(listed[0]))
            out["next_workout"] = _ready("next_workout", short, long, lines=lines)
        elif up_next:
            out["next_workout"] = _missing("next_workout", "Open BeyondRep to update", "home")
        elif (training or {}).get("round_length") is not None:
            # A program is active but its Next workout did not reach the watch.
            out["next_workout"] = _missing("next_workout", link="train")
        else:
            out["next_workout"] = _missing("next_workout", "Choose a program in BeyondRep",
                                           "train")

    week = (training or {}).get("week")
    start = week and datetime.strptime(week["week_start_local_date"], "%Y-%m-%d").date()
    if week and today <= (start + timedelta(days=6)).isoformat():
        done, target = week["workouts_done"], week.get("target")
        if target is None:
            out["weekly"] = _ready("weekly", str(done), f"{done} this week",
                                   dots=week["day_counts"])
        else:
            out["weekly"] = _ready("weekly", f"{done}/{target}", f"{done} of {target} this week",
                                   gauge={"value": done, "max": target},
                                   dots=week["day_counts"])
    else:
        out["weekly"] = _missing("weekly")

    sleep = health.get("sleep")
    if sleep:
        minutes, score = sleep["asleep_minutes"], sleep.get("score")
    elif platform == "apple" and "asleep_minutes" in device:
        minutes, score = device["asleep_minutes"], None
    else:
        minutes = score = None
    if minutes is None:
        out["sleep"] = _missing("sleep")
    else:
        text = _sleep_text(minutes)
        lines = [text] + ([f"Sleep score {score}"] if score is not None else [])
        out["sleep"] = _ready("sleep", text, f"Slept {text}", lines=lines)

    def merged(key, device_key):
        if key in health:
            return health[key]
        return device.get(device_key) if platform == "apple" else None

    resting = merged("resting_hr_bpm", "resting_hr_bpm")
    out["resting_hr"] = (_ready("resting_hr", str(resting), f"Resting {resting} bpm")
                         if resting is not None else _missing("resting_hr"))
    hrv = merged("hrv_ms", "hrv_ms")
    out["hrv"] = (_ready("hrv", str(hrv), f"HRV {hrv} ms") if hrv is not None
                  else _missing("hrv"))
    steps = [v for v in (health.get("steps"), device.get("steps")) if v is not None]
    baseline = device.get("steps_baseline")
    if (len(steps) == 2 and baseline
            and baseline["phone_as_of_utc"] == health.get("as_of_utc")):
        phone, watch = steps
        steps = [watch, phone + max(0, watch - baseline["steps"])]
    out["steps"] = (_ready("steps", f"{max(steps):,}", f"{max(steps):,} steps") if steps
                    else _missing("steps"))
    kcal = health.get("active_energy_kcal")
    out["active_kcal"] = (_ready("active_kcal", str(kcal), f"{kcal} kcal") if kcal is not None
                          else _missing("active_kcal"))

    if training and training["local_date"] == today and training.get("recovery"):
        groups = training["recovery"]
        done = sum(1 for g in groups if g["recovered"])
        out["recovery"] = _ready(
            "recovery", f"{done}/{len(groups)}", f"{done} of {len(groups)} recovered",
            gauge={"value": done, "max": len(groups)}, groups=groups[:3],
            lines=[g["group"] for g in groups[:3]] + ["Estimated recovery"])
    elif training and training["local_date"] == today:
        out["recovery"] = _missing("recovery", "No muscle groups yet")
    else:
        out["recovery"] = _missing("recovery")
    return {kind: out[kind] for kind in KINDS}


def _envelope(case, kind, body):
    return {"schema_version": 1, "message_id": "77777777-3333-4333-8333-000000000099",
            "type": kind, "sent_at_utc": case["now"],
            "account_key": case["input"]["binding"]["account_key"], "body": body,
            "link_revision": 3}


class WatchComplicationCasesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        schema = load(LINK / "message.schema.json")
        Draft202012Validator.check_schema(schema)
        registry = Registry().with_resource(
            BASE + "contracts/workout_sync/v2/envelope.schema.json",
            Resource.from_contents(load(V2 / "envelope.schema.json")),
        )
        cls.validator = ContractValidator(
            schema, format_checker=format_checker(), registry=registry
        )
        cls.cases = [(p.name, load(p)) for p in sorted(CASES.glob("*.json"))]

    def test_at_least_eleven_cases(self):
        self.assertGreaterEqual(len(self.cases), 11)

    def test_every_case_validates(self):
        for name, case in self.cases:
            data = case["input"]
            if "binding" not in data and not ({"health", "plans"} & data.keys()):
                continue
            for key, kind in (("health", "health_snapshot"), ("plans", "plans_snapshot")):
                if key not in data:
                    continue
                with self.subTest(case=name, part=key):
                    message = _envelope(
                        {**case, "input": {"binding": {"account_key": ACCOUNT_KEY}}},
                        kind, data[key])
                    self.validator.validate(message)
                    self.assertEqual(cross_field_errors(message), [])

    def test_every_case_lists_all_kinds(self):
        for name, case in self.cases:
            with self.subTest(case=name):
                self.assertEqual(tuple(case["expected"]), KINDS)
                self.assertIn(case["only"] if "only" in case else "apple", ("apple", "wear"))
                self.assertIn(case["zone"], ("America/New_York", "America/Los_Angeles"))

    def test_reference_matches_expected(self):
        for name, case in self.cases:
            with self.subTest(case=name):
                self.assertEqual(reference_content(case), case["expected"])

    def test_watches_agree_unless_the_case_is_marked_only(self):
        for name, case in self.cases:
            if "only" in case:
                continue
            with self.subTest(case=name):
                self.assertEqual(reference_content(case, "apple"),
                                 reference_content(case, "wear"))

    def test_links_are_allowlisted(self):
        for name, case in self.cases:
            for kind, content in case["expected"].items():
                with self.subTest(case=name, kind=kind):
                    self.assertIn(content["link"], ALLOWED_LINKS)

    def test_strings_avoid_forbidden_wording(self):
        def strings(value):
            if isinstance(value, str):
                yield value
            elif isinstance(value, dict):
                for key in ("short", "long", "description", "lines"):
                    if key in value:
                        yield from strings(value[key])
                if "groups" in value:
                    for group in value["groups"]:
                        yield group["group"]
            elif isinstance(value, list):
                for item in value:
                    yield from strings(item)

        for name, case in self.cases:
            for kind, content in case["expected"].items():
                for text in strings(content):
                    for pattern in FORBIDDEN:
                        with self.subTest(case=name, kind=kind, text=text):
                            self.assertIsNone(pattern.search(text))

    def test_no_case_shows_zero_for_a_missing_value(self):
        sources = {"energy": ("health",), "sleep": ("health", "device"),
                   "resting_hr": ("health", "device"), "hrv": ("health", "device"),
                   "steps": ("health", "device"), "active_kcal": ("health",),
                   "weekly": ("plans",), "recovery": ("plans",)}
        for name, case in self.cases:
            for kind, keys in sources.items():
                if any(k in case["input"] for k in keys):
                    continue
                with self.subTest(case=name, kind=kind):
                    content = case["expected"][kind]
                    self.assertNotEqual(content["short"], "0")
                    self.assertNotIn("gauge", content)

    def test_signed_out_case_is_all_open_app(self):
        case = dict(self.cases)["signed_out.json"]
        self.assertTrue(all(c["state"] == "open_app" for c in case["expected"].values()))


if __name__ == "__main__":
    unittest.main()
