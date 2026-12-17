"""Guard rails for what the GitHub Actions workflows build, and when."""

from pathlib import Path
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
WORKFLOWS = ROOT / ".github" / "workflows"


def load(name):
    document = yaml.safe_load((WORKFLOWS / name).read_text(encoding="utf-8"))
    # PyYAML reads the bare key `on` as the boolean True.
    document["on"] = document.pop(True, document.get("on"))
    return document


def filters(document):
    step = next(
        s
        for s in document["jobs"]["changes"]["steps"]
        if s.get("id") == "filter"
    )
    return yaml.safe_load(step["with"]["filters"])


class IosBuildCoverageTest(unittest.TestCase):
    def test_plugin_changes_run_the_ios_build(self):
        ios = filters(load("watchos_smoke.yml"))["ios"]
        self.assertIn("apps/mobile/pubspec.yaml", ios)
        self.assertIn("apps/mobile/pubspec.lock", ios)

    def test_main_runs_the_full_ios_and_watch_builds(self):
        document = load("watchos_smoke.yml")
        self.assertEqual(document["on"]["push"]["branches"], ["main"])
        # The changes job only runs on PRs; when it is skipped both macOS
        # jobs must still run, which their `!= 'success'` condition gives.
        self.assertEqual(
            document["jobs"]["changes"]["if"], "github.event_name == 'pull_request'"
        )
        for job in ("watch", "ios-with-watch"):
            self.assertIn("needs.changes.result != 'success'", document["jobs"][job]["if"])


if __name__ == "__main__":
    unittest.main()
