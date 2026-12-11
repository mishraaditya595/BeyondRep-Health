"""Gates of scripts/codemagic_supabase_storage.sh (exercise images job)."""
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "scripts" / "codemagic_supabase_storage.sh"
REF = "abcdefghijklmnopqrst"
SHA = "a" * 40
HEAD = subprocess.run(
    ["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True
).stdout.strip()


class StorageJobTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        temp = Path(tmp.name)
        self.log = temp / "calls.log"
        stub = temp / "py"
        stub.write_text(
            "#!/usr/bin/env bash\necho \"$@\" >> \"$NS_LOG\"\n", encoding="utf-8"
        )
        stub.chmod(0o700)
        npx = temp / "npx"
        npx.write_text(
            "#!/usr/bin/env bash\necho \"npx $@\" >> \"$NS_LOG\"\n"
            "echo '[{\"name\":\"service_role\",\"api_key\":\"synthetic-key\"}]'\n",
            encoding="utf-8",
        )
        npx.chmod(0o700)
        self.env = {
            **os.environ,
            "PATH": f"{temp}{os.pathsep}{os.environ['PATH']}",
            "NS_PYTHON": str(stub),
            "NS_LOG": str(self.log),
            "CM_TRIGGER_SOURCE": "api",
            "CM_BRANCH": "main",
            "CM_BUILD_STARTED_BY": "maintainer@example.invalid",
            "SUPABASE_ACCESS_TOKEN": "synthetic-access-token",
            "SUPABASE_PROJECT_ID": REF,
            "NS_SUPABASE_ACTION": "preview",
            "NS_SUPABASE_CONFIRM_PROJECT_ID": "NOT_SET",
            "NS_SUPABASE_CONFIRM_COMMIT_SHA": "NOT_SET",
            "NS_FEDB_SHA": SHA,
        }

    def run_job(self, **override):
        env = {**self.env, **override}
        result = subprocess.run(
            ["bash", str(SCRIPT)], cwd=ROOT, env=env,
            capture_output=True, text=True, timeout=20, check=False,
        )
        out = result.stdout + result.stderr
        self.assertNotIn("synthetic-key", out)
        self.assertNotIn("synthetic-access-token", out)
        return result

    def calls(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def test_preview_builds_but_never_uploads(self):
        r = self.run_job()
        self.assertEqual(r.returncode, 0, r.stderr)
        joined = "\n".join(self.calls())
        self.assertIn("exercise_images_build.py build --fedb-sha " + SHA, joined)
        self.assertNotIn("upload", joined)
        self.assertNotIn("npx", joined)

    def test_deploy_uploads_with_confirmations(self):
        r = self.run_job(
            NS_SUPABASE_ACTION="deploy",
            NS_SUPABASE_CONFIRM_PROJECT_ID=REF,
            NS_SUPABASE_CONFIRM_COMMIT_SHA=HEAD,
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("exercise_images_build.py upload", "\n".join(self.calls()))

    def test_gates_block_before_any_call(self):
        cases = [
            {"CM_TRIGGER_SOURCE": "push"},
            {"CM_BRANCH": "feature"},
            {"NS_SUPABASE_ACTION": "other"},
            {"NS_FEDB_SHA": "main"},
            {"SUPABASE_PROJECT_ID": "short"},
            {"NS_SUPABASE_ACTION": "deploy"},
            {"NS_SUPABASE_ACTION": "deploy", "NS_SUPABASE_CONFIRM_PROJECT_ID": "0" * 20,
             "NS_SUPABASE_CONFIRM_COMMIT_SHA": HEAD},
            {"NS_SUPABASE_ACTION": "deploy", "NS_SUPABASE_CONFIRM_PROJECT_ID": REF,
             "NS_SUPABASE_CONFIRM_COMMIT_SHA": "0" * 40},
        ]
        for case in cases:
            with self.subTest(case=case):
                if self.log.exists():
                    self.log.unlink()
                r = self.run_job(**case)
                self.assertNotEqual(r.returncode, 0)
                self.assertEqual(self.calls(), [])


if __name__ == "__main__":
    unittest.main()
