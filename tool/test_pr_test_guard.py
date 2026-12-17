"""Tests for tool/pr_test_guard.py, which flags PRs that weaken tests."""

from pathlib import Path
import subprocess
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pr_test_guard as guard  # noqa: E402


def diff(path, added=(), removed=(), status="modified"):
    old = "/dev/null" if status == "added" else f"a/{path}"
    new = "/dev/null" if status == "deleted" else f"b/{path}"
    lines = [f"diff --git a/{path} b/{path}"]
    if status == "deleted":
        lines.append("deleted file mode 100644")
    lines += [f"--- {old}", f"+++ {new}", "@@ -1,1 +1,1 @@"]
    lines += [f"-{line}" for line in removed]
    lines += [f"+{line}" for line in added]
    return "\n".join(lines) + "\n"


class FindingsTest(unittest.TestCase):
    def kinds(self, text):
        return sorted({f.kind for f in guard.findings(text)})

    def test_clean_change_has_no_findings(self):
        text = diff("apps/mobile/lib/a.dart", added=["final x = 1;"])
        text += diff("apps/mobile/test/a_test.dart", added=["expect(x, 1);"])
        self.assertEqual(guard.findings(text), [])

    def test_deleted_test_file(self):
        text = diff("apps/mobile/test/a_test.dart", removed=["test('x', () {});"], status="deleted")
        self.assertEqual(self.kinds(text), ["deleted test file"])

    def test_added_skips_in_each_language(self):
        cases = {
            "apps/mobile/test/a_test.dart": "  }, skip: true);",
            "apps/watch_os/Packages/P/Tests/T/ATests.swift": "throw XCTSkip(\"later\")",
            "apps/wear_os/app/src/test/java/a/ATest.kt": "@Ignore",
            "tool/test_a.py": "@unittest.skip('later')",
            "supabase/tests/a.test.sql": "select skip('later', 2);",
            "apps/website/scripts/a.test.mjs": "test.skip('x', () => {});",
        }
        for path, line in cases.items():
            with self.subTest(path=path):
                self.assertEqual(self.kinds(diff(path, added=[line])), ["added skip"])

    def test_a_skip_from_another_language_is_ignored(self):
        text = diff("apps/watch_os/Packages/P/Tests/T/ATests.swift", added=["// Fail, not skip: broken"])
        self.assertEqual(guard.findings(text), [])

    def test_skip_word_in_app_code_is_ignored(self):
        text = diff("apps/mobile/lib/a.dart", added=["final skip = true; // skip: later"])
        self.assertEqual(guard.findings(text), [])

    def test_lint_ignore_added_anywhere_in_dart(self):
        text = diff("apps/mobile/lib/a.dart", added=["// ignore: avoid_print"])
        text += diff("apps/mobile/test/a_test.dart", added=["// ignore_for_file: x"])
        self.assertEqual(self.kinds(text), ["added lint ignore"])

    def test_generated_dart_may_carry_lint_ignores(self):
        text = diff("apps/mobile/test/fixtures/old.g.dart", added=["// ignore_for_file: camel_case_types"])
        self.assertEqual(guard.findings(text), [])

    def test_fewer_assertions_in_a_test_file(self):
        text = diff(
            "apps/mobile/test/a_test.dart",
            removed=["expect(a, 1);", "expect(b, 2);"],
            added=["expect(a, 1);"],
        )
        self.assertEqual(self.kinds(text), ["fewer assertions"])

    def test_ci_config_changed_with_app_code(self):
        text = diff(".github/workflows/mobile_ci.yml", added=["  run: echo"])
        text += diff("apps/mobile/lib/a.dart", added=["final x = 1;"])
        self.assertEqual(self.kinds(text), ["CI changed with app code"])

    def test_ci_config_alone_is_fine(self):
        text = diff(".github/workflows/mobile_ci.yml", added=["  run: echo"])
        self.assertEqual(guard.findings(text), [])


class CommandLineTest(unittest.TestCase):
    SCRIPT = Path(__file__).resolve().parent / "pr_test_guard.py"

    def run_guard(self, text, *args):
        return subprocess.run(
            [sys.executable, "-I", str(self.SCRIPT), *args],
            input=text, capture_output=True, text=True, check=False,
        )

    def test_findings_fail_unless_approved(self):
        text = diff("tool/test_a.py", added=["@unittest.skip('x')"])
        failed = self.run_guard(text)
        self.assertEqual(failed.returncode, 1)
        self.assertIn("::error file=tool/test_a.py::", failed.stdout)
        self.assertIn("test-change-approved", failed.stdout)
        approved = self.run_guard(text, "--approved")
        self.assertEqual(approved.returncode, 0)
        self.assertIn("::warning file=tool/test_a.py::", approved.stdout)

    def test_clean_diff_passes(self):
        result = self.run_guard(diff("apps/mobile/lib/a.dart", added=["x;"]))
        self.assertEqual(result.returncode, 0)


class ReviewFindingsTest(unittest.TestCase):
    def kinds(self, text):
        return sorted({f.kind for f in guard.findings(text)})

    def rename(self, old, new):
        return (
            f"diff --git a/{old} b/{new}\nsimilarity index 100%\n"
            f"rename from {old}\nrename to {new}\n"
        )

    def test_test_moved_out_of_test_folder(self):
        text = self.rename("apps/mobile/test/a_test.dart", "apps/mobile/lib/a_test_old.dart")
        self.assertEqual(self.kinds(text), ["deleted test file"])

    def test_test_moved_within_tests_is_fine(self):
        text = self.rename("apps/mobile/test/a_test.dart", "apps/mobile/test/train/a_test.dart")
        self.assertEqual(guard.findings(text), [])

    def test_more_skip_and_focus_forms(self):
        cases = {
            "apps/mobile/test/a_test.dart": ["  solo: true,", "@Skip('later')"],
            "tool/test_a.py": ["pytest.skip('x')", "raise unittest.SkipTest('x')"],
            "apps/website/scripts/a.test.mjs": [
                "test.only('x', () => {});",
                "describe.only('x', () => {});",
                "xit('x', () => {});",
                "xdescribe('x', () => {});",
            ],
        }
        for path, lines in cases.items():
            for line in lines:
                with self.subTest(path=path, line=line):
                    self.assertEqual(self.kinds(diff(path, added=[line])), ["added skip"])

    def test_quoted_paths(self):
        text = (
            'diff --git "a/apps/mobile/test/\\303\\251_test.dart" "b/apps/mobile/test/\\303\\251_test.dart"\n'
            "deleted file mode 100644\n"
            '--- "a/apps/mobile/test/\\303\\251_test.dart"\n'
            "+++ /dev/null\n@@ -1 +0,0 @@\n-x\n"
        )
        self.assertEqual(self.kinds(text), ["deleted test file"])

    def test_annotation_text_is_escaped(self):
        self.assertEqual(guard.escape_data("a%b\r\nc"), "a%25b%0D%0Ac")
        self.assertEqual(guard.escape_property("a:b,c%"), "a%3Ab%2Cc%25")


class WorkflowTest(unittest.TestCase):
    WORKFLOW = Path(__file__).resolve().parents[1] / ".github" / "workflows" / "pr_guards.yml"

    def setUp(self):
        import re
        import yaml

        self.re = re
        self.text = self.WORKFLOW.read_text(encoding="utf-8")
        self.doc = yaml.safe_load(self.text)
        self.on = self.doc.get("on", self.doc.get(True))

    def test_runs_the_main_copy_so_a_pr_cannot_edit_its_own_guard(self):
        self.assertIn("pull_request_target", self.on)
        self.assertNotIn("pull_request", self.on)

    def test_never_checks_out_or_runs_pr_code(self):
        for marker in ("head.sha", "head.ref", "head_ref", "refs/pull/", "merge_commit_sha"):
            self.assertNotIn(marker, self.text)
        self.assertIn("application/vnd.github.diff", self.text)

    def test_read_only_token_and_no_secrets(self):
        self.assertEqual(self.doc["permissions"], {"contents": "read", "pull-requests": "read"})
        self.assertIsNone(self.re.search(r"\$\{\{\s*secrets\.", self.text))
        self.assertIsNone(self.re.search(r"\$\{\{\s*github\.event\.pull_request\.(body|title)", self.text))

    def test_label_does_not_carry_over_new_commits(self):
        approved = self.doc["jobs"]["test-guard"]["steps"][-1]["env"]["APPROVED"]
        self.assertIn("github.event.action != 'synchronize'", approved)

    def test_check_name(self):
        self.assertEqual(self.doc["jobs"]["test-guard"]["name"], "test-guard")


if __name__ == "__main__":
    unittest.main()
