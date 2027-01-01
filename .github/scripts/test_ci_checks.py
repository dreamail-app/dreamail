"""Tests for the CI guard scripts in this directory.

Run: python3 -m unittest discover -s .github/scripts -p 'test_*.py' -v
"""

import importlib.util
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from contextlib import redirect_stdout
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
SHA = "11d5960a326750d5838078e36cf38b85af677262"


def load(name: str):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), HERE / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


check_workflows = load("check-workflows")
check_test_skips = load("check-test-skips")
check_package_pins = load("check-package-pins")
needs_build = load("needs-build")
check_shared_docs = load("check-shared-docs")
integrate_openpgp = load("integrate-openpgp")
ui_shards = load("ui-shards")


class TempFiles(unittest.TestCase):
    def setUp(self):
        self._dir = tempfile.TemporaryDirectory()
        self.addCleanup(self._dir.cleanup)

    def write(self, name: str, text: str) -> Path:
        path = Path(self._dir.name) / name
        path.write_text(textwrap.dedent(text))
        return path


class CheckWorkflowsTests(TempFiles):
    HARDENED = textwrap.dedent(f"""\
        name: CI
        on: [push]
        permissions:
          contents: read
        jobs:
          build:
            runs-on: xcode-27
            permissions:
              contents: write
            steps:
              - uses: actions/checkout@{SHA} # v4.4.0
              - name: Cache
                uses: actions/cache/restore@{SHA} # v4.3.0
              - run: |
                  make test \\
                    -j2
        """)
    STEP = "      - uses: actions/checkout@" + SHA + " # v4.4.0\n"

    def errors(self, text: str) -> list[str]:
        return check_workflows.check(self.write("workflow.yml", text))

    def assertRejected(self, text: str, fragment: str = ""):
        errors = self.errors(text)
        self.assertTrue(errors, "accepted:\n" + text)
        if fragment:
            self.assertTrue(any(fragment in e for e in errors), errors)

    def test_hardened_workflow_passes(self):
        self.assertEqual(self.errors(self.HARDENED), [])

    def test_repository_workflows_pass(self):
        workflows = sorted((REPO / ".github/workflows").glob("*.y*ml"))
        self.assertTrue(workflows)
        for path in workflows:
            with self.subTest(path=path.name):
                self.assertEqual(check_workflows.check(path), [])

    def test_missing_top_level_permissions_fails(self):
        text = self.HARDENED.replace("permissions:\n  contents: read\n", "")
        self.assertIn("no top-level `permissions:`", self.errors(text)[0])

    def test_job_level_block_does_not_count_as_top_level(self):
        text = self.HARDENED.replace("permissions:\n  contents: read\n", "")
        self.assertIn("permissions:\n      contents: write", text)
        self.assertIn("no top-level `permissions:`", self.errors(text)[0])

    def test_top_level_write_fails(self):
        text = self.HARDENED.replace("  contents: read", "  contents: write")
        self.assertRejected(text, "may only be `read` or `none`")

    def test_unsupported_permissions_forms_fail(self):
        for form in ("permissions: write-all", "permissions: read-all",
                     "permissions: { contents: read }", '"permissions": write-all',
                     "permissions : write-all"):
            for where in ("top", "job"):
                with self.subTest(form=form, where=where):
                    if where == "top":
                        text = self.HARDENED.replace("permissions:\n  contents: read", form)
                    else:
                        text = self.HARDENED.replace(
                            "    permissions:\n      contents: write", "    " + form)
                    self.assertRejected(text, "unsupported permissions form")

    def test_unpinned_or_unusual_uses_fail(self):
        variants = [
            "      - uses: actions/checkout@v4\n",
            "      - uses: actions/checkout@main\n",
            f"      - uses: actions/checkout@{SHA[:12]} # v4.4.0\n",
            f"      - uses: actions/checkout@{SHA}\n",
            f"      - uses: actions/checkout@{SHA} # pinned\n",
            f'      - uses: "actions/checkout@{SHA}" # v4.4.0\n',
            "      - { uses: actions/checkout@v4 }\n",
            '      - "uses": actions/cache@v4\n',
            "      - uses : actions/checkout@v4\n",
            "      - uses:\n          actions/checkout@v4\n",
            "      - uses: ./local-action\n",
            "      - uses: docker://alpine:3.20\n",
        ]
        for variant in variants:
            with self.subTest(variant=variant):
                self.assertRejected(self.HARDENED.replace(self.STEP, variant), "`uses:`")

    def test_homebrew_fails(self):
        for run in ("brew install xcodegen", "brew reinstall xcodegen",
                    "brew upgrade", "brew bundle", "HOMEBREW_X=1 brew install x"):
            with self.subTest(run=run):
                self.assertRejected(self.HARDENED + f"      - run: {run}\n", "Homebrew")
        continued = self.HARDENED + "      - run: |\n          brew \\\n            install xcodegen\n"
        self.assertRejected(continued, "Homebrew")

    def test_dangerous_triggers_fail(self):
        for trigger in ("pull_request_target", "workflow_run"):
            with self.subTest(trigger=trigger):
                text = self.HARDENED.replace("on: [push]", f"on: [push, {trigger}]")
                self.assertRejected(text, "not allowed")

    def test_workflow_run_only_in_the_rerun_workflow_and_without_a_ref(self):
        text = self.HARDENED.replace("on: [push]", "on: [workflow_run]")
        allowed = check_workflows.check(self.write("rerun-unacquired.yml", text))
        self.assertEqual(allowed, [])
        target = self.HARDENED.replace("on: [push]", "on: [pull_request_target]")
        self.assertTrue(check_workflows.check(self.write("rerun-unacquired.yml", target)))
        with_ref = text.replace(self.STEP, self.STEP + "        with:\n          ref: x\n")
        errors = check_workflows.check(self.write("rerun-unacquired.yml", with_ref))
        self.assertTrue(any("no `ref:`" in error for error in errors), errors)
        env = "        env:\n          BRANCH: ${{ github.event.workflow_run.head_branch }}\n"
        self.assertEqual(check_workflows.check(self.write("rerun-unacquired.yml", text + env)), [])
        for line in ("          SHA: ${{ github.event.workflow_run.head_sha }}\n",
                     "        run: echo ${{ github.event.workflow_run.head_commit.id }}\n",
                     "        run: git checkout ${{ github.event.workflow_run.head_branch }}\n"):
            with self.subTest(line=line):
                errors = check_workflows.check(self.write("rerun-unacquired.yml", text + line))
                self.assertTrue(any("head commit" in error for error in errors), errors)

    def test_runner_labels(self):
        for label in check_workflows.RUNNER_LABELS:
            with self.subTest(label=label):
                text = self.HARDENED.replace("runs-on: xcode-27", f"runs-on: {label}")
                self.assertEqual(self.errors(text), [])
        # macos-26 is refused too: DreaMail requires macOS 27.
        for runs_on in ("runs-on: self-hosted", "runs-on: macos-62", "runs-on: macos-latest",
                        "runs-on: macos-26",
                        "runs-on: [self-hosted, macOS]", "runs-on: ${{ matrix.os }}",
                        'runs-on: "xcode-27"', "runs-on:\n      group: mine",
                        "runs-on : xcode-27"):
            with self.subTest(runs_on=runs_on):
                text = self.HARDENED.replace("runs-on: xcode-27", runs_on)
                self.assertRejected(text, "`runs-on:`")

    def test_commented_lines_are_ignored(self):
        text = self.HARDENED + ("      # - uses: actions/checkout@v4\n"
                                "      # brew install x; permissions: write-all\n")
        self.assertEqual(self.errors(text), [])

    def test_workflow_before_the_hardening_fails(self):
        # The shape of ci.yml at 45e9507, before this check existed: the
        # regression this guards against.
        before = """\
            name: CI
            on:
              pull_request:
            concurrency:
              group: ci
            jobs:
              test:
                runs-on: macos-26
                steps:
                  - uses: actions/checkout@v4
                  - name: Install xcodegen
                    run: brew install xcodegen
                  - uses: actions/cache/restore@v4
            """
        errors = self.errors(before)
        # Four hardening violations, and macos-26, no longer an allowed runner.
        self.assertEqual(len(errors), 5, errors)

    def test_macos_jobs_run_on_xcode_27_2(self):
        # DreaMail requires macOS 27: every macOS job of every workflow runs
        # on the xcode-27 image with Xcode 27.2 picked, and ci.yml's build and
        # UI test jobs are among them. The advisory Xcode 27 job is gone.
        workflows = REPO / ".github" / "workflows"
        jobs = {}
        for path in sorted(workflows.glob("*.yml")):
            text = path.read_text().split("\njobs:\n", 1)[1]
            for job in re.finditer(r"^  (?P<id>[A-Za-z0-9_-]+):\n(?P<body>(?:^(?: {4}.*|\s*)\n)+)",
                                   text, re.M):
                jobs[(path.name, job["id"])] = job["body"]
        # A job whose text stops before its `runs-on:` (a comment at job
        # indentation) would escape the check below.
        for key, body in jobs.items():
            self.assertRegex(body, r"(?m)^    runs-on: ", f"{key}: no runs-on found")
        macos = {key: body for key, body in jobs.items() if "runs-on: ubuntu" not in body}
        self.assertIn(("ci.yml", "test"), macos)
        self.assertIn(("ci.yml", "ui-test"), macos)
        self.assertNotIn(("ci.yml", "build-xcode-27"), jobs)
        for key, body in macos.items():
            with self.subTest(job=key):
                self.assertIn("    runs-on: xcode-27\n", body)
                # The job-level env, not a comment or one step's env.
                self.assertRegex(body, r"(?m)^    env:\n(?:^      .*\n)*?"
                                       r"^      DEVELOPER_DIR: /Applications/Xcode_27\.2\.app/Contents/Developer$")
                self.assertNotIn("continue-on-error", body)

    def test_ci_result_needs_every_other_job(self):
        # main's ruleset requires the single check "CI result": it must keep
        # that name, wait for every other job of ci.yml, run even when one
        # of them failed or was skipped, and accept only success or skipped.
        text = (REPO / ".github" / "workflows" / "ci.yml").read_text().split("\njobs:\n", 1)[1]
        # A header may carry a comment: `  lint: # note` is still a job.
        jobs = {m["id"]: m["body"] for m in re.finditer(
            r"^  (?P<id>[A-Za-z0-9_-]+):(?:[ \t]+#.*)?\n(?P<body>(?:^(?: {4}.*|\s*)\n)+)", text, re.M)}
        body = jobs.pop("ci-result")
        self.assertIn("    name: CI result\n", body)
        self.assertIn("    if: ${{ always() }}\n", body)
        self.assertNotIn("strategy:", body)
        needs = re.search(r"(?m)^    needs: \[(.*)\]$", body)
        self.assertIsNotNone(needs, "needs must be a one-line list")
        self.assertEqual(sorted(n.strip() for n in needs[1].split(",")), sorted(jobs))
        self.assertIn('.result == "success" or .result == "skipped"', body)

    def test_a_unit_failure_cancels_the_run(self):
        # Fail fast: without a status function GitHub adds success() and the
        # job would never run; without it in ci-result's needs, its result
        # would not count.
        text = (REPO / ".github" / "workflows" / "ci.yml").read_text().split("\njobs:\n", 1)[1]
        jobs = {m["id"]: m["body"] for m in re.finditer(
            r"^  (?P<id>[A-Za-z0-9_-]+):(?:[ \t]+#.*)?\n(?P<body>(?:^(?: {4}.*|\s*)\n)+)", text, re.M)}
        body = jobs["stop-on-unit-failure"]
        self.assertIn("    needs: test\n", body)
        self.assertIn("    if: ${{ failure() && needs.test.result == 'failure' }}\n", body)
        self.assertRegex(body, r"(?m)^    permissions:\n      actions: write$")
        self.assertNotIn("checkout", body)
        self.assertIn('actions/runs/$RUN_ID/cancel"', body)
        self.assertIn("RUN_ID: ${{ github.run_id }}", body)
        # The UI jobs do not wait for the unit job.
        for job in ("ui-test", "ui-test-calendar", "ui-test-chat"):
            self.assertIn("    needs: changes\n", jobs[job], job)
        self.assertRegex(jobs["ci-result"], r"(?m)^    needs: \[.*\bstop-on-unit-failure\b.*\]$")

    def test_main_reports_and_exits_nonzero(self):
        path = self.write("bad.yml", "on: [push]\njobs: {}\n")
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(check_workflows.main([str(path)]), 1)
        self.assertIn("1 workflow hardening violation", out.getvalue())


class CheckTestSkipsTests(TempFiles):
    ALLOWLIST = "# comment\nHTMLBodyHeightLoopTests.testViewportLengthsArePinnedNotCollapsed  # why\n"

    def run_check(self, log: str) -> tuple[int, str]:
        log_path = self.write("tests.log", log)
        allow_path = self.write("allow.txt", self.ALLOWLIST)
        out = io.StringIO()
        with redirect_stdout(out):
            status = check_test_skips.main([str(log_path), str(allow_path)])
        return status, out.getvalue()

    PASSED = (
        "Test Case '-[DreaMailTests.FooTests testBar]' started.\n"
        "Test Case '-[DreaMailTests.FooTests testBar]' passed (0.001 seconds).\n"
        "\t Executed 2425 tests, with 0 failures (0 unexpected) in 61.0 (63.0) seconds\n"
    )

    def test_clean_run_passes(self):
        self.assertEqual(self.run_check(self.PASSED)[0], 0)

    def test_allowlisted_skip_passes(self):
        log = self.PASSED + (
            "Test Case '-[DreaMailTests.HTMLBodyHeightLoopTests "
            "testViewportLengthsArePinnedNotCollapsed]' skipped (4.460 seconds).\n")
        self.assertEqual(self.run_check(log)[0], 0)

    def test_unlisted_skip_fails(self):
        log = self.PASSED + (
            "Test Case '-[DreaMailTests.UpdateVerifySmokeTests testBuiltAppVerifies]' "
            "skipped (0.001 seconds).\n")
        status, out = self.run_check(log)
        self.assertEqual(status, 1)
        self.assertIn("UpdateVerifySmokeTests.testBuiltAppVerifies was skipped", out)

    def test_ui_test_target_skip_fails(self):
        log = self.PASSED + (
            "Test Case '-[DreaMailUITests.SmokeTests testLaunch]' skipped (0.1 seconds).\n")
        self.assertEqual(self.run_check(log)[0], 1)

    def test_log_without_tests_fails(self):
        self.assertEqual(self.run_check("** BUILD SUCCEEDED **\n")[0], 1)
        self.assertEqual(self.run_check("\t Executed 0 tests, with 0 failures\n")[0], 1)

    def test_repository_allowlist_parses(self):
        entries = check_test_skips.read_allowlist(check_test_skips.DEFAULT_ALLOWLIST)
        self.assertTrue(entries)
        for entry in entries:
            self.assertRegex(entry, r"^\w+\.test\w+$")


class CheckPackagePinsTests(TempFiles):
    URL = "https://github.com/duckduckgo/GRDB.swift"
    REV = "46098847eeabdb008f238bef5750a8e64097b6ed"
    PACKAGE = f"  GRDB:\n    url: {URL}\n    revision: {REV}\n"
    PROJECT = textwrap.dedent(f"""\
        name: DreaMail
        options:
          bundleIdPrefix: io.github.bateman
        packages:
          # GRDB 3.0.0
          GRDB:
            url: {URL}
            revision: {REV}  # tag 3.0.0
        targets:
          DreaMail:
            type: application
            dependencies:
              - package: GRDB
              - target: DreaMailRelauncher
              - sdk: Security.framework
        """)

    def errors(self, text: str) -> list[str]:
        return check_package_pins.check(self.write("project.yml", text))

    def assertRejected(self, text: str, fragment: str = ""):
        errors = self.errors(text)
        self.assertTrue(errors, "accepted:\n" + text)
        if fragment:
            self.assertTrue(any(fragment in e for e in errors), errors)

    def test_repository_project_passes(self):
        self.assertEqual(check_package_pins.check(REPO / "project.yml"), [])

    def test_pinned_project_passes(self):
        self.assertEqual(self.errors(self.PROJECT), [])

    def test_version_rules_fail(self):
        # The shape of project.yml before this check: a movable tag.
        for rule in ("exactVersion: 3.0.0", "from: 3.0.0", "branch: main",
                     "minorVersion: 3.0.0", "version: 3.0.0", "path: ../GRDB"):
            with self.subTest(rule=rule):
                text = self.PROJECT.replace(f"revision: {self.REV}", rule)
                self.assertRejected(text, "tags and branches can move")
                self.assertRejected(text, "has no `revision:`")

    def test_extra_rule_next_to_revision_fails(self):
        self.assertRejected(self.PROJECT.replace(
            f"revision: {self.REV}", f"revision: {self.REV}\n    exactVersion: 3.0.0"),
            "unsupported form")

    def test_bad_values_fail(self):
        for old, new, fragment in (
                (self.REV, self.REV[:12], "40-hex"), (self.REV, "3.0.0", "40-hex"),
                (self.REV, f'"{self.REV}"', "40-hex"), (self.REV, "*pinned", "40-hex"),
                (self.URL, "http://github.com/x/y", "https://"),
                (self.URL, "*url", "https://")):
            with self.subTest(new=new):
                self.assertRejected(self.PROJECT.replace(old, new, 1), fragment)

    def test_duplicate_keys_fail(self):
        cases = {
            "package": self.PROJECT.replace("targets:", self.PACKAGE + "targets:"),
            "url": self.PROJECT.replace(f"    url: {self.URL}\n",
                                        f"    url: {self.URL}\n    url: https://x.org/y\n"),
            "revision": self.PROJECT.replace(f"    revision: {self.REV}",
                                             f"    revision: {self.REV}\n"
                                             f"    revision: {'0' * 40}"),
            "top-level": self.PROJECT + "packages:\n" + self.PACKAGE,
        }
        for what, text in cases.items():
            with self.subTest(what=what):
                self.assertRejected(text, "twice")

    def test_package_key_variants_fail(self):
        for key in ("'packages':", '"packages":', '"packages" :', "packages :",
                    "!!str packages:", "<<:", "? packages", "packages: {GRDB: {url: x}}"):
            with self.subTest(key=key):
                self.assertRejected(self.PROJECT.replace("packages:", key, 1))

    def test_anchors_and_merges_in_packages_fail(self):
        for old, new in (("  GRDB:", "  GRDB: &grdb"), ("  GRDB:", "  <<: *base"),
                         ("  GRDB:", "  'GRDB':"), ("  GRDB:", "  GRDB: {url: x}"),
                         (f"    url: {self.URL}", f"    url: {self.URL}\n    <<: *base")):
            with self.subTest(new=new):
                self.assertRejected(self.PROJECT.replace(old, new, 1))

    def test_imports_fail(self):
        for key in ("include:\n  - other.yml", "include: [other.yml]",
                    "localPackages:\n  - ../GRDB", "projectReferences:\n  Other: {}"):
            with self.subTest(key=key):
                self.assertRejected(self.PROJECT + key + "\n", "not allowed")

    def test_binary_dependencies_fail(self):
        for dep in ("- framework: Vendor/SQLCipher.xcframework", "- carthage: GRDB",
                    "- {framework: x.framework}", '- "carthage": GRDB'):
            with self.subTest(dep=dep):
                self.assertRejected(self.PROJECT + f"      {dep}\n", "`framework:`")

    def test_comments_are_ignored(self):
        text = self.PROJECT + "# include: other.yml\n      # - framework: x\n"
        self.assertEqual(self.errors(text), [])

    def test_main_reports_and_exits_nonzero(self):
        path = self.write("bad.yml", self.PROJECT.replace(f"revision: {self.REV}", "from: 3.0.0"))
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(check_package_pins.main([str(path)]), 1)
        self.assertIn("package pin violation", out.getvalue())


class NeedsBuildTests(TempFiles):
    def test_docs_only_changes_skip_the_build(self):
        # The consolidation pull request (`make docs-collect`) is one of these.
        consolidation = ["CHANGELOG.md", "docs/piano-sviluppo.md", "docs/registro-decisioni.md",
                         "docs/pending/fix-a.md", "docs/pending/feature-b.md"]
        for paths in (["docs/piano-sviluppo.md"], ["CHANGELOG.md", "CLAUDE.md"], consolidation,
                      ["README.md"], ["CONTRIBUTING.md", "SECURITY.md", "docs/a.md"],
                      ["reviews/r.md", ".claude/skills/x/SKILL.md", "docs/screenshots/a.png"]):
            with self.subTest(paths=paths):
                self.assertFalse(needs_build.needs_build(paths))

    def test_anything_else_builds(self):
        # The unit tests read everything under scripts/ and .github/.
        for paths in ([], ["scripts/README.md"], [".github/workflows/ci.yml"],
                      ["README.md", "Makefile"], ["sub/README.md"],
                      ["docs/a.md", "Sources/DreaMail/App/MailStore.swift"],
                      ["docsx/a.md"], ["Tests/docs/a.md"], ["sub/CHANGELOG.md"],
                      ["docs/pending/fix-a.md", "Sources/DreaMail/App/MailStore.swift"]):
            with self.subTest(paths=paths):
                self.assertTrue(needs_build.needs_build(paths))

    def git(self, *args: str):
        subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com",
                        "-c", "commit.gpgsign=false", *args],
                       cwd=self._dir.name, check=True, capture_output=True)

    def commit(self, files: dict[str, str]):
        for name, text in files.items():
            path = Path(self._dir.name) / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "change")

    def run_script(self, base: str) -> str:
        return subprocess.run([sys.executable, str(HERE / "needs-build.py"), base],
                              cwd=self._dir.name, check=True, capture_output=True,
                              text=True).stdout

    def test_diff_in_a_repository(self):
        self.git("init", "-q")
        self.commit({"Sources/a.swift": "let a = 1\n", "docs/a.md": "# A\n"})
        self.commit({"docs/a.md": "# A, revised\n"})
        self.assertEqual(self.run_script("HEAD~1"), "build=false\n")
        # A move out of Sources/ must count as a change to Sources/.
        self.git("mv", "Sources/a.swift", "docs/a.swift")
        self.git("commit", "-q", "-m", "move")
        self.assertEqual(self.run_script("HEAD~1"), "build=true\n")

    def test_unusable_base_builds(self):
        self.git("init", "-q")
        self.commit({"docs/a.md": "# A\n"})
        for base in ("", "0" * 40, "HEAD", "no-such-commit"):
            with self.subTest(base=base):
                self.assertEqual(self.run_script(base), "build=true\n")

    def test_no_repository_reading_test_names_a_skipped_path(self):
        dirs = "|".join(re.escape(d.rstrip("/")) for d in needs_build.SKIP_DIRS)
        files = "|".join(re.escape(f) for f in needs_build.SKIP_FILES)
        pattern = re.compile(rf'"(?:{dirs})(?:/|")|"(?:{files})"')
        for text in ('repoFile("docs/RELEASING.md")', 'for dir in ["Sources", "docs"]',
                     '"CHANGELOG.md"'):
            self.assertTrue(pattern.search(text), text)

        scanned, offenders = 0, []
        for path in sorted((REPO / "Tests").rglob("*.swift")):
            text = path.read_text()
            if not any(key in text for key in ("repoRoot", "repoFile(", "#filePath")):
                continue
            scanned += 1
            offenders += [f"{path.relative_to(REPO)}: {m.group()}"
                          for m in pattern.finditer(text)]
        self.assertGreater(scanned, 0)
        self.assertEqual(offenders, [], "a test reads a path that needs-build.py skips")


class CheckSharedDocsTests(TempFiles):
    SHARED = ["CHANGELOG.md", "docs/piano-sviluppo.md", "docs/registro-decisioni.md"]

    def test_feature_branch_may_not_edit_the_shared_documents(self):
        for path in self.SHARED:
            with self.subTest(path=path):
                errors = check_shared_docs.violations([path, "Sources/a.swift"], "fix/a-b")
                self.assertEqual(len(errors), 1)
                self.assertIn(f"{path}: edited directly", errors[0])
                self.assertIn("docs/pending/fix-a-b.md", errors[0])

    def test_own_fragment_and_other_files_pass(self):
        self.assertEqual(check_shared_docs.violations(
            ["docs/pending/fix-a-b.md", "docs/plans/x.md", "Sources/a.swift",
             "docs/pending/README.md", "sub/CHANGELOG.md"], "fix/a-b"), [])

    def test_another_branchs_fragment_fails(self):
        errors = check_shared_docs.violations(["docs/pending/fix-other.md"], "fix/a-b")
        self.assertEqual(errors, ["docs/pending/fix-other.md: not this branch's fragment "
                                  "(docs/pending/fix-a-b.md)"])

    def test_consolidation_branch_edits_everything(self):
        paths = self.SHARED + ["docs/pending/fix-a.md", "docs/pending/feature-b.md"]
        self.assertEqual(check_shared_docs.violations(paths, "docs/collect-2026-12-04"), [])
        # The prefix, not a look-alike.
        self.assertNotEqual(check_shared_docs.violations(paths, "docs/collector"), [])

    def test_train_carries_every_fragment_but_not_the_shared_documents(self):
        fragments = ["docs/pending/fix-a.md", "docs/pending/feature-b.md"]
        self.assertEqual(check_shared_docs.violations(
            fragments + ["Sources/a.swift"], "ci/train-12"), [])
        errors = check_shared_docs.violations(self.SHARED + fragments, "ci/train-3")
        self.assertEqual(len(errors), 3)
        self.assertTrue(all("edited directly" in e for e in errors))
        # The exact name, not a look-alike.
        for branch in ("ci/train-", "ci/train-0", "ci/train-1x", "x/ci/train-1",
                       "ci/train-1\n", "ci/trainer"):
            with self.subTest(branch=branch):
                self.assertEqual(len(check_shared_docs.violations(fragments, branch)), 2)

    def test_release_train_carries_the_consolidation_branch(self):
        paths = self.SHARED + ["docs/pending/fix-a.md", "project.yml", "Sources/a.swift"]
        self.assertEqual(check_shared_docs.violations(paths, "ci/train-12-release"), [])
        # The exact name, not a look-alike.
        for branch in ("ci/train-12-released", "ci/train-0-release", "ci/train-release",
                       "ci/train-12-release\n", "x/ci/train-12-release", "ci/train-12-hotfix"):
            with self.subTest(branch=branch):
                self.assertEqual(len(check_shared_docs.violations(paths, branch)), 4)

    def test_both_kinds_of_train_are_deleted_when_closed(self):
        text = (REPO / ".github" / "workflows" / "delete-closed-train.yml").read_text()
        patterns = re.findall(r'"\$(?:BRANCH|branch)" =~ (\S+) \]\]', text)
        self.assertEqual(len(patterns), 2)
        for pattern in patterns:
            for branch in ("ci/train-12", "ci/train-12-release"):
                self.assertRegex(branch, pattern)
            for branch in ("ci/train-12-hotfix", "ci/train-", "ci/release-on-last-train"):
                self.assertNotRegex(branch, pattern)

    def test_grandfathered_and_automated_branches(self):
        branch = sorted(check_shared_docs.GRANDFATHERED)[0]
        self.assertEqual(check_shared_docs.violations(self.SHARED, branch), [])
        pin = "deps/dreamail-openpgp-v0.4.0"
        self.assertEqual(check_shared_docs.violations(["CHANGELOG.md"], pin), [])
        self.assertEqual(len(check_shared_docs.violations(self.SHARED, pin)), 2)

    def test_control_characters_cannot_start_a_workflow_command(self):
        errors = check_shared_docs.violations(
            ["docs/pending/x\n::add-mask::y.md"], "fix/a")
        self.assertEqual(len(errors), 1)
        self.assertNotIn("\n", errors[0])

    def git(self, *args: str):
        subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com",
                        "-c", "commit.gpgsign=false", *args],
                       cwd=self._dir.name, check=True, capture_output=True)

    def run_script(self, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run([sys.executable, str(HERE / "check-shared-docs.py"), *args],
                              cwd=self._dir.name, capture_output=True, text=True)

    def test_diff_in_a_repository(self):
        self.git("init", "-q")
        self.write("CHANGELOG.md", "# Changelog\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "base")
        self.write("CHANGELOG.md", "# Changelog\n\n- x\n")
        self.git("commit", "-q", "-am", "edit")
        failed = self.run_script("HEAD~1", "fix/a")
        self.assertEqual(failed.returncode, 1)
        self.assertIn("::error::CHANGELOG.md: edited directly", failed.stdout)
        self.assertEqual(self.run_script("HEAD~1", "docs/collect-1").returncode, 0)
        # Not a pull request into main: nothing to check.
        self.assertEqual(self.run_script("", "fix/a").returncode, 0)
        # A base git cannot resolve fails closed.
        self.assertNotEqual(self.run_script("no-such-commit", "fix/a").returncode, 0)

    def test_workflow_runs_both_checks_on_linux(self):
        text = (REPO / ".github" / "workflows" / "ci.yml").read_text()
        job = re.search(r"^  shared-docs:\n(?P<body>(?:^(?: {4}.*|\s*)\n)+)", text, re.M)
        self.assertIsNotNone(job, "no shared-docs job in ci.yml")
        body = job["body"]
        self.assertIn("    runs-on: ubuntu-24.04\n", body)
        self.assertNotIn("needs:", body)
        self.assertIn("python3 scripts/collect_docs.py --check", body)
        self.assertIn('check-shared-docs.py "$BASE" "$BRANCH"', body)
        self.assertIn("BRANCH: ${{ github.head_ref }}", body)


class UIShardsTests(TempFiles):
    DURATIONS = {"Slow": 300, "Mid": 120, "Quick": 30}

    def case(self, cls: str, status: str = "passed") -> str:
        return f"Test Case '-[DreaMailUITests.{cls} testIt]' {status} (1.0 seconds).\n"

    def test_finds_classes_and_ignores_helpers(self):
        self.write("A.swift", """\
            import XCTest
            final class FooUITests: XCTestCase {}
            class BarUITests : XCTestCase {
                class Nested {}
            }
            @MainActor final class ActorUITests: XCTestCase {}
            private final class HiddenUITests: XCTestCase {}
            struct Helper {}
            final class Page: NSObject {}
            // class CommentedOut: XCTestCase is still prose
            """)
        (Path(self._dir.name) / "Sub").mkdir()
        self.write("Sub/B.swift", "final class DeepUITests: XCTestCase {}\n")
        self.assertEqual(ui_shards.find_classes(Path(self._dir.name)),
                         ["ActorUITests", "BarUITests", "DeepUITests", "FooUITests", "HiddenUITests"])

    def test_duplicate_duration_is_refused(self):
        path = self.write("d.txt", "A 10\nB 20  # note\nA 30\n")
        with self.assertRaisesRegex(ValueError, "A is listed twice"):
            ui_shards.read_durations(path)
        self.assertEqual(ui_shards.read_durations(self.write("ok.txt", "# c\nA 10\n")), {"A": 10.0})

    def test_split_is_balanced_deterministic_and_complete(self):
        classes = ["Quick", "Mid", "Slow", "NewA", "NewB"]
        shards = ui_shards.split(classes, self.DURATIONS, 3)
        self.assertEqual(shards, ui_shards.split(list(reversed(classes)), self.DURATIONS, 3))
        self.assertEqual(sorted(n for shard in shards for n in shard), sorted(classes))
        # Slow alone; unmeasured classes weigh DEFAULT_SECONDS.
        self.assertEqual(shards[0], ["Slow"])

    def test_last_shard_skips_the_others_so_an_unfound_class_still_runs(self):
        shards = [["A"], ["B"], ["C", "D"]]
        self.assertEqual(ui_shards.flags(shards, 0), ["-only-testing:DreaMailUITests/A"])
        self.assertEqual(ui_shards.flags(shards, 2),
                         ["-skip-testing:DreaMailUITests/A", "-skip-testing:DreaMailUITests/B"])

    def test_calendar_switch_classes_stay_out_of_the_shards(self):
        (Path(self._dir.name) / "CalendarSwitch").mkdir()
        self.write("Plain.swift", "final class PlainUITests: XCTestCase {}\n")
        self.write("CalendarSwitch/Panel.swift", "final class PanelUITests: XCTestCase {}\n")
        root = Path(self._dir.name)
        self.assertEqual(ui_shards.find_classes(root), ["PlainUITests"])
        self.assertEqual(ui_shards.find_classes(root, switch=True), ["PanelUITests"])
        # The last shard skips them too, so they never run with the switch off.
        shards = [["A"], ["B"]]
        self.assertEqual(ui_shards.flags(shards, 1, ["PanelUITests"]),
                         ["-skip-testing:DreaMailUITests/A",
                          "-skip-testing:DreaMailUITests/PanelUITests"])
        self.assertEqual(ui_shards.flags(shards, 0, ["PanelUITests"]),
                         ["-only-testing:DreaMailUITests/A"])
        self.assertEqual(ui_shards.calendar_classes(["PanelUITests"]),
                         ["PanelUITests", "SplitDividerUITests"])

    def test_check_calendar_needs_every_class(self):
        classes = ["PanelUITests", "SplitDividerUITests"]
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(ui_shards.check_calendar(
                self.case("PanelUITests") + self.case("SplitDividerUITests"), classes), 0)
            self.assertEqual(ui_shards.check_calendar(self.case("PanelUITests"), classes), 1)
        self.assertIn("SplitDividerUITests is part of the Calendar UI job but ran no test", out.getvalue())

    def test_chat_switch_classes_stay_out_of_the_shards(self):
        root = Path(self._dir.name)
        (root / "CalendarSwitch").mkdir()
        (root / "ChatSwitch").mkdir()
        self.write("Plain.swift", "final class PlainUITests: XCTestCase {}\n")
        self.write("CalendarSwitch/Panel.swift", "final class PanelUITests: XCTestCase {}\n")
        self.write("ChatSwitch/Chat.swift", "final class ChatUITests: XCTestCase {}\n")
        self.assertEqual(ui_shards.find_classes(root), ["PlainUITests"])
        self.assertEqual(ui_shards.find_classes(root, switch=True), ["PanelUITests"])
        self.assertEqual(ui_shards.find_classes(root, switch=True, folder="ChatSwitch"), ["ChatUITests"])

    def test_check_chat_names_the_chat_job(self):
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(ui_shards.check_calendar("", ["ChatUITests"], job="Chat"), 1)
        self.assertIn("ChatUITests is part of the Chat UI job but ran no test", out.getvalue())

    def test_ai_switch_classes_stay_out_of_the_shards(self):
        root = Path(self._dir.name)
        (root / "AISwitch").mkdir()
        self.write("Plain.swift", "final class PlainUITests: XCTestCase {}\n")
        self.write("AISwitch/Write.swift", "final class WriteUITests: XCTestCase {}\n")
        self.assertEqual(ui_shards.find_classes(root), ["PlainUITests"])
        self.assertEqual(ui_shards.find_classes(root, switch=True, folder="AISwitch"), ["WriteUITests"])

    def test_bench_classes_run_in_no_ci_job(self):
        root = Path(self._dir.name)
        (root / "Bench").mkdir()
        self.write("Plain.swift", "final class PlainUITests: XCTestCase {}\n")
        self.write("Bench/Smooth.swift", "final class SmoothUITests: XCTestCase {}\n")
        self.assertEqual(ui_shards.find_classes(root), ["PlainUITests"])
        self.assertEqual(ui_shards.find_classes(root, switch=True, folder="Bench"), ["SmoothUITests"])
        # The real sources: the last shard skips the benchmark, the switch jobs never name it.
        runs = {}
        for args in (["flags", "1", "1"], ["chat"], ["calendar"]):
            out = io.StringIO()
            with redirect_stdout(out):
                self.assertEqual(ui_shards.main(args), 0)
            runs[args[0]] = out.getvalue().split()
        self.assertIn("-skip-testing:DreaMailUITests/SmoothnessBenchUITests", runs["flags"])
        self.assertFalse(any("SmoothnessBench" in f for f in runs["chat"] + runs["calendar"]))

    def test_the_chat_job_runs_the_ai_classes_too(self):
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(ui_shards.main(["chat"]), 0)
        flags = out.getvalue().split()
        self.assertIn("-only-testing:DreaMailUITests/ChatPanelUITests", flags)
        self.assertIn("-only-testing:DreaMailUITests/HelpMeWriteUITests", flags)
        self.assertNotIn("HelpMeWriteUITests", ui_shards.find_classes())
        makefile = (REPO / "Makefile").read_text()
        self.assertIn("$(if $(filter 1,$(UI_CHAT)),DREAMAIL_AI_FEATURES=YES)", makefile)
        # Ask AI's Calendar tool (DEC-171) is tested in the Calendar job.
        self.assertIn("$(if $(filter 1,$(UI_CALENDAR)),DREAMAIL_AI_FEATURES=YES)", makefile)

    def test_repository_has_the_chat_classes(self):
        self.assertIn("ChatPanelUITests", ui_shards.find_classes(switch=True, folder="ChatSwitch"))
        self.assertNotIn("ChatPanelUITests", ui_shards.find_classes())
        self.assertNotIn("ChatPanelUITests", ui_shards.find_classes(switch=True))

    def test_repository_has_the_calendar_classes(self):
        self.assertIn("CalendarPanelUITests", ui_shards.find_classes(switch=True))
        self.assertNotIn("CalendarPanelUITests", ui_shards.find_classes())
        self.assertIn("SplitDividerUITests", ui_shards.find_classes())

    def test_one_shard_runs_everything(self):
        self.assertEqual(ui_shards.flags(ui_shards.split(["A", "B"], {}, 1), 0), [])

    def run_check(self, log: str, shards, index: int) -> tuple[int, str]:
        out = io.StringIO()
        with redirect_stdout(out):
            status = ui_shards.check(log, shards, index)
        return status, out.getvalue()

    def test_check_passes_when_every_assigned_class_ran(self):
        log = self.case("A") + self.case("B", "failed")
        self.assertEqual(self.run_check(log, [["A", "B"], ["C"]], 0)[0], 0)

    def test_check_fails_when_an_assigned_class_ran_nothing(self):
        status, out = self.run_check(self.case("A"), [["A", "B"], ["C"]], 0)
        self.assertEqual(status, 1)
        self.assertIn("B is assigned to UI shard 1 but ran no test", out)

    def test_check_fails_when_another_shards_class_ran(self):
        log = self.case("C") + self.case("A")
        self.assertEqual(self.run_check(log, [["A"], ["C"]], 1)[0], 1)

    def test_check_warns_on_an_unfound_class_in_the_last_shard(self):
        status, out = self.run_check(self.case("C") + self.case("Hidden"), [["A"], ["C"]], 1)
        self.assertEqual(status, 0)
        self.assertIn("::warning::Hidden ran", out)

    def test_bad_shard_numbers_are_refused(self):
        for args in (("0", "3"), ("4", "3"), ("x", "3"), ("1", "")):
            with self.assertRaises(ValueError):
                ui_shards.shard_index(*args)

    def test_repository_classes_and_durations(self):
        # Every source file that subclasses XCTestCase yields a class: one
        # the pattern misses would show here (it would still run, in the
        # last shard, but outside the balance).
        for path in sorted(ui_shards.SOURCES.rglob("*.swift")):
            if re.search(r":\s*XCTestCase\b", path.read_text()):
                self.assertTrue(ui_shards.CLASS.search(path.read_text()), path.name)
        self.assertGreater(len(ui_shards.find_classes()), 1)
        durations = ui_shards.read_durations()
        self.assertTrue(durations)
        self.assertTrue(all(seconds > 0 for seconds in durations.values()))

    def test_workflow_matrix_is_one_consecutive_shard_list(self):
        # UI_SHARDS is strategy.job-total and UI_SHARD is matrix.shard: they
        # agree only while the matrix is exactly `shard: [1, ..., N]`. A
        # second dimension or an include/exclude would leave shards that
        # run nowhere while every job's check passes.
        text = (REPO / ".github" / "workflows" / "ci.yml").read_text()
        job = re.search(r"^  ui-test:\n(?P<body>(?:^(?: {4}.*|\s*)\n)+)", text, re.M)
        self.assertIsNotNone(job, "no ui-test job in ci.yml")
        body = job["body"]
        matrix = re.search(r"^      matrix:\n(?P<keys>(?:^ {8,}.*\n)+)", body, re.M)
        self.assertIsNotNone(matrix, "ui-test has no strategy.matrix")
        keys = [line.strip() for line in matrix["keys"].splitlines() if line.strip()]
        self.assertEqual(len(keys), 1, f"the ui-test matrix must be `shard` alone: {keys}")
        shards = re.fullmatch(r"shard: \[([\d, ]+)\]", keys[0])
        self.assertIsNotNone(shards, keys[0])
        values = [int(v) for v in shards[1].split(",")]
        self.assertEqual(values, list(range(1, len(values) + 1)))
        self.assertIn("UI_SHARD: ${{ matrix.shard }}", body)
        self.assertIn("UI_SHARDS: ${{ strategy.job-total }}", body)
        self.assertIn("ui-shards.py check", body)


# A stand-in for gh: `run list` and `run view ID` answer from runs.json and
# jobs-ID.json next to it, through jq as gh's --jq would; `workflow run` is
# logged and refused, so a test sees whether run-ci.sh would start a run;
# `api .../runs/ID/jobs` answers from attempts-ID.json and fails without one.
FAKE_GH = """\
#!/usr/bin/env python3
import json, os, subprocess, sys
from pathlib import Path
here = Path(os.environ["FAKE_GH_DIR"])
args = sys.argv[1:]
with open(here / "calls.log", "a") as log:
    log.write(" ".join(args) + "\\n")
if args[:2] == ["workflow", "run"]:
    sys.exit(1)
if args[0] == "api":
    path = here / f"attempts-{args[2].split('/runs/')[1].split('/')[0]}.json"
    if not path.exists():
        sys.exit(1)
    data = path.read_text()
else:
    data = (here / "runs.json" if args[:2] == ["run", "list"] else here / f"jobs-{args[2]}.json").read_text()
expr = args[args.index("--jq") + 1]
sys.exit(subprocess.run(["jq", "-r", expr], input=data, text=True).returncode)
"""


@unittest.skipUnless(shutil.which("jq"), "jq not installed")
class RunCIReuseTests(TempFiles):
    """run-ci.sh --reuse counts only unit tests and UI shards that ran and passed."""

    SCRIPT = HERE / "run-ci.sh"

    def run_ci(self, runs: list[dict], jobs: dict[int, list[tuple[str, str]]],
               events: dict[int, str] | None = None, ref: str = "topic"):
        root = Path(self._dir.name)
        gh = root / "gh"
        gh.write_text(FAKE_GH)
        gh.chmod(0o755)
        (root / "runs.json").write_text(json.dumps(runs))
        for run_id, run_jobs in jobs.items():
            (root / f"jobs-{run_id}.json").write_text(json.dumps(
                {"jobs": [{"name": name, "conclusion": conclusion} for name, conclusion in run_jobs],
                 "event": (events or {}).get(run_id, "push"), "status": "completed",
                 "conclusion": "success"}))
        env = {**os.environ, "PATH": f"{root}{os.pathsep}{os.environ['PATH']}", "FAKE_GH_DIR": str(root)}
        result = subprocess.run(["bash", str(self.SCRIPT), "--reuse", ref, "a" * 40],
                                capture_output=True, text=True, env=env, timeout=60)
        calls = (root / "calls.log").read_text()
        return result, "workflow run" in calls

    @staticmethod
    def green(run_id: int, event: str) -> dict:
        return {"databaseId": run_id, "event": event, "status": "completed", "conclusion": "success"}

    FULL = [("Workflow hardening", "success"), ("Unit tests & build", "success"),
            ("UI smoke tests (1 of 4)", "success"), ("UI smoke tests (2 of 4)", "success"),
            ("UI smoke tests (3 of 4)", "success"), ("UI smoke tests (4 of 4)", "success"),
            ("UI tests with Google Calendar on", "success"), ("UI tests with Google Chat on", "success")]

    def test_run_without_the_calendar_job_passed_is_not_reused(self):
        for conclusion in ("failure", "skipped", None):
            with self.subTest(calendar=conclusion):
                jobs = self.FULL[:-2] + self.FULL[-1:] + (
                    [("UI tests with Google Calendar on", conclusion)] if conclusion else [])
                result, dispatched = self.run_ci([self.green(13, "push")], {13: jobs})
                self.assertTrue(dispatched, "a run without the Calendar UI job passed was reused")
                self.assertEqual(result.returncode, 2)

    def test_run_without_the_chat_job_passed_is_not_reused(self):
        for conclusion in ("failure", "skipped", None):
            with self.subTest(chat=conclusion):
                jobs = self.FULL[:-1] + (
                    [("UI tests with Google Chat on", conclusion)] if conclusion else [])
                result, dispatched = self.run_ci([self.green(14, "push")], {14: jobs})
                self.assertTrue(dispatched, "a run without the Chat UI job passed was reused")
                self.assertEqual(result.returncode, 2)

    def test_push_run_with_every_shard_passed_is_reused(self):
        result, dispatched = self.run_ci([self.green(7, "push")], {7: self.FULL})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "7")
        self.assertFalse(dispatched)

    def test_docs_only_push_run_is_not_reused(self):
        skipped = [("Workflow hardening", "success"), ("Unit tests & build", "skipped"),
                   ("UI smoke tests (${{ matrix.shard }} of ${{ strategy.job-total }})", "skipped")]
        result, dispatched = self.run_ci([self.green(8, "push")], {8: skipped})
        self.assertTrue(dispatched, "a run with skipped shards was reused")
        self.assertEqual(result.returncode, 2)

    def test_run_with_a_failed_shard_or_of_another_event_is_not_reused(self):
        failed = self.FULL[:-1] + [("UI smoke tests (4 of 4)", "cancelled")]
        result, dispatched = self.run_ci(
            [self.green(9, "push"), self.green(10, "release")], {9: failed, 10: self.FULL})
        self.assertTrue(dispatched)
        self.assertEqual(result.returncode, 2)

    PROVED = [("Workflow hardening", "success"), ("Changed files", "success"),
              ("Tree proved by run 21", "success"), ("Unit tests & build", "skipped"),
              ("UI smoke tests (${{ matrix.shard }} of ${{ strategy.job-total }})", "skipped"),
              ("UI tests with Google Calendar on", "skipped"), ("UI tests with Google Chat on", "skipped")]

    def test_push_run_skipped_by_proof_is_reused_and_names_the_proving_run(self):
        result, dispatched = self.run_ci([self.green(20, "push")], {20: self.PROVED, 21: self.FULL},
                                         {21: "pull_request"})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "20")
        self.assertIn("pull request run 21", result.stderr)
        self.assertFalse(dispatched)

    def test_push_run_skipped_by_proof_needs_a_full_pull_request_run(self):
        partial = self.FULL[:-1] + [("UI tests with Google Chat on", "skipped")]
        for label, proving, event, claimant in (("partial", partial, "pull_request", "push"),
                                                ("not a pull request", self.FULL, "push", "push"),
                                                ("claimed by a pull request run", self.FULL,
                                                 "pull_request", "pull_request")):
            with self.subTest(label):
                result, dispatched = self.run_ci([self.green(20, claimant)], {20: self.PROVED, 21: proving},
                                                 {20: claimant, 21: event})
                self.assertTrue(dispatched, "a proof by a partial or non-PR run was reused")
                self.assertEqual(result.returncode, 2)

    # Several runs of one commit, added up (DEC-319). A result is (job, conclusion, hour); hour None: never got a runner;
    # conclusion None: still going; hour 0: a runner took the job and ran no step.
    def across(self, attempts: dict[int, list[tuple[str, str, int | None]]], unread: int | None = None,
               event: str = "workflow_dispatch", going: int | None = None, no_runner: int | None = 0):
        root = Path(self._dir.name)
        for old in root.glob("attempts-*.json"):
            old.unlink()
        for run_id, jobs in attempts.items():
            if run_id != unread:
                (root / f"attempts-{run_id}.json").write_text(json.dumps({"jobs": [
                    {"name": name, "run_id": run_id, "conclusion": conclusion,
                     "completed_at": conclusion and f"2026-12-28T{hour or 9:02d}:00:00Z",
                     "steps": [{"name": "Test"}] if hour else [],
                     "runner_id": no_runner if hour is None else 5} for name, conclusion, hour in jobs]}))
        return self.run_ci([{**self.green(i, event), "status": "in_progress" if i == going else "completed",
                             "conclusion": None if i == going else "failure"} for i in attempts],
                           {i: self.FULL for i in attempts})

    def results(self, hour: int, without: tuple[str, ...] = ()) -> list[tuple[str, str, int | None]]:
        return [(name, "cancelled", None) if name in without else (name, "success", hour)
                for name, _ in self.FULL] + [("CI result", "failure", hour)]

    CALENDAR, SHARD = "UI tests with Google Calendar on", "UI smoke tests (3 of 4)"

    def test_jobs_passed_in_different_runs_add_up(self):
        result, dispatched = self.across({31: self.results(2, (self.CALENDAR,)), 30: self.results(1, (self.SHARD,))})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "31")
        self.assertIn(f"{self.CALENDAR}: run 30", result.stderr)
        self.assertIn(f"{self.SHARD}: run 31", result.stderr)
        self.assertFalse(dispatched)

    def test_an_older_failure_passed_later_counts_as_passed(self):
        older = self.results(1, (self.SHARD,)) + [(self.SHARD, "failure", 1)]
        _, dispatched = self.across({31: self.results(2, (self.CALENDAR,)), 30: older})
        self.assertFalse(dispatched)

    def test_a_cancelled_run_and_the_stop_job_do_not_block_the_sum(self):
        # What a cancelled run and a unit failure leave behind (runs 51416719404 and 51971893444).
        cancelled = [("Tree proved by run ${{ needs.changes.outputs.proved }}", "cancelled", None),
                     ("UI smoke tests (${{ matrix.shard }} of ${{ strategy.job-total }})", "cancelled", None),
                     ("Unit tests & build", "failure", 1), ("Stop the run after a unit failure", "cancelled", 1)]
        # 32: cancelled in its first seconds, where GitHub gives a null runner id (run 52127565015).
        attempts = {32: [(name, "cancelled", None) for name, _ in self.FULL[1:]], 31: self.results(2, (self.CALENDAR,)),
                    30: self.results(1, (self.SHARD,)), 29: cancelled}
        for no_runner in (0, None):
            with self.subTest(runner_id=no_runner):
                result, dispatched = self.across(attempts, no_runner=no_runner)
                self.assertFalse(dispatched, result.stderr)

    def test_runs_that_do_not_prove_every_job_do_not_add_up(self):
        lacking = self.results(2, (self.CALENDAR,))
        full = self.results(1, (self.SHARD,))
        cases = {
            "a shard passed in no run": ({31: self.results(2, (self.SHARD,)), 30: full}, {}),
            "a newer failure, its re-run without a runner": (
                {31: lacking + [(self.CALENDAR, "failure", 2)], 30: full}, {}),
            "a newer failure being re-run": (
                {32: [(self.CALENDAR, "failure", 3), (self.CALENDAR, None, None)], 31: lacking, 30: full}, {"going": 32}),
            "a newer job stopped before its first step": (
                {31: lacking + [(self.CALENDAR, "cancelled", 0)], 30: full}, {}),
            "a newer cancelled job that ran": ({31: lacking + [(self.CALENDAR, "cancelled", 2)], 30: full}, {}),
            "a failed check that is not a test": ({31: lacking + [("Shared docs", "failure", 2)], 30: full}, {}),
            "a run that cannot be read": ({31: lacking, 30: full}, {"unread": 30}),
            "pull request runs": ({31: lacking, 30: full}, {"event": "pull_request"}),
            "no Chat job at all": ({31: [j for j in self.results(2) if "Chat" not in j[0]]}, {}),
        }
        for label, (attempts, options) in cases.items():
            with self.subTest(label):
                result, dispatched = self.across(attempts, **options)
                self.assertTrue(dispatched, f"{label}: counted as green")
                self.assertEqual(result.returncode, 2)

    def test_pull_request_run_is_reused_but_not_for_main(self):
        # It tests a merge with its base, not the commit itself.
        for ref, reused in (("topic", "12"), ("main", ""), ("HEAD", "")):
            with self.subTest(ref=ref):
                result, _ = self.run_ci(
                    [{**self.green(11, "pull_request"), "conclusion": "failure"}, self.green(12, "pull_request")],
                    {11: self.FULL, 12: self.FULL}, ref=ref)
                self.assertEqual(result.stdout.strip(), reused)


# A gh with a memory, for the runs of one commit: each run has its attempts
# (lists of jobs) and `next`, the results its next re-runs give to the jobs
# that did not pass. A re-run or a dispatched run goes until `run watch`.
STATEFUL_GH = """\
#!/usr/bin/env python3
import json, os, re, subprocess, sys
from pathlib import Path
here = Path(os.environ["FAKE_GH_DIR"])
args = sys.argv[1:]
line = " ".join(args)
with open(here / "calls.log", "a") as log:
    log.write(line + "\\n")
state = json.loads((here / "state.json").read_text())
if any(re.search(broken, line) for broken in state["broken"]):
    sys.exit(1)

def finish(data=None):
    (here / "state.json").write_text(json.dumps(state))
    if data is None:
        sys.exit(0)
    sys.exit(subprocess.run(["jq", "-r", args[args.index("--jq") + 1]], input=json.dumps(data), text=True).returncode)

def clock():
    state["clock"] += 1
    return f"2026-12-29T00:00:{state['clock']:02d}Z"

def job(run, name, conclusion):
    ran = conclusion is not None
    return {"name": name, "run_id": run["id"], "run_attempt": len(run["attempts"]) + 1, "conclusion": conclusion or "cancelled",
            "steps": [{"name": "Test"}] if ran else [], "runner_id": 7 if ran else 0,
            "started_at": clock(), "completed_at": clock()}

def rerun(run):
    results = run["next"].pop(0)
    # As GitHub does, the jobs that passed are listed again as they were.
    attempt = len(run["attempts"]) + 1
    run["attempts"].append([{**old, "run_attempt": attempt} if old["conclusion"] == "success" else job(run, old["name"], results.get(old["name"], "success"))
                            for old in run["attempts"][-1]])
    run["status"] = "in_progress"

def view(run):
    jobs = run["attempts"][-1]
    done = run["status"] == "completed"
    green = all(j["conclusion"] in ("success", "skipped") for j in jobs)
    return {"databaseId": run["id"], "event": run["event"], "headBranch": run["branch"], "attempt": len(run["attempts"]),
            "status": run["status"], "conclusion": ("success" if green else "failure") if done else None, "jobs": jobs}

def option(name):
    return args[args.index(name) + 1] if name in args else None

if args[:2] == ["workflow", "run"]:
    if not state["dispatch"]:
        sys.exit(1)
    run = {"id": 900 + len(state["runs"]), "event": "workflow_dispatch", "branch": "main", "status": "in_progress",
           "sha": state["heads"][0], "next": state["dispatch"], "attempts": []}
    results = state["dispatch"].pop(0)
    run["attempts"].append([job(run, name, results.get(name, "success")) for name in state["names"]])
    state["runs"].insert(0, run)
    finish()
if args[:2] == ["run", "list"]:
    finish([view(r) for r in state["runs"] if option("--commit") in (None, r["sha"])
            and option("--event") in (None, r["event"]) and option("--branch") in (None, r["branch"])])
if "/git/ref/heads/main" in line:
    finish({"object": {"sha": state["heads"].pop(0) if len(state["heads"]) > 1 else state["heads"][0]}})
run = next(r for r in state["runs"] if str(r["id"]) in re.split("[ /]", line))
if "rerun-failed-jobs" in line:
    if run["status"] != "completed":
        sys.exit(1)
    rerun(run)
    finish()
if args[:2] == ["run", "watch"]:
    run["status"] = "completed"
    finish()
if args[0] == "api":
    finish({"jobs": [j for attempt in run["attempts"] for j in attempt]})
if option("--json") == "attempt" and state["auto"]:
    state["auto"] -= 1
    if state["auto"] == 0:  # rerun-unacquired.yml, at this poll
        rerun(run)
finish(view(run))
"""


@unittest.skipUnless(shutil.which("jq"), "jq not installed")
class RunCIResumeTests(TempFiles):
    """run-ci.sh --reuse resumes a red run of main's head (DEC-327); --check starts nothing."""

    NAMES = [name for name, _ in RunCIReuseTests.FULL]
    CHAT, SHARD = "UI tests with Google Chat on", "UI smoke tests (2 of 4)"
    HEAD = "a" * 40

    def job(self, run_id: int, name: str, conclusion: str | None, second: int) -> dict:
        """CONCLUSION None: the job never got a runner."""
        return {"name": name, "run_id": run_id, "run_attempt": 1, "conclusion": conclusion or "cancelled",
                "steps": [{"name": "Test"}] if conclusion else [], "runner_id": 5 if conclusion else 0,
                "started_at": f"2026-12-28T00:00:{second:02d}Z", "completed_at": f"2026-12-28T01:00:{second:02d}Z"}

    def red(self, results: dict[str, str | None], next_: list[dict] = (), run_id: int = 50, event: str = "push",
            branch: str = "main", status: str = "completed", second: int = 1) -> dict:
        """A run whose jobs passed but for RESULTS."""
        return {"id": run_id, "event": event, "branch": branch, "status": status, "next": list(next_),
                "attempts": [[self.job(run_id, name, results.get(name, "success"), second) for name in self.NAMES]]}

    def run_ci(self, *runs: dict, mode: str = "--reuse", sha: str = HEAD, heads: list[str] | None = None,
               auto: int = 0, dispatch: list[dict] = (), broken: list[str] = (), cwd: str | None = None,
               ref: str = "main"):
        root = Path(self._dir.name)
        (root / "calls.log").write_text("")
        for name, text in (("gh", STATEFUL_GH), ("sleep", "#!/bin/sh\n")):
            (root / name).write_text(text)
            (root / name).chmod(0o755)
        (root / "state.json").write_text(json.dumps({
            "runs": [{"sha": sha, **run} for run in runs], "heads": heads or [self.HEAD], "auto": auto, "dispatch": list(dispatch),
            "broken": list(broken), "names": self.NAMES, "clock": 0}))
        env = {**os.environ, "PATH": f"{root}{os.pathsep}{os.environ['PATH']}", "FAKE_GH_DIR": str(root)}
        result = subprocess.run(["bash", str(HERE / "run-ci.sh"), mode, ref, sha],
                                capture_output=True, text=True, env=env, timeout=120, cwd=cwd)
        calls = (root / "calls.log").read_text()
        return result, calls.count("rerun-failed-jobs"), calls.count("workflow run")

    def test_jobs_without_a_runner_are_rerun_not_the_whole_ci(self):
        result, reruns, started = self.run_ci(self.red({self.CHAT: None}, [{}]))
        self.assertEqual((result.returncode, reruns, started), (0, 1, 0), result.stderr)
        self.assertEqual(result.stdout.strip(), "50")

    def test_a_rerun_refused_because_another_one_started_is_followed(self):
        # The automatic re-run came first and shows up at the third look.
        result, reruns, started = self.run_ci(self.red({self.CHAT: None}, [{}]), auto=3,
                                              broken=["rerun-failed-jobs"])
        self.assertEqual((result.returncode, reruns, started), (0, 1, 0), result.stderr)

    def test_one_real_failure_is_rerun_once(self):
        result, reruns, started = self.run_ci(self.red({self.SHARD: "failure"}, [{}]))
        self.assertEqual((result.returncode, reruns, started), (0, 1, 0), result.stderr)

    UNIT = "Unit tests & build"

    def test_a_job_stopped_by_a_unit_failure_did_not_fail(self):
        # stop-on-unit-failure cancels the UI jobs: the shard's own first failure comes later.
        stopped = {self.UNIT: "failure", self.SHARD: "cancelled", self.CHAT: "cancelled"}
        result, reruns, started = self.run_ci(self.red(stopped, [{self.SHARD: "failure"}, {}]))
        self.assertEqual((result.returncode, reruns, started), (0, 2, 0), result.stderr)
        # Its second one is final, and so is the unit tests' second one.
        for second, third, named in (({self.SHARD: "failure"}, {self.SHARD: "failure"}, self.SHARD),
                                     ({**stopped}, {}, self.UNIT)):
            with self.subTest(named=named):
                result, _, _ = self.run_ci(self.red(stopped, [second, third, {}]))
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn(f"failed again after its re-run: {named}.", result.stderr)
        # An attempt that lists it again, next to unit tests that passed, does not make it a failure.
        run = self.red(stopped, [{self.SHARD: "failure"}, {}])
        run["attempts"].append([{**(self.job(50, self.UNIT, "success", 9) if j["name"] == self.UNIT else j),
                                 "run_attempt": 2} for j in run["attempts"][0]])
        result, _, _ = self.run_ci(run)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_a_second_real_failure_ends_as_a_failure_and_names_the_job(self):
        for first, second in (("failure", "failure"), ("cancelled", "failure"), ("failure", "timed_out")):
            with self.subTest(first=first, second=second):
                result, reruns, started = self.run_ci(
                    self.red({self.SHARD: first}, [{self.SHARD: second}, {}]))
                self.assertEqual((result.returncode, reruns, started), (1, 1, 0), result.stderr)
                self.assertIn(f"failed again after its re-run: {self.SHARD}.", result.stderr)
                self.assertIn("gh run rerun 50 --failed", result.stderr)
                self.assertEqual(result.stdout.strip(), "50")

    def test_a_failure_in_two_runs_of_the_commit_is_a_second_failure(self):
        result, reruns, started = self.run_ci(
            self.red({self.SHARD: "failure"}, run_id=51, event="workflow_dispatch", second=2),
            self.red({self.SHARD: "failure"}))
        self.assertEqual((result.returncode, reruns, started), (1, 0, 0), result.stderr)

    def test_a_failure_an_attempt_only_lists_again_counts_once(self):
        # Another job was re-run alone: attempt 2 lists this failure as it was.
        run = self.red({self.SHARD: "failure", self.CHAT: None}, [{}])
        run["attempts"].append([self.job(50, self.CHAT, "success", 9) if j["name"] == self.CHAT else j
                                for j in run["attempts"][0]])
        result, reruns, started = self.run_ci(run)
        self.assertEqual((result.returncode, reruns, started), (0, 1, 0), result.stderr)

    def test_a_missing_runner_after_a_real_failure_is_not_the_second_failure(self):
        result, reruns, started = self.run_ci(self.red({self.SHARD: "failure"}, [{self.SHARD: None}, {}]))
        self.assertEqual((result.returncode, reruns, started), (0, 2, 0), result.stderr)

    def test_jobs_that_never_get_a_runner_end_red(self):
        result, reruns, started = self.run_ci(self.red({self.SHARD: None}, [{self.SHARD: None}] * 9))
        self.assertEqual((result.returncode, reruns, started), (1, 4, 0), result.stderr)

    def test_a_run_still_going_is_waited_for(self):
        result, reruns, started = self.run_ci(self.red({}, status="in_progress"))
        self.assertEqual((result.returncode, reruns, started), (0, 0, 0), result.stderr)

    def test_an_older_commit_is_never_rerun_and_starts_nothing(self):
        # A run started on main would test its new head. Also when main moves meanwhile.
        for label, heads, results in (("before", ["b" * 40], {self.SHARD: "failure"}),
                                      ("meanwhile", [self.HEAD, "b" * 40], {self.SHARD: None}),
                                      ("unknown", None, {self.SHARD: "failure"})):
            with self.subTest(label):
                result, reruns, started = self.run_ci(self.red(results, [{}]), heads=heads, dispatch=[{}],
                                                      broken=[] if heads else ["git/ref/heads/main"])
                self.assertEqual((result.returncode, reruns, started), (2, 0, 0), result.stderr)
                self.assertIn("None started", result.stderr)

    def test_a_failed_lookup_starts_the_whole_ci(self):
        for broken in ("--branch main", "runs/50/jobs", "rerun-failed-jobs"):
            with self.subTest(broken=broken):
                result, _, started = self.run_ci(self.red({self.SHARD: "failure"}, [{}]), broken=[broken],
                                                 dispatch=[{}])
                self.assertEqual((result.returncode, started), (0, 1), result.stderr)

    def test_a_run_of_another_branch_or_event_is_not_resumed(self):
        for options in ({"branch": "other", "event": "workflow_dispatch"}, {"event": "pull_request"},
                        {"event": "release"}):
            with self.subTest(**options):
                result, reruns, started = self.run_ci(self.red({self.SHARD: "failure"}, [{}], **options),
                                                      dispatch=[{}])
                self.assertEqual((result.returncode, reruns, started), (0, 0, 1), result.stderr)

    def test_a_green_run_without_a_shard_starts_the_whole_ci(self):
        run = self.red({})
        run["attempts"][0] = [j for j in run["attempts"][0] if j["name"] != self.SHARD]
        result, reruns, started = self.run_ci(run, dispatch=[{}])
        self.assertEqual((result.returncode, reruns, started), (0, 0, 1), result.stderr)

    def test_a_run_started_here_is_resumed_too(self):
        result, reruns, started = self.run_ci(dispatch=[{self.SHARD: "failure"}, {}])
        self.assertEqual((result.returncode, reruns, started), (0, 1, 1), result.stderr)
        self.assertEqual(result.stdout.strip(), "900")
        result, reruns, started = self.run_ci(dispatch=[{self.SHARD: "failure"}, {self.SHARD: "failure"}])
        self.assertEqual((result.returncode, reruns, started), (1, 1, 1), result.stderr)
        self.assertEqual(result.stdout.strip(), "900")

    def test_a_detached_checkout_stands_for_main(self):
        # `make ui-test-ci` passes HEAD there, a name no run can be started on.
        failed = self.red({self.SHARD: "failure"}, [{}])
        for label, runs, heads, expected in (("main moved", [failed], ["b" * 40], (2, 0, 0)),
                                             ("nothing to resume", [], None, (0, 0, 1)),
                                             ("a red run", [failed], None, (0, 1, 0))):
            with self.subTest(label):
                result, reruns, started = self.run_ci(*runs, heads=heads, dispatch=[{}], ref="HEAD")
                self.assertEqual((result.returncode, reruns, started), expected, result.stderr)
                if started:
                    self.assertIn("workflow run ci.yml --ref main\n", (Path(self._dir.name) / "calls.log").read_text())

    # --check: the verdict for a release run.
    def repository(self) -> tuple[str, dict[str, str]]:
        """A checkout whose origin/main has a merge commit; its commits by name."""
        root = Path(self._dir.name) / "repo"
        root.mkdir()

        def git(*args: str) -> str:
            return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *args], cwd=root,
                                  capture_output=True, text=True, check=True).stdout.strip()

        git("init", "-q", "-b", "main")
        commits = {}
        for name, start in (("older", None), ("merged", "older"), ("unmerged", "older")):
            if start:
                git("switch", "-q", "--detach", commits[start])
            git("commit", "-q", "--allow-empty", "-m", name)
            commits[name] = git("rev-parse", "HEAD")
        git("switch", "-q", "main")
        git("merge", "-q", "--no-ff", "-m", "merge", commits["merged"])
        commits["head"] = git("rev-parse", "HEAD")
        git("update-ref", "refs/remotes/origin/main", "HEAD")
        return str(root), commits

    def test_check_gives_the_gates_verdict_and_starts_nothing(self):
        repo, commits = self.repository()
        partial = self.red({})
        partial["attempts"][0] = [j for j in partial["attempts"][0] if j["name"] != self.SHARD]
        proving = self.red({}, run_id=21, event="pull_request")
        proved = {**self.red({}), "attempts": [[self.job(50, "Tree proved by run 21", "success", 1)]]}
        summed = [self.red({self.CHAT: None}, run_id=51, event="workflow_dispatch", second=2),
                  self.red({self.SHARD: "failure"})]
        cases = [("a full green run", commits["head"], [self.red({})], [], 0),
                 ("an older commit of main", commits["older"], [self.red({})], [], 0),
                 ("tree proof", commits["head"], [proved, proving], [], 0),
                 ("tree proof by a partial run", commits["head"],
                  [proved, {**partial, "id": 21, "event": "pull_request"}], [], 1),
                 ("jobs of two runs", commits["head"], summed, [], 0),
                 ("a failed job", commits["head"], [self.red({self.SHARD: "failure"}, [{}])], [], 1),
                 ("a job without a runner", commits["head"], [self.red({self.SHARD: None}, [{}])], [], 1),
                 ("a run still going", commits["head"], [self.red({self.SHARD: None}, status="in_progress")], [], 1),
                 ("a missing shard", commits["head"], [partial], [], 1),
                 ("only a pull request run", commits["head"], [self.red({}, event="pull_request")], [], 1),
                 ("only a release run", commits["head"], [self.red({}, event="release")], [], 1),
                 ("no run", commits["head"], [], [], 1),
                 ("an API error", commits["head"], [self.red({})], ["run list"], 1),
                 ("an API error on the jobs", commits["head"], [self.red({})], ["run view", "/jobs"], 1),
                 ("a tag on a branch", commits["unmerged"], [self.red({})], [], 1),
                 ("a tag on a merged branch's commit", commits["merged"], [self.red({})], [], 1),
                 ("not a commit id", "main", [self.red({})], [], 1)]
        for label, sha, runs, broken, expected in cases:
            for ref in ("main", "HEAD"):
                with self.subTest(label, ref=ref):
                    result, reruns, started = self.run_ci(*runs, mode="--check", sha=sha, broken=broken,
                                                          dispatch=[{}], cwd=repo, ref=ref)
                    self.assertEqual((result.returncode, reruns, started), (expected, 0, 0), result.stderr)


class CIWorkflowShapeTests(unittest.TestCase):
    """The parts of ci.yml that decide which runs exist and which get cancelled."""

    TEXT = (REPO / ".github" / "workflows" / "ci.yml").read_text()

    def job(self, name: str) -> str:
        job = re.search(rf"^  {name}:\n(?P<body>(?:^(?: {{4}}.*|\s*)\n)+)", self.TEXT, re.M)
        self.assertIsNotNone(job, f"no {name} job in ci.yml")
        return job["body"]

    def test_main_push_runs_share_a_group_and_release_runs_are_never_cancelled(self):
        # A push run on main shares `push:main` (a newer push cancels it); a
        # manual run on main or a run on a tag gets a group of its own (its
        # run id); every other run shares its branch's group; a fork's pull
        # request is `pr:N`. No branch name can hold a colon.
        group = re.search(r"^concurrency:\n  group: (.+)\n  cancel-in-progress: true$",
                          self.TEXT, re.M)
        self.assertIsNotNone(group, "ci.yml lost its top-level concurrency block")
        self.assertIn("${{ github.event_name == 'push' && github.ref == 'refs/heads/main'"
                      " && 'push:main' || (github.ref == 'refs/heads/main' || "
                      "startsWith(github.ref, 'refs/tags/')) && format('run:{0}', "
                      "github.run_id) ||", group[1])
        self.assertIn("(github.event_name == 'pull_request' && github.event.pull_request"
                      ".head.repo.full_name != github.repository) && format('pr:{0}', "
                      "github.event.pull_request.number) ||", group[1])
        self.assertTrue(group[1].endswith("|| github.head_ref || github.ref_name }}"), group[1])

    def test_a_cancellable_main_run_compares_with_the_last_green_main_run(self):
        # Push runs on main cancel each other, so each compares with the last
        # commit whose run passed, never with the commit before the push.
        body = self.job("changes")
        self.assertNotIn("github.event.before", body)
        self.assertIn("      actions: read\n", body)
        self.assertIn("runs?branch=main&status=success&", body)
        self.assertIn("^[0-9a-f]{40}$", body)
        self.assertIn("github.event_name == 'push' && steps.green.outputs.sha || ''", body)

    @unittest.skipUnless(shutil.which("jq"), "jq is not installed")
    def test_the_base_is_the_newest_green_push_or_manual_run(self):
        # DEC-298: a manual run counts; a fork's pull request from its `main` does not.
        jq = re.search(r"--jq '(\[\.workflow_runs.+?)'\)", self.job("changes"))
        self.assertIsNotNone(jq, "the lookup of the last green run changed")
        for events, expected in ((["pull_request", "workflow_dispatch", "push"], "1"),
                                 (["push", "workflow_dispatch"], "0"),
                                 (["pull_request", "release"], ""), ([], "")):
            with self.subTest(events=events):
                runs = [{"event": e, "head_sha": str(i)} for i, e in enumerate(events)]
                out = subprocess.run(["jq", "-r", jq[1]], input=json.dumps({"workflow_runs": runs}),
                                     capture_output=True, text=True, check=True).stdout
                self.assertEqual(out.strip(), expected)

    def test_a_push_skipped_by_proof_names_the_proving_run(self):
        # DEC-258: the proof decides only on a push to main; its job's name
        # carries the run id that run-ci.sh reads, and CI result needs it.
        changes = self.job("changes")
        self.assertIn("proved: ${{ steps.proof.outputs.run }}", changes)
        self.assertIn("tree-proof.py \"$BASE\"", changes)
        self.assertIn("if: github.event_name == 'push' && github.ref == 'refs/heads/main'"
                      " && steps.green.outputs.sha != ''", changes)
        self.assertIn("name: ci-tree-${{ steps.tree.outputs.tree }}", changes)
        proof = self.job("tree-proof")
        self.assertIn("    name: Tree proved by run ${{ needs.changes.outputs.proved }}\n", proof)
        self.assertIn("GITHUB_STEP_SUMMARY", proof)
        self.assertRegex(self.job("ci-result"), r"needs: \[[^]]*\btree-proof\b")

    def test_a_release_skips_the_macos_jobs_only_when_proved(self):
        # DEC-327: run the workflow's own steps with a stand-in run-ci.sh.
        changes = self.job("changes")
        self.assertIn("      - name: Check whether the released commit already passed\n        id: released\n"
                      "        if: github.event_name == 'release'\n", changes)
        self.assertIn("          RELEASED: ${{ steps.released.outputs.proved }}\n", changes)
        self.assertEqual(re.findall(r"^ +(?:actions|contents): .+$", changes, re.M),
                         ["      contents: read", "      actions: read"])

        def script(step: str) -> str:
            body = re.search(rf"        id: {step}\n(?:        .*\n)*?        run: \|\n((?: {{10}}.*\n)+)", changes)
            self.assertIsNotNone(body, step)
            return re.sub(r"^ {10}", "", body[1], flags=re.M)

        for status, build in ((0, "build=false"), (1, "build=true"), (2, "build=true")):
            with self.subTest(status=status), tempfile.TemporaryDirectory() as tmp:
                scripts = Path(tmp) / ".github" / "scripts"
                scripts.mkdir(parents=True)
                (scripts / "run-ci.sh").write_text(f'#!/bin/sh\necho "$@" > {tmp}/asked\necho 7\nexit {status}\n')
                (scripts / "run-ci.sh").chmod(0o755)
                shutil.copy(HERE / "needs-build.py", scripts)
                output = Path(tmp) / "output"
                output.write_text("")
                env = {**os.environ, "GITHUB_OUTPUT": str(output), "GITHUB_STEP_SUMMARY": f"{tmp}/summary",
                       "GITHUB_SHA": SHA, "PROVED": "", "BASE": ""}
                subprocess.run(["bash", "-e", "-c", script("released")], cwd=tmp, env=env, check=True)
                self.assertEqual((Path(tmp) / "asked").read_text(), f"--check main {SHA}\n")
                released = "true" if "proved=true\n" in output.read_text() else ""
                subprocess.run(["bash", "-e", "-c", script("decide")], cwd=tmp, env={**env, "RELEASED": released},
                               check=True, capture_output=True)
                self.assertEqual(output.read_text().splitlines()[-1], build)

    def test_a_pull_request_run_is_the_whole_ci(self):
        # The UI shards run on every event, skipped only with the unit tests
        # for a docs-only change.
        condition = "${{ !cancelled() && needs.changes.outputs.build != 'false' }}"
        for name in ("test", "ui-test", "ui-test-calendar", "ui-test-chat"):
            with self.subTest(job=name):
                body = self.job(name)
                self.assertIn("    needs: changes\n", body)
                self.assertIn(f"    if: {condition}\n", body)
        # The Calendar UI job runs on macOS 27 (owner's decision).
        calendar = self.job("ui-test-calendar")
        self.assertIn("    runs-on: xcode-27\n", calendar)
        self.assertIn("DEVELOPER_DIR: /Applications/Xcode_27.2.app/Contents/Developer", calendar)


class IntegrateOpenPGPTests(unittest.TestCase):
    """The edits of integrate-openpgp.py, on the repository's own files."""

    COMMIT = "a" * 40
    CHECKSUM = "b" * 64

    def setUp(self):
        self.project = (REPO / "project.yml").read_text()
        self.dependencies = (REPO / "docs" / "DEPENDENCIES.md").read_text()
        self.changelog = (REPO / "CHANGELOG.md").read_text()

    def new(self, **overrides):
        values = {"version": "9.8.7", "commit": self.COMMIT, "checksum": self.CHECKSUM,
                  "date": "1 January 2030", "pgp": "1.2.3", "licence": "MIT OR Apache-2.0",
                  "crates": 150, "advisories": []}
        return {**values, **overrides}

    def old(self):
        return {"version": integrate_openpgp.current_release(self.dependencies),
                "commit": integrate_openpgp.current_pin(self.project), "checksum": "c" * 64}

    def test_project_pin_and_comment(self):
        edited = integrate_openpgp.edit_project(self.project, "9.8.7", self.COMMIT)
        self.assertEqual(integrate_openpgp.current_pin(edited), self.COMMIT)
        self.assertIn("Release v9.8.7, pinned", edited)
        # GRDB's pin is untouched.
        grdb = re.search(r"^  GRDB:\n    url: \S+\n    revision: (\S+)$", self.project, re.M).group(0)
        self.assertIn(grdb, edited)

    def test_dependencies_only_the_openpgp_section(self):
        edited = integrate_openpgp.edit_dependencies(self.dependencies, self.old(), self.new())
        start, end = integrate_openpgp.openpgp_section(self.dependencies)
        self.assertEqual(edited[:start], self.dependencies[:start])
        self.assertTrue(edited.endswith(self.dependencies[end:]))
        section = integrate_openpgp.section(edited)
        for text in ("| Release | `v9.8.7` |", f"`{self.COMMIT}`", f"`{self.CHECKSUM}`",
                     "| Recorded | 1 January 2030 |", "(`pgp` =1.2.3, MIT OR Apache-2.0) and 150 crates",
                     "from the `v9.8.7` GitHub release", "Recorded for `v9.8.7`"):
            self.assertIn(text, section)
        self.assertEqual(integrate_openpgp.current_release(edited), "9.8.7")
        self.assertTrue(all(len(line) <= 76 for line in section.split("Recorded for `v9.8.7`")[1]
                            .split("\n\n")[0].splitlines()))

    def test_advisories_read_from_the_table(self):
        row = "| Accepted advisories (DEC-051) | "
        self.assertIn(row, self.dependencies)
        self.assertEqual(integrate_openpgp.table_advisories(self.dependencies), [])
        self.assertEqual(integrate_openpgp.table_advisories(self.dependencies.replace(
            row, row + "RUSTSEC-2023-0071 (`rsa`), RUSTSEC-2026-0387; ")),
                         ["RUSTSEC-2023-0071", "RUSTSEC-2026-0387"])

    def test_changelog_entry_first_under_unreleased(self):
        edited = integrate_openpgp.edit_changelog(self.changelog, "9.8.7", "1.2.3")
        after = edited.split("## [Unreleased]\n\n", 1)[1]
        self.assertTrue(after.startswith("- The OpenPGP library moves to v9.8.7"))

    def test_missing_row_fails(self):
        with self.assertRaises(integrate_openpgp.Failure):
            integrate_openpgp.edit_dependencies(
                self.dependencies.replace("| Recorded |", "| Noted |"), self.old(), self.new())

    def test_package_fields(self):
        manifest = 'let version = "1.2.3"\nlet checksum = "' + self.CHECKSUM + '"\n'
        self.assertEqual(integrate_openpgp.package_fields(manifest), ("1.2.3", self.CHECKSUM))
        with self.assertRaises(integrate_openpgp.Failure):
            integrate_openpgp.package_fields("let version = v\n")


    def test_pinning_commit_is_the_one_that_set_the_version(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)

            def commit(manifest):
                (repo / "Package.swift").write_text(manifest)
                subprocess.run(["git", "add", "Package.swift"], cwd=repo, check=True)
                subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid",
                                "commit", "-qm", "c"], cwd=repo, check=True)
                return subprocess.run(["git", "rev-parse", "HEAD"], cwd=repo, check=True,
                                      capture_output=True, text=True).stdout.strip()

            subprocess.run(["git", "init", "-q"], cwd=repo, check=True)
            commit('let version = "0.0.0"  // no release yet\n')
            setter = commit('let version = "1.0.0"\nlet checksum = "' + self.CHECKSUM + '"\n')
            commit('// renamed\nlet version = "1.0.0"\nlet checksum = "' + self.CHECKSUM + '"\n')
            self.assertEqual(integrate_openpgp.pinning_commit(repo, "1.0.0", "HEAD"), setter)
            with self.assertRaisesRegex(integrate_openpgp.Failure, "pull request merged"):
                integrate_openpgp.pinning_commit(repo, "2.0.0", "HEAD")

    def test_pipeline_paths(self):
        for path in (".github", "scripts", ".cargo", "rust/.cargo", "rust/deny.toml",
                     "rust/rust-toolchain.toml", "rust/rust-toolchain"):
            self.assertIn(path, integrate_openpgp.PIPELINE)

    def test_manifest_shape_ignores_only_version_and_checksum(self):
        a = 'let version = "1.0.0"\nlet checksum = "' + self.CHECKSUM + '"\nproducts\n'
        b = 'let version = "1.0.1"\nlet checksum = "' + "d" * 64 + '"\nproducts\n'
        self.assertEqual(integrate_openpgp.manifest_shape(a), integrate_openpgp.manifest_shape(b))
        self.assertNotEqual(integrate_openpgp.manifest_shape(a),
                            integrate_openpgp.manifest_shape(b + '.package(url: "x", branch: "main")\n'))

    def test_deny_advisories_both_forms(self):
        text = ('[advisories]\nignore = [\n  { id = "RUSTSEC-2023-0071", reason = "r" },\n'
                '  "RUSTSEC-2026-0001",\n  # { id = "RUSTSEC-1999-0001" },\n]\n')
        self.assertEqual(integrate_openpgp.deny_advisories(text),
                         ["RUSTSEC-2023-0071", "RUSTSEC-2026-0001"])

    def test_values_are_inserted_literally(self):
        edited = integrate_openpgp.edit_dependencies(
            self.dependencies, self.old(), self.new(licence="MIT \\g<0> \\n"))
        self.assertIn("(`pgp` =1.2.3, MIT \\g<0> \\n) and 150 crates", edited)

    def test_licence_and_version_patterns(self):
        self.assertTrue(integrate_openpgp.LICENCE.match("MIT OR Apache-2.0"))
        self.assertFalse(integrate_openpgp.LICENCE.match("MIT\n## Injected"))
        self.assertFalse(integrate_openpgp.LICENCE.match("MIT [x](https://e.invalid) @someone"))
        self.assertFalse(integrate_openpgp.SEMVER.match("\u0663.0.0"))

    def test_review_reasons(self):
        m = 'let version = "1.0.0"\nlet checksum = "' + self.CHECKSUM + '"\nproducts\n'
        m2 = m.replace("1.0.0", "1.0.1")
        adv = ["RUSTSEC-2023-0071"]
        reasons = integrate_openpgp.review_reasons
        self.assertEqual(reasons(m2, m, [], adv, adv), [])
        self.assertEqual(len(reasons(m2 + "targets\n", m, [], adv, adv)), 1)
        self.assertIn("`.github/workflows/release.yml`",
                      reasons(m2, m, [".github/workflows/release.yml"], adv, adv)[0])
        self.assertIn("advisories", reasons(m2, m, [], adv, adv + ["RUSTSEC-2026-0001"])[0])
        self.assertEqual(len(reasons(m2 + "x\n", m, ["scripts/a.sh"], adv, [])), 3)

    def test_deny_advisories_rejects_free_text(self):
        with self.assertRaises(integrate_openpgp.Failure):
            integrate_openpgp.deny_advisories('[advisories]\nignore = ["approved in DEC-051 @someone"]\n')

class UIWatchdogTests(TempFiles):
    """ui-watchdog.sh --check: the WindowServer deadlock, from the lines of
    the spindump XCTest took in run 47499017380 (job Calendar)."""

    MAIN_STUCK = ('  Thread 0x360    DispatchQueue "com.apple.main-thread"(1)    Thread name '
                  '"ws_main_thread"    479 samples (1-479)    priority 79 (base 79)    '
                  'last ran 61.230s ago\n')
    MAIN_RUNNING = ('  Thread 0x360    DispatchQueue "com.apple.main-thread"(1)    Thread name '
                    '"ws_main_thread"    479 samples (1-479)    priority 79 (base 79)    '
                    'cpu time 0.412s\n')
    DELETE = ('    *479  AppleParavirtResource::deleteHostResourceID(unsigned int) + 268 '
              '(AppleParavirtGPUIOGPUFamily + 112744) [0xfffffe00086b4fe8]\n')

    def check(self, text: str) -> int:
        dump = Path(self._dir.name) / "spindump.txt"
        dump.write_text("Process:          WindowServer [167]\n" + text)
        return subprocess.run(["bash", str(HERE / "ui-watchdog.sh"), "--check", str(dump)],
                              capture_output=True).returncode

    def test_stuck_main_thread_and_host_delete_is_the_deadlock(self):
        self.assertEqual(self.check(self.MAIN_STUCK + self.DELETE), 0)

    def test_running_main_thread_is_not(self):
        self.assertNotEqual(self.check(self.MAIN_RUNNING + self.DELETE), 0)

    def test_main_thread_idle_under_30_s_is_not(self):
        self.assertNotEqual(self.check(self.MAIN_STUCK.replace("61.230s", "4.100s") + self.DELETE), 0)

    def test_no_host_delete_is_not(self):
        self.assertNotEqual(self.check(self.MAIN_STUCK), 0)

    TIMEOUT = ("Test Case '-[DreaMailUITests.A b]' exceeded execution time allowance "
               "of 3 minutes.\n")

    def trigger(self, text: str, checked: int | None = None) -> int:
        log = Path(self._dir.name) / "ui-tests.log"
        log.write_text(text)
        extra = [] if checked is None else [str(checked)]
        return subprocess.run(["bash", str(HERE / "ui-watchdog.sh"), "--trigger", str(log), *extra],
                              capture_output=True).returncode

    def test_a_checked_timeout_does_not_start_another_check(self):
        # A healthy dump after the first timeout: the watchdog waits on.
        self.assertNotEqual(self.trigger(self.TIMEOUT, checked=1), 0)

    def test_a_later_timeout_starts_a_new_check(self):
        self.assertEqual(self.trigger(self.TIMEOUT + "Test Case '-[A b]' passed.\n"
                                      + self.TIMEOUT, checked=1), 0)

    def test_launch_failure_starts_the_check(self):
        self.assertEqual(self.trigger(
            "Application 'io.github.bateman.DreaMail.uitest' does not have a process ID\n"), 0)

    def test_test_timeout_starts_the_check(self):
        # Run 48050781205: the deadlock began mid-test, with no launch failure.
        self.assertEqual(self.trigger(
            "Test Case '-[DreaMailUITests.ComposeFooterUITests "
            "testAReopenedDraftIsTheFloatingCardWithItsSignatureOnce]' exceeded execution "
            "time allowance of 3 minutes. The test may have hung\n"), 0)

    def test_passing_log_does_not(self):
        self.assertNotEqual(self.trigger("Test Case '-[A b]' passed (3.1 seconds).\n"), 0)


if __name__ == "__main__":
    unittest.main()
