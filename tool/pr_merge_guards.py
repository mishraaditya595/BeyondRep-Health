"""Merge-order and restricted-area checks for pull requests.

Run by .github/workflows/pr_merge_guards.yml on `pull_request_target`, so the
code here always comes from `main` and a PR cannot change the check that
judges it. It reads only the event payload and GitHub's API; it never checks
out or runs code from the PR.

1. Merge order: if the PR body says it depends on, or must merge after, other
   PRs (#N), the check fails while any of them is still open or was closed
   without merging.
2. Restricted areas: a PR from a fork that touches sync, accounts, storage,
   the database, contracts, CI or the agent rules fails until a maintainer
   adds the `maintainer-approved` label.

Standard library only.
"""

from __future__ import annotations

import json
import os
import re
import sys
import urllib.error
import urllib.request

APPROVAL_LABEL = "maintainer-approved"

RESTRICTED_PREFIXES = (
    "supabase/",
    "contracts/",
    ".github/",
    "docs/adr/",
    "tool/",
    "apps/mobile/lib/features/sync/",
    "apps/mobile/lib/features/account/",
    "apps/mobile/lib/core/storage/",
)
RESTRICTED_FILES = (
    "codemagic.yaml",
    "apps/mobile/lib/objectbox-model.json",
    "LICENSE",
)
RESTRICTED_NAMES = ("AGENTS.md", "CLAUDE.md")

_PHRASE = re.compile(r"depends\s+on|merge\s+after", re.IGNORECASE)
# Skips cross-repo references such as other-repo#5.
_NUMBER = re.compile(r"(?<![\w/.-])#(\d+)\b")


def parse_dependencies(body: str | None) -> list[int]:
    """PR numbers named on a line that says 'depends on' or 'merge after'."""
    found: list[int] = []
    for line in (body or "").splitlines():
        match = _PHRASE.search(line)
        if not match:
            continue
        for number in _NUMBER.findall(line[match.start():]):
            if int(number) not in found:
                found.append(int(number))
    return found


def restricted_paths(files: list[str]) -> list[str]:
    hits = []
    for path in files:
        name = path.rsplit("/", 1)[-1]
        if path.startswith(RESTRICTED_PREFIXES) or path in RESTRICTED_FILES or name in RESTRICTED_NAMES:
            hits.append(path)
    return hits


def evaluate(event: dict, pr_state, pr_files) -> list[str]:
    """Return one message per problem. An empty list means the PR passes."""
    pr = event["pull_request"]
    problems: list[str] = []

    for number in parse_dependencies(pr.get("body")):
        if number == pr["number"]:
            continue
        state = pr_state(number)
        if state is None:
            problems.append(
                f"#{number} is not a pull request in this repo. "
                "Update the Merge order line in the description."
            )
            continue
        if state.get("merged"):
            continue
        if state.get("state") == "closed":
            problems.append(
                f"This PR depends on #{number}, which was closed without merging. "
                "Update the Merge order line in the description."
            )
        else:
            problems.append(f"This PR must merge after #{number}, which is still open.")

    is_fork = pr["head"]["repo"] is None or (
        pr["head"]["repo"]["full_name"] != pr["base"]["repo"]["full_name"]
    )
    labels = {label["name"] for label in pr.get("labels", [])}
    # The label covers the commits a maintainer reviewed, not ones pushed later.
    approved = APPROVAL_LABEL in labels and event.get("action") != "synchronize"
    if is_fork and not approved:
        hits = restricted_paths(pr_files())
        if hits and APPROVAL_LABEL in labels:
            problems.append(
                "New commits were pushed after this fork PR was approved, and it changes "
                f"restricted areas. After reviewing them, remove the `{APPROVAL_LABEL}` "
                "label and add it again."
            )
        elif hits:
            listed = ", ".join(hits[:20]) + (" and more" if len(hits) > 20 else "")
            problems.append(
                "This PR comes from a fork and changes restricted areas: "
                f"{listed}. A maintainer needs to review these and add the "
                f"`{APPROVAL_LABEL}` label."
            )
    return problems


def escape_data(text: str) -> str:
    """Escape text for the message part of a ::workflow command::."""
    return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def _api(path: str):
    request = urllib.request.Request(
        f"https://api.github.com{path}",
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}",
            "X-GitHub-Api-Version": "2022-11-28",
        },
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def main() -> int:
    with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as handle:
        event = json.load(handle)
    repo = event["repository"]["full_name"]
    number = event["pull_request"]["number"]

    def pr_state(n: int) -> dict | None:
        try:
            return _api(f"/repos/{repo}/pulls/{n}")
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return None
            raise

    def pr_files() -> list[str]:
        files: list[str] = []
        for page in range(1, 31):  # GitHub lists at most 3,000 files.
            batch = _api(f"/repos/{repo}/pulls/{number}/files?per_page=100&page={page}")
            files.extend(item["filename"] for item in batch)
            files.extend(item["previous_filename"] for item in batch if item.get("previous_filename"))
            if len(batch) < 100:
                break
        return files

    problems = evaluate(event, pr_state, pr_files)
    for problem in problems:
        print(f"::error title=Merge guard::{escape_data(problem)}")
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as handle:
            if problems:
                safe = [p.replace("\r", " ").replace("\n", " ") for p in problems]
                handle.write("## Merge guards\n\n" + "\n".join(f"- {p}" for p in safe) + "\n")
            else:
                handle.write("## Merge guards\n\nNo open dependencies and no unapproved restricted changes.\n")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
