#!/usr/bin/env python3
"""Flag pull requests that weaken tests.

Reads a unified diff (`git diff BASE HEAD`) on stdin and reports:
deleted test files, newly added skips, newly added Dart lint ignores, test
files that lose assertions, and CI configuration changed in the same PR as
app code. Exits 1 when anything is found, unless --approved is given (the
maintainer added the `test-change-approved` label), in which case findings
are printed as warnings and it exits 0.

Standard library only, so CI can run it with `python3 -I`.
"""

from dataclasses import dataclass
import os
import re
import sys

APPROVAL_LABEL = "test-change-approved"

TEST_PATH = re.compile(
    r"(^|/)(test|tests|src/test|src/androidTest)/"
    r"|Tests/"
    r"|_test\.(dart|ts)$"
    r"|Tests?\.(swift|kt)$"
    r"|(^|/)test_[^/]*\.py$"
    r"|\.test\.(sql|mjs|js|ts)$"
)

SKIPS = {
    ".dart": re.compile(r"\bskip\s*:|\bsolo\s*:|@Skip\("),   # skip:, solo: (focus), @Skip
    ".swift": re.compile(r"XCTSkip"),
    ".kt": re.compile(r"@(Ignore|Disabled)\b"),
    ".py": re.compile(r"unittest\.skip|\.skipTest\(|pytest\.mark\.skip|pytest\.skip\(|\bSkipTest\b"),
    ".sql": re.compile(r"\bskip\s*\("),                     # pgTAP skip(...)
    # .only focuses one test and silently skips the rest.
    ".mjs": re.compile(
        r"\b(test|it|describe)\.(skip|todo|only)\s*\(|\{\s*(skip|only)\s*:|\bx(it|describe)\s*\("
    ),
}
SKIPS[".js"] = SKIPS[".ts"] = SKIPS[".mjs"]


def skip_pattern(path):
    return SKIPS.get(os.path.splitext(path)[1])


LINT_IGNORE = re.compile(r"//\s*ignore(_for_file)?\s*:")

ASSERTION = re.compile(
    r"\b(expect|expectLater|XCTAssert\w*|XCTUnwrap|assert\w*|self\.assert\w+"
    r"|ok|is|isnt|throws_ok|lives_ok|results_eq|has_table|policy_cmd_is)\s*\("
)

CI_CONFIG = re.compile(
    r"^(\.github/|codemagic\.yaml$|\.semgrepignore$|tool/requirements-ci\.txt$"
    r"|tool/pr_test_guard\.py$|tool/pr_merge_guards\.py$|(apps/[^/]+/)?analysis_options\.yaml$"
    r"|(apps/[^/]+/)?dart_test\.yaml$|scripts/codemagic_)"
)
APP_CODE = re.compile(r"^(apps|supabase|contracts|packages)/")


@dataclass(frozen=True)
class Finding:
    path: str
    kind: str
    detail: str


@dataclass
class FileDiff:
    path: str
    deleted: bool = False
    renamed_from: str = None
    added: list = None
    removed: list = None

    def __post_init__(self):
        self.added = []
        self.removed = []


def _strip_path(raw, prefix):
    raw = raw.strip()
    if raw.startswith('"') and raw.endswith('"'):
        raw = raw[1:-1]
    return raw[len(prefix):] if raw.startswith(prefix) else raw


def parse(text):
    files = []
    current = None
    in_hunk = False
    for line in text.splitlines():
        if line.startswith("diff --git "):
            match = re.match(r'diff --git "?a/(.+?)"? "?b/(.+?)"?$', line)
            current = FileDiff(path=match.group(2) if match else line.split()[-1])
            files.append(current)
            in_hunk = False
        elif current is None:
            continue
        elif line.startswith("deleted file mode"):
            current.deleted = True
        elif line.startswith("rename from ") and not in_hunk:
            current.renamed_from = _strip_path(line[len("rename from "):], "")
        elif line.startswith("rename to ") and not in_hunk:
            current.path = _strip_path(line[len("rename to "):], "")
        elif line.startswith("--- ") and not in_hunk:
            if line != "--- /dev/null" and current.deleted:
                current.path = _strip_path(line[4:], "a/")
        elif line.startswith("+++ ") and not in_hunk:
            if line != "+++ /dev/null":
                current.path = _strip_path(line[4:], "b/")
        elif line.startswith("@@"):
            in_hunk = True
        elif in_hunk and line.startswith("+"):
            current.added.append(line[1:])
        elif in_hunk and line.startswith("-"):
            current.removed.append(line[1:])
    return files


# This guard's own tests quote skip markers as sample input.
SELF_TEST = "tool/test_pr_test_guard.py"


def is_test(path):
    return path != SELF_TEST and bool(TEST_PATH.search(path))


def findings(text):
    files = parse(text)
    found = []
    for f in files:
        if f.renamed_from and is_test(f.renamed_from) and not is_test(f.path):
            found.append(
                Finding(f.renamed_from, "deleted test file", f"moved out of the tests to {f.path}")
            )
            continue
        if is_test(f.path):
            if f.deleted:
                found.append(Finding(f.path, "deleted test file", "a whole test file is removed"))
                continue
            pattern = skip_pattern(f.path)
            for line in f.added if pattern else ():
                if pattern.search(line):
                    found.append(Finding(f.path, "added skip", line.strip()[:120]))
            before = sum(len(ASSERTION.findall(line)) for line in f.removed)
            after = sum(len(ASSERTION.findall(line)) for line in f.added)
            if before > after:
                found.append(
                    Finding(f.path, "fewer assertions", f"{before} assertions removed, {after} added")
                )
        if f.path.endswith(".dart") and not f.path.endswith(".g.dart"):
            for line in f.added:
                if LINT_IGNORE.search(line):
                    found.append(Finding(f.path, "added lint ignore", line.strip()[:120]))
    ci = [f.path for f in files if CI_CONFIG.search(f.path)]
    app = [f.path for f in files if APP_CODE.search(f.path) and not is_test(f.path) and not CI_CONFIG.search(f.path)]
    if ci and app:
        for path in ci:
            found.append(
                Finding(path, "CI changed with app code", "CI or lint settings change in the same PR as app code")
            )
    return found


def escape_data(text):
    """Escape text for the message part of a ::workflow command::."""
    return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def escape_property(text):
    """Escape text for a property such as file= in a ::workflow command::."""
    return escape_data(text).replace(":", "%3A").replace(",", "%2C")


def main(argv):
    approved = "--approved" in argv
    found = findings(sys.stdin.read())
    level = "warning" if approved else "error"
    for f in found:
        print(f"::{level} file={escape_property(f.path)}::{escape_data(f.kind + ': ' + f.detail)}")
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary and found:
        with open(summary, "a", encoding="utf-8") as out:
            out.write("### Test changes to look at\n\n| File | What | Detail |\n| --- | --- | --- |\n")
            for f in found:
                detail = f.detail.replace("|", "\\|").replace("`", "'")
                path = f.path.replace("|", "\\|").replace("`", "'")
                out.write(f"| `{path}` | {f.kind} | `{detail}` |\n")
    if not found:
        print("No weakened tests found.")
        return 0
    if approved:
        print(f"{len(found)} finding(s), accepted by the {APPROVAL_LABEL} label.")
        return 0
    print(
        f"{len(found)} finding(s). If each change is intended, the maintainer adds the "
        f"{APPROVAL_LABEL} label to the PR. The label doesn't carry over new commits: "
        "after reviewing them, remove it and add it again."
    )
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
