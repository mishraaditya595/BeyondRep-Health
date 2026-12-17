"""Security policy and issue forms that outside contributors rely on."""

from pathlib import Path
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
TEMPLATES = ROOT / ".github" / "ISSUE_TEMPLATE"
ADVISORY_URL = "https://github.com/mishraaditya595/BeyondRep-Health/security/advisories/new"


class SecurityPolicyTest(unittest.TestCase):
    def test_security_policy_points_to_private_reporting(self):
        text = (ROOT / "SECURITY.md").read_text(encoding="utf-8")
        self.assertIn(ADVISORY_URL, text)
        self.assertIn("Don't open a public issue", text)


class IssueFormTest(unittest.TestCase):
    def test_blank_issues_are_off_and_security_goes_private(self):
        config = yaml.safe_load((TEMPLATES / "config.yml").read_text(encoding="utf-8"))
        self.assertIs(config["blank_issues_enabled"], False)
        self.assertIn(ADVISORY_URL, [link["url"] for link in config["contact_links"]])

    def test_forms_are_valid(self):
        forms = sorted(p for p in TEMPLATES.glob("*.yml") if p.name != "config.yml")
        self.assertEqual([p.name for p in forms], ["bug_report.yml", "feature_request.yml"])
        for form in forms:
            with self.subTest(form=form.name):
                doc = yaml.safe_load(form.read_text(encoding="utf-8"))
                for key in ("name", "description", "body"):
                    self.assertIn(key, doc)
                ids = [item["id"] for item in doc["body"] if "id" in item]
                self.assertEqual(len(ids), len(set(ids)), "field ids must be unique")
                for item in doc["body"]:
                    self.assertIn(item["type"], {"markdown", "textarea", "input", "dropdown", "checkboxes"})

    def test_bug_form_asks_for_platform_and_steps(self):
        doc = yaml.safe_load((TEMPLATES / "bug_report.yml").read_text(encoding="utf-8"))
        ids = {item.get("id") for item in doc["body"]}
        self.assertTrue({"platform", "steps", "expected", "actual"} <= ids)


class CodeownersTest(unittest.TestCase):
    def test_comment_does_not_claim_a_rule_that_is_not_set(self):
        # The "Protect Main" ruleset does not require code owner review, so the
        # file must not say it does. Update this test if the rule is turned on.
        text = (ROOT / ".github" / "CODEOWNERS").read_text(encoding="utf-8")
        self.assertNotIn("Branch rules require a code owner", text)


if __name__ == "__main__":
    unittest.main()
