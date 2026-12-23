#!/usr/bin/env python3
"""Find the pull request run that already proved the tree of a push to main.

Usage: tree-proof.py BASE    (run from the repository root, GH_REPO set)

A push run on main re-tests a tree that a pull request run (or a train)
already tested. Each pull request run into main uploads an empty artifact
named `ci-tree-<tree>`, the tree of the merge commit it checked out (the
tree it tested, which is not always its head's tree). This script looks up
the artifact for HEAD's tree and prints `run=<id>` for $GITHUB_OUTPUT when
the run that uploaded it is a proof:

  * a CI run (.github/workflows/ci.yml) on a pull request, completed and
    successful, whose head is this repository, not a fork;
  * a full run: the unit tests, every UI shard and the Calendar and Chat
    UI jobs ran and passed on the macOS runner label, and no job ended
    other than passed or skipped;
  * it ran main's workflow: its head commit has the same .github/ tree as
    its merge base with HEAD, a commit on HEAD's first-parent line. A pull
    request run uses the .github/ of the merge commit it tests, so a branch
    that changed .github/ runs its own workflow, which could upload a
    `ci-tree-` record for any tree and name trivial jobs like the macOS
    ones. One that did not runs main's, which records the merge commit's
    tree, .github/ included: the record matching HEAD's tree then means the
    run tested HEAD's .github/ too, also for a branch cut before a .github/
    change on main.

It prints nothing, so the macOS jobs run, when BASE (the last commit whose
run on main passed) is unusable, when anything under .github/ changed since
BASE (a workflow change proves itself on main), or when any lookup fails.

Standard library and the gh CLI only.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
from typing import Callable

CI_PATH = ".github/workflows/ci.yml"
MACOS_JOBS = ("Unit tests & build", "UI tests with Google Calendar on", "UI tests with Google Chat on")
SHARD_PREFIX = "UI smoke tests ("
# runs-on of the macOS jobs in ci.yml; a new label makes every push run full until updated here.
MACOS_LABEL = "xcode-27"


def is_full(jobs: list[dict]) -> bool:
    """Every macOS job ran and passed, and no job failed, timed out or was cancelled."""
    names = [job["name"] for job in jobs]
    macos = [job for job in jobs if job["name"] in MACOS_JOBS or job["name"].startswith(SHARD_PREFIX)]
    return (all(name in names for name in MACOS_JOBS)
            and sum(name.startswith(SHARD_PREFIX) for name in names) >= 4
            and all(job["conclusion"] == "success" and MACOS_LABEL in job.get("labels", [])
                    for job in macos)
            and all(job["conclusion"] in ("success", "skipped") for job in jobs))


def github_tree(repo: str, commit: str, api: Callable[[str], dict]) -> str | None:
    """The tree id of .github/ in COMMIT, read through the API."""
    root = api(f"repos/{repo}/git/commits/{commit}")["tree"]["sha"]
    entries = api(f"repos/{repo}/git/trees/{root}")["tree"]
    return next((entry["sha"] for entry in entries
                 if entry["path"] == ".github" and entry["type"] == "tree"), None)


def ran_main_workflows(repo: str, mainline: list[str], run_head: str,
                       api: Callable[[str], dict]) -> bool:
    """Whether the branch of RUN_HEAD left .github/ as it was on main where it was cut.

    MAINLINE is HEAD's first-parent history, HEAD first. A merge base off it
    (a branch commit that reached main later, through a merge commit) may not
    be the commit the run merged with, so it proves nothing.
    """
    compare = api(f"repos/{repo}/compare/{mainline[0]}...{run_head}?per_page=1")
    base = compare["merge_base_commit"]["sha"]
    return base in mainline and github_tree(repo, run_head, api) == github_tree(repo, base, api)


def find_proof(tree: str, mainline: list[str], repo: str,
               api: Callable[[str], dict]) -> tuple[int | None, str]:
    """The id of a run that proved TREE, or None, and why. MAINLINE as in ran_main_workflows."""
    artifacts = api(f"repos/{repo}/actions/artifacts?name=ci-tree-{tree}&per_page=100")["artifacts"]
    if not artifacts:
        return None, f"no pull request run recorded tree {tree}"
    reasons = []
    for artifact in artifacts:
        run_id = artifact["workflow_run"]["id"]
        run = api(f"repos/{repo}/actions/runs/{run_id}")
        if (run["path"] != CI_PATH or run["event"] != "pull_request"
                or run["status"] != "completed" or run["conclusion"] != "success"):
            reasons.append(f"run {run_id} is not a green CI pull request run")
        elif run["head_repository"]["full_name"] != repo or run["repository"]["full_name"] != repo:
            reasons.append(f"run {run_id} is from a fork")
        elif not ran_main_workflows(repo, mainline, run["head_sha"], api):
            reasons.append(f"run {run_id}: its branch changed .github/ or its merge base"
                           " is off main's first-parent line")
        elif not is_full(api(f"repos/{repo}/actions/runs/{run_id}/jobs?per_page=100")["jobs"]):
            reasons.append(f"run {run_id} is not a full CI run")
        else:
            return run_id, f"tree {tree} already proved by run {run_id}"
    return None, "; ".join(reasons)


def git(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], capture_output=True, text=True)


def gh_api(path: str) -> dict:
    return json.loads(subprocess.run(["gh", "api", path], capture_output=True, text=True,
                                     check=True).stdout)


def main(argv: list[str], api: Callable[[str], dict] = gh_api) -> int:
    base = argv[0] if argv else ""
    repo = os.environ.get("GH_REPO", "")
    if not base.strip("0") or not repo:
        print("No usable base commit or repository: no proof", file=sys.stderr)
        return 0
    diff = git("diff", "--name-only", "--no-renames", base, "HEAD", "--", ".github/")
    tree = git("rev-parse", "HEAD^{tree}").stdout.strip()
    mainline = git("rev-list", "--first-parent", "HEAD").stdout.split()
    if diff.returncode != 0 or len(tree) != 40 or not mainline:
        print(f"Could not compare with {base}: no proof", file=sys.stderr)
        return 0
    if diff.stdout.strip():
        print("The push changes .github/: the workflows prove themselves on main", file=sys.stderr)
        return 0
    try:
        run_id, reason = find_proof(tree, mainline, repo, api)
    except (subprocess.CalledProcessError, ValueError, KeyError, TypeError) as error:
        print(f"Lookup failed ({error!r}): no proof", file=sys.stderr)
        return 0
    print(reason, file=sys.stderr)
    if run_id is not None:
        print(f"run={run_id}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
