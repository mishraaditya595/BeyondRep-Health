"""Tests for tool/pr_merge_guards.py and the workflow that runs it."""

from pathlib import Path
import re
import sys
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tool"))

import pr_merge_guards as guards  # noqa: E402

WORKFLOW = ROOT / ".github" / "workflows" / "pr_merge_guards.yml"


class ParseDependenciesTest(unittest.TestCase):
    def test_template_line_with_numbers(self):
        body = "## Merge order\nDepends on or must merge after: #204, #205\n"
        self.assertEqual(guards.parse_dependencies(body), [204, 205])

    def test_template_placeholder_and_none(self):
        self.assertEqual(guards.parse_dependencies("Depends on or must merge after: #\n"), [])
        self.assertEqual(guards.parse_dependencies("Depends on or must merge after: none.\n"), [])
        self.assertEqual(guards.parse_dependencies(None), [])

    def test_free_form_phrases(self):
        body = "This depends on #12.\nMerge after #13 lands.\nRelated to #99."
        self.assertEqual(guards.parse_dependencies(body), [12, 13])

    def test_numbers_in_other_sections_are_ignored(self):
        body = "Fixes #50\nDepends on or must merge after: none\nSee #51 for context."
        self.assertEqual(guards.parse_dependencies(body), [])

    def test_duplicates_removed(self):
        self.assertEqual(guards.parse_dependencies("Depends on #7 and #7"), [7])


class RestrictedPathsTest(unittest.TestCase):
    def test_restricted_areas(self):
        files = [
            "supabase/migrations/1.sql",
            "apps/mobile/lib/features/sync/engine.dart",
            "apps/mobile/lib/features/account/delete.dart",
            "apps/mobile/lib/core/storage/box.dart",
            "apps/mobile/lib/objectbox-model.json",
            "contracts/schema.json",
            ".github/workflows/mobile_ci.yml",
            "codemagic.yaml",
            "docs/adr/0001.md",
            "AGENTS.md",
            "tool/pr_merge_guards.py",
        ]
        self.assertEqual(guards.restricted_paths(files), files)

    def test_ordinary_paths_are_not_restricted(self):
        files = [
            "apps/mobile/lib/features/train/rest_timer.dart",
            "apps/website/src/pages/index.astro",
            "docs/ROADMAP.md",
            "apps/mobile/lib/features/syncing_banner.dart",
        ]
        self.assertEqual(guards.restricted_paths(files), [])


class EvaluateTest(unittest.TestCase):
    def _event(self, body="", fork=False, labels=()):
        base = "owner/repo"
        return {
            "pull_request": {
                "number": 300,
                "body": body,
                "labels": [{"name": n} for n in labels],
                "head": {"repo": {"full_name": "someone/repo" if fork else base}},
                "base": {"repo": {"full_name": base}},
            },
            "repository": {"full_name": base},
        }

    def test_open_dependency_fails(self):
        problems = guards.evaluate(
            self._event("Depends on #204"),
            pr_state=lambda n: {"state": "open", "merged": False},
            pr_files=lambda: [],
        )
        self.assertEqual(len(problems), 1)
        self.assertIn("#204", problems[0])

    def test_merged_dependency_passes(self):
        problems = guards.evaluate(
            self._event("Depends on #204"),
            pr_state=lambda n: {"state": "closed", "merged": True},
            pr_files=lambda: [],
        )
        self.assertEqual(problems, [])

    def test_closed_unmerged_dependency_fails(self):
        problems = guards.evaluate(
            self._event("Depends on #204"),
            pr_state=lambda n: {"state": "closed", "merged": False},
            pr_files=lambda: [],
        )
        self.assertIn("closed without merging", problems[0])

    def test_same_repo_pr_may_touch_restricted_paths(self):
        problems = guards.evaluate(
            self._event(), pr_state=None, pr_files=lambda: ["supabase/x.sql"]
        )
        self.assertEqual(problems, [])

    def test_fork_pr_touching_restricted_paths_fails(self):
        problems = guards.evaluate(
            self._event(fork=True), pr_state=None, pr_files=lambda: ["supabase/x.sql", "README.md"]
        )
        self.assertEqual(len(problems), 1)
        self.assertIn("supabase/x.sql", problems[0])
        self.assertIn(guards.APPROVAL_LABEL, problems[0])

    def test_fork_pr_with_label_passes(self):
        problems = guards.evaluate(
            self._event(fork=True, labels=[guards.APPROVAL_LABEL]),
            pr_state=None,
            pr_files=lambda: ["supabase/x.sql"],
        )
        self.assertEqual(problems, [])


class WorkflowTest(unittest.TestCase):
    def setUp(self):
        self.text = WORKFLOW.read_text(encoding="utf-8")
        self.doc = yaml.safe_load(self.text)
        self.on = self.doc.get("on", self.doc.get(True))

    def test_runs_base_branch_code_so_a_pr_cannot_edit_its_own_guard(self):
        self.assertIn("pull_request_target", self.on)
        self.assertNotIn("pull_request", self.on)
        types = set(self.on["pull_request_target"]["types"])
        self.assertTrue({"opened", "edited", "synchronize", "reopened", "labeled", "unlabeled"} <= types)

    def test_never_checks_out_or_runs_pr_code(self):
        for marker in ("head.sha", "head.ref", "head_ref", "refs/pull/", "merge_commit_sha"):
            self.assertNotIn(marker, self.text)

    def test_read_only_token_and_no_secrets(self):
        self.assertEqual(self.doc["permissions"], {"contents": "read", "pull-requests": "read"})
        self.assertIsNone(re.search(r"\$\{\{\s*secrets\.", self.text))

    def test_pr_text_is_never_interpolated_into_a_script(self):
        self.assertIsNone(re.search(r"\$\{\{\s*github\.event\.pull_request\.(body|title)", self.text))

    def test_check_name(self):
        self.assertEqual(self.doc["jobs"]["merge-guards"]["name"], "merge-guards")


class ReviewFindingsTest(unittest.TestCase):
    def _event(self, body="", fork=False, labels=(), action="opened"):
        return {
            "action": action,
            "pull_request": {
                "number": 300,
                "body": body,
                "labels": [{"name": n} for n in labels],
                "head": {"repo": {"full_name": "someone/repo" if fork else "owner/repo"}},
                "base": {"repo": {"full_name": "owner/repo"}},
            },
            "repository": {"full_name": "owner/repo"},
        }

    def test_cross_repo_references_are_ignored(self):
        body = "Depends on or must merge after: none, see northstar-health#5 and owner/repo#6"
        self.assertEqual(guards.parse_dependencies(body), [])

    def test_number_that_is_not_a_pull_request(self):
        problems = guards.evaluate(
            self._event("Depends on #83"), pr_state=lambda n: None, pr_files=lambda: []
        )
        self.assertEqual(len(problems), 1)
        self.assertIn("#83 is not a pull request", problems[0])

    def test_label_does_not_cover_new_commits(self):
        problems = guards.evaluate(
            self._event(fork=True, labels=[guards.APPROVAL_LABEL], action="synchronize"),
            pr_state=None,
            pr_files=lambda: ["supabase/x.sql"],
        )
        self.assertEqual(len(problems), 1)
        self.assertIn("add it again", problems[0])

    def test_annotation_text_is_escaped(self):
        self.assertEqual(guards.escape_data("a%b\r\nc"), "a%25b%0D%0Ac")


if __name__ == "__main__":
    unittest.main()
