"""Guard rails for the Semgrep workflow: fork PRs are scanned too."""

from pathlib import Path
import re
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github" / "workflows" / "semgrep.yml"
DIGEST = re.compile(r"^semgrep/semgrep:[0-9.]+@sha256:[0-9a-f]{64}$")


def jobs():
    return yaml.safe_load(WORKFLOW.read_text(encoding="utf-8"))["jobs"]


class SemgrepWorkflowTest(unittest.TestCase):
    def test_every_semgrep_container_is_pinned_by_digest(self):
        for name, job in jobs().items():
            with self.subTest(job=name):
                self.assertRegex(job["container"]["image"], DIGEST)

    def test_fork_prs_get_a_scan_without_secrets(self):
        job = jobs()["semgrep-fork"]
        self.assertEqual(job["name"], "semgrep/fork")
        condition = " ".join(job["if"].split())
        self.assertIn("github.event_name == 'pull_request'", condition)
        self.assertIn(
            "github.event.pull_request.head.repo.full_name != github.repository", condition
        )
        self.assertNotIn("secrets.", str(job))
        script = "\n".join(step.get("run", "") for step in job["steps"])
        self.assertIn("semgrep scan", script)
        self.assertIn("--baseline-commit", script)
        self.assertIn("--metrics=off", script)
        self.assertIn("--error", script)
        self.assertEqual(job["steps"][0]["with"]["fetch-depth"], 2)

    def test_same_repo_scan_still_skips_forks(self):
        condition = " ".join(jobs()["semgrep"]["if"].split())
        self.assertIn(
            "github.event.pull_request.head.repo.full_name == github.repository", condition
        )


if __name__ == "__main__":
    unittest.main()
