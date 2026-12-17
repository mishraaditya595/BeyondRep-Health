"""The website check runs on every PR so it can be required in branch rules."""

from pathlib import Path
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github" / "workflows" / "website_ci.yml"


class WebsiteWorkflowTest(unittest.TestCase):
    def setUp(self):
        self.doc = yaml.safe_load(WORKFLOW.read_text(encoding="utf-8"))
        self.on = self.doc.get("on", self.doc.get(True))

    def test_trigger_has_no_path_filter(self):
        # A path filter on the trigger means the check never reports on other
        # PRs, and a required check that never reports blocks the merge.
        self.assertIsNone(self.on["pull_request"])
        self.assertNotIn("paths", self.on["push"])

    def test_changes_job_detects_website_paths(self):
        changes = self.doc["jobs"]["changes"]
        self.assertIn("website", changes["outputs"])
        filters = changes["steps"][-1]["with"]["filters"]
        self.assertIn("apps/website/**", filters)
        self.assertIn(".github/workflows/website_ci.yml", filters)

    def test_build_fails_closed(self):
        build = self.doc["jobs"]["build"]
        self.assertEqual(build["needs"], "changes")
        condition = " ".join(build["if"].split())
        self.assertIn("!cancelled()", condition)
        self.assertIn("github.event_name == 'push'", condition)
        self.assertIn("needs.changes.result != 'success'", condition)
        self.assertIn("needs.changes.outputs.website == 'true'", condition)


if __name__ == "__main__":
    unittest.main()
