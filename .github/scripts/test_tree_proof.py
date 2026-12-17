"""Tests for tree-proof.py and unacquired-jobs.py, on recorded API answers.

The fixtures are trimmed answers of the GitHub API: a green pull request
CI run of this repository and its jobs (run 49625256687), one artifact
renamed to the `ci-tree-<tree>` form, the root tree of a commit, and the
jobs of two dreamail-openpgp runs, one whose macOS job was never acquired
by a runner (49257790630) and one whose jobs ran and failed (49444882475).

Run: python3 -m unittest discover -s .github/scripts -p 'test_*.py' -v
"""

import copy
import importlib.util
import io
import json
import os
import subprocess
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "fixtures"
REPO = "dreamail-app/dreamail"
TREE = "f86166e78e8a4225def9254cbcefc6ba5bca0494"
WORKFLOWS = "a3b02dfd062261798de0d3ce71063716c941d48f"  # .github/ of the run's head and merge base
MERGE_BASE = "7aa254f5d7c3d44e13a3401bc45bab76eaf42524"  # the run head's parent, on main
MAINLINE = ["e" * 40, MERGE_BASE]  # the pushed commit's first-parent history


def load(name: str):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), HERE / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


tree_proof = load("tree-proof")
unacquired_jobs = load("unacquired-jobs")


def fixture(name: str):
    return json.loads((FIXTURES / name).read_text())


class FakeAPI:
    """Answers the paths tree-proof.py asks, from the recorded fixtures."""

    def __init__(self, tree: str = TREE, head: str = MAINLINE[0], merge_base: str = MERGE_BASE,
                 workflows: str = WORKFLOWS):
        self.tree = tree
        self.head = head
        self.merge_base = merge_base
        self.artifacts = fixture("pr-artifacts.json")
        self.artifacts["artifacts"][0]["name"] = f"ci-tree-{tree}"
        self.run = fixture("pr-run.json")
        self.jobs = fixture("pr-run-jobs.json")
        self.root = fixture("pr-head-tree.json")
        # The .github/ tree id of each commit the API is asked about.
        self.github = {self.run["head_sha"]: workflows, merge_base: workflows}
        self.paths = []

    def __call__(self, path: str) -> dict:
        self.paths.append(path)
        run_id = self.run["id"]
        if path == f"repos/{REPO}/actions/artifacts?name=ci-tree-{self.tree}&per_page=100":
            return copy.deepcopy(self.artifacts)
        if path == f"repos/{REPO}/actions/runs/{run_id}":
            return copy.deepcopy(self.run)
        if path == f"repos/{REPO}/actions/runs/{run_id}/jobs?per_page=100":
            return copy.deepcopy(self.jobs)
        if path == f"repos/{REPO}/compare/{self.head}...{self.run['head_sha']}?per_page=1":
            return {"merge_base_commit": {"sha": self.merge_base}}
        commit = path.removeprefix(f"repos/{REPO}/git/commits/")
        if commit in self.github:
            return {"sha": commit, "tree": {"sha": f"root-of-{commit}"}}
        commit = path.removeprefix(f"repos/{REPO}/git/trees/root-of-")
        if commit in self.github:
            root = copy.deepcopy(self.root)
            next(e for e in root["tree"] if e["path"] == ".github")["sha"] = self.github[commit]
            return root
        return {"artifacts": []}


class TreeProofTests(unittest.TestCase):
    def test_full_green_pull_request_run_proves_the_tree(self):
        run_id, reason = tree_proof.find_proof(TREE, MAINLINE, REPO, FakeAPI())
        self.assertEqual(run_id, 49625256687)
        self.assertIn("already proved by run 49625256687", reason)

    def test_no_artifact_for_the_tree_is_no_proof(self):
        run_id, reason = tree_proof.find_proof("0" * 39 + "1", MAINLINE, REPO, FakeAPI())
        self.assertIsNone(run_id)
        self.assertIn("no pull request run", reason)

    def test_a_fork_run_is_no_proof(self):
        api = FakeAPI()
        api.run["head_repository"]["full_name"] = "someone/dreamail"
        run_id, reason = tree_proof.find_proof(TREE, MAINLINE, REPO, api)
        self.assertIsNone(run_id)
        self.assertIn("fork", reason)

    def test_a_branch_that_changed_github_is_no_proof(self):
        # Its run ran the branch's own workflow, which could upload any tree record.
        api = FakeAPI()
        api.github[api.run["head_sha"]] = "b" * 40
        run_id, reason = tree_proof.find_proof(TREE, MAINLINE, REPO, api)
        self.assertIsNone(run_id)
        self.assertIn("its branch changed .github/", reason)

    def test_a_merge_base_off_the_first_parent_line_is_no_proof(self):
        # A branch commit merged into main later: not the main the run merged with.
        api = FakeAPI(merge_base="d" * 40)
        run_id, reason = tree_proof.find_proof(TREE, MAINLINE, REPO, api)
        self.assertIsNone(run_id)
        self.assertIn("off main's first-parent line", reason)

    def test_macos_job_names_on_another_runner_are_no_proof(self):
        api = FakeAPI()
        for job in api.jobs["jobs"]:
            job["labels"] = ["ubuntu-24.04"]
        run_id, reason = tree_proof.find_proof(TREE, MAINLINE, REPO, api)
        self.assertIsNone(run_id)
        self.assertIn("not a full CI run", reason)

    def test_a_partial_run_is_no_proof(self):
        def change(name: str, conclusion: str | None = None):
            api = FakeAPI()
            jobs = api.jobs["jobs"]
            if conclusion is None:
                jobs[:] = [job for job in jobs if job["name"] != name]
            else:
                next(job for job in jobs if job["name"] == name)["conclusion"] = conclusion
            return api

        cases = {
            "docs-only (macOS skipped)": change("Unit tests & build", "skipped"),
            "a shard skipped": change("UI smoke tests (3 of 4)", "skipped"),
            "no Chat job": change("UI tests with Google Chat on"),
            "no Calendar job": change("UI tests with Google Calendar on"),
            "a shard missing": change("UI smoke tests (4 of 4)"),
            "a Linux job failed": change("Shared docs", "failure"),
        }
        for label, api in cases.items():
            with self.subTest(label):
                run_id, reason = tree_proof.find_proof(TREE, MAINLINE, REPO, api)
                self.assertIsNone(run_id)
                self.assertIn("not a full CI run", reason)

    def test_a_red_push_or_other_workflow_run_is_no_proof(self):
        for key, value in (("conclusion", "failure"), ("conclusion", "cancelled"),
                           ("event", "push"), ("status", "in_progress"),
                           ("path", ".github/workflows/inbox-latency.yml")):
            with self.subTest(**{key: value}):
                api = FakeAPI()
                api.run[key] = value
                self.assertIsNone(tree_proof.find_proof(TREE, MAINLINE, REPO, api)[0])

    def test_the_recorded_run_is_full(self):
        self.assertTrue(tree_proof.is_full(fixture("pr-run-jobs.json")["jobs"]))


class TreeProofMainTests(unittest.TestCase):
    """main(): the .github/ rule and the fail-safe paths, in a scratch repository."""

    def setUp(self):
        self._dir = tempfile.TemporaryDirectory()
        self.addCleanup(self._dir.cleanup)
        self.root = Path(self._dir.name)
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "ci@example.com")
        self.git("config", "user.name", "CI")
        (self.root / "README.md").write_text("a\n")
        (self.root / ".github").mkdir()
        (self.root / ".github" / "ci.yml").write_text("name: CI\n")
        self.git("add", ".")
        self.git("commit", "-q", "-m", "base")
        self.base = self.git("rev-parse", "HEAD")

    def git(self, *args: str) -> str:
        return subprocess.run(["git", *args], cwd=self.root, check=True,
                              capture_output=True, text=True).stdout.strip()

    def commit(self, path: str):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text("b\n")
        self.git("add", ".")
        self.git("commit", "-q", "-m", path)

    def main(self, base: str, api) -> tuple[str, str]:
        out, err = io.StringIO(), io.StringIO()
        cwd = os.getcwd()
        os.chdir(self.root)
        try:
            with redirect_stdout(out), redirect_stderr(err), mock.patch.dict(os.environ, {"GH_REPO": REPO}):
                self.assertEqual(tree_proof.main([base], api), 0)
        finally:
            os.chdir(cwd)
        return out.getvalue(), err.getvalue()

    def api_for(self, tree: str) -> FakeAPI:
        """A run that recorded TREE; its branch was cut at self.base and left .github/ alone."""
        return FakeAPI(tree, self.git("rev-parse", "HEAD"), self.base,
                       self.git("rev-parse", f"{self.base}:.github"))

    def tree_on(self, start: str, *paths: str) -> str:
        """The tree of START with PATHS changed: what a run merged with START tests."""
        self.git("switch", "-q", "--detach", start)
        for path in paths:
            self.commit(path)
        tree = self.git("rev-parse", "HEAD^{tree}")
        self.git("switch", "-q", "main")
        return tree

    def test_proved_tree_prints_the_run(self):
        self.commit("Sources/a.swift")
        out, err = self.main(self.base, self.api_for(self.git("rev-parse", "HEAD^{tree}")))
        self.assertEqual(out, "run=49625256687\n")
        self.assertIn("already proved by run 49625256687", err)

    def test_a_branch_cut_before_a_github_change_proves(self):
        # Its head has the old .github/, but the merge commit its run tested took
        # main's new one: that tree is the pushed tree.
        self.commit(".github/workflows/ci.yml")
        green = self.git("rev-parse", "HEAD")
        self.commit("Sources/a.swift")
        out, err = self.main(green, self.api_for(self.git("rev-parse", "HEAD^{tree}")))
        self.assertEqual(out, "run=49625256687\n")
        self.assertIn("already proved by run 49625256687", err)

    def test_a_tree_differing_anywhere_is_no_proof(self):
        self.commit(".github/workflows/ci.yml")
        green = self.git("rev-parse", "HEAD")
        self.commit("Sources/a.swift")
        cases = {
            # The run merged with main before the .github/ change landed.
            "only .github/": self.tree_on(self.base, "Sources/a.swift"),
            "a source file": self.tree_on(green, "Sources/a.swift", "Sources/b.swift"),
        }
        for label, tree in cases.items():
            with self.subTest(label):
                out, err = self.main(green, self.api_for(tree))
                self.assertEqual(out, "")
                self.assertIn("no pull request run recorded tree", err)

    def test_a_merge_base_merged_into_main_by_a_merge_commit_is_no_proof(self):
        # A side commit is HEAD's ancestor but not on its first-parent line.
        self.git("switch", "-q", "--detach", self.base)
        self.commit("Sources/side.swift")
        side = self.git("rev-parse", "HEAD")
        self.git("switch", "-q", "main")
        self.git("merge", "-q", "--no-ff", "-m", "Merge side", side)
        self.commit("Sources/a.swift")
        api = FakeAPI(self.git("rev-parse", "HEAD^{tree}"), self.git("rev-parse", "HEAD"), side,
                      self.git("rev-parse", f"{side}:.github"))
        out, err = self.main(self.base, api)
        self.assertEqual(out, "")
        self.assertIn("off main's first-parent line", err)

    def test_a_change_under_github_is_never_skipped(self):
        self.commit(".github/workflows/ci.yml")
        calls = []
        out, err = self.main(self.base, lambda path: calls.append(path) or {})
        self.assertEqual(out, "")
        self.assertIn(".github/", err)
        self.assertEqual(calls, [], "the API was asked although .github/ changed")

    def test_no_or_bad_base_or_failed_lookup_is_no_proof(self):
        self.commit("Sources/a.swift")

        def broken(path: str) -> dict:
            raise subprocess.CalledProcessError(1, ["gh", "api", path])

        for base, api in (("", broken), ("0" * 40, broken), ("f" * 40, broken), (self.base, broken)):
            with self.subTest(base=base):
                out, _ = self.main(base, api)
                self.assertEqual(out, "")


class UnacquiredJobsTests(unittest.TestCase):
    def test_a_job_never_acquired_is_rerun(self):
        jobs = fixture("jobs-not-acquired.json")["jobs"]
        self.assertEqual(unacquired_jobs.jobs_to_rerun(jobs), [151543765389])

    def test_a_job_never_acquired_is_rerun_also_when_it_reports_failure(self):
        jobs = fixture("jobs-not-acquired.json")["jobs"]
        jobs[0]["conclusion"] = "failure"
        jobs.append({"id": 1, "name": "CI result", "status": "completed", "conclusion": "failure",
                     "runner_id": 7, "runner_name": "GitHub Actions 7", "steps": [{"name": "Check"}]})
        self.assertEqual(unacquired_jobs.jobs_to_rerun(jobs), [151543765389])

    def test_jobs_that_ran_and_failed_are_never_rerun(self):
        self.assertEqual(unacquired_jobs.jobs_to_rerun(fixture("jobs-ran-and-failed.json")["jobs"]), [])

    def test_never_acquired_next_to_a_job_that_ran_and_failed_reruns_nothing(self):
        jobs = fixture("jobs-not-acquired.json")["jobs"] + fixture("jobs-ran-and-failed.json")["jobs"]
        self.assertEqual(unacquired_jobs.jobs_to_rerun(jobs), [])

    def test_a_job_with_a_runner_or_a_step_ran(self):
        for key, value in (("runner_id", 1000000980), ("runner_name", "GitHub Actions 1"),
                           ("steps", [{"name": "Set up job", "status": "completed",
                                       "conclusion": "failure"}])):
            with self.subTest(key=key):
                jobs = fixture("jobs-not-acquired.json")["jobs"]
                jobs[0][key] = value
                self.assertEqual(unacquired_jobs.jobs_to_rerun(jobs), [])

    def test_green_or_skipped_runs_rerun_nothing(self):
        self.assertEqual(unacquired_jobs.jobs_to_rerun(fixture("pr-run-jobs.json")["jobs"]), [])

    def test_main_prints_one_id_per_line_for_the_newest_run_only(self):
        # main-push-runs.json: the newest push run on main first, 49644368659.
        jobs, runs = str(FIXTURES / "jobs-not-acquired.json"), str(FIXTURES / "main-push-runs.json")
        for run_id, expected in (("49644368659", "151543765389\n"), ("49643111720", "")):
            with self.subTest(run=run_id):
                out = io.StringIO()
                with redirect_stdout(out), redirect_stderr(io.StringIO()):
                    unacquired_jobs.main([jobs, run_id, runs])
                self.assertEqual(out.getvalue(), expected)

    def test_is_newest(self):
        runs = fixture("main-push-runs.json")
        self.assertTrue(unacquired_jobs.is_newest(49644368659, runs))
        self.assertFalse(unacquired_jobs.is_newest(49643111720, runs))
        self.assertFalse(unacquired_jobs.is_newest(49644368659, {"workflow_runs": []}))


if __name__ == "__main__":
    unittest.main()
