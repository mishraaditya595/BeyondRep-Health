"""Dependabot watches every package manager, and PRs get a dependency review."""

from pathlib import Path
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
DEPENDABOT = ROOT / ".github" / "dependabot.yml"
REVIEW = ROOT / ".github" / "workflows" / "dependency_review.yml"


def _on(doc):
    # PyYAML reads the bare key `on` as True.
    return doc.get("on", doc.get(True))


class DependabotEcosystemTest(unittest.TestCase):
    def setUp(self):
        self.updates = yaml.safe_load(DEPENDABOT.read_text(encoding="utf-8"))["updates"]

    def _watched(self):
        return {(u["package-ecosystem"], u.get("directory")) for u in self.updates}

    def test_every_package_manager_is_watched(self):
        expected = {
            ("github-actions", "/"),
            ("pub", "/apps/mobile"),
            ("npm", "/apps/website"),
            ("gradle", "/apps/mobile/android"),
            ("gradle", "/apps/wear_os"),
            ("pip", "/tool"),
        }
        self.assertTrue(expected <= self._watched(), expected - self._watched())

    def test_watched_directories_exist(self):
        for ecosystem, directory in self._watched():
            with self.subTest(ecosystem=ecosystem, directory=directory):
                self.assertTrue((ROOT / directory.lstrip("/")).is_dir())

    def test_each_entry_limits_open_prs(self):
        for update in self.updates:
            with self.subTest(ecosystem=update["package-ecosystem"], directory=update["directory"]):
                self.assertIn("open-pull-requests-limit", update)
                self.assertLessEqual(update["open-pull-requests-limit"], 5)


class DependencyReviewWorkflowTest(unittest.TestCase):
    def setUp(self):
        self.text = REVIEW.read_text(encoding="utf-8")
        self.doc = yaml.safe_load(self.text)

    def test_runs_on_pull_request_not_pull_request_target(self):
        on = _on(self.doc)
        self.assertIn("pull_request", on)
        self.assertNotIn("pull_request_target", on)

    def test_read_only_token(self):
        self.assertEqual(self.doc["permissions"], {"contents": "read"})

    def test_job_runs_dependency_review_and_fails_on_high(self):
        steps = self.doc["jobs"]["dependency-review"]["steps"]
        review = [s for s in steps if "dependency-review-action" in s.get("uses", "")]
        self.assertEqual(len(review), 1)
        self.assertEqual(review[0]["with"]["fail-on-severity"], "high")

    def test_job_has_stable_check_name(self):
        self.assertEqual(self.doc["jobs"]["dependency-review"]["name"], "dependency-review")


if __name__ == "__main__":
    unittest.main()
