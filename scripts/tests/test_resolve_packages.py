"""scripts/resolve-packages.sh: only the package download is tried again, and
a download that keeps failing fails.

    python3 -m unittest discover -s scripts/tests -v
"""

import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent
SCRIPT = REPO / "scripts" / "resolve-packages.sh"
# Fails as many times as the file `fail` says.
XCODEBUILD = """#!/bin/sh
echo "$@" >> calls
left=$(cat fail)
[ "$left" = 0 ] && { mkdir -p packages; exit 0; }
echo $((left - 1)) > fail
exit 74
"""


class ResolvePackagesTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for name, text in (("xcodebuild", XCODEBUILD), ("sleep", '#!/bin/sh\necho "$1" >> sleeps\n')):
            (self.root / name).write_text(text)
            (self.root / name).chmod(0o755)
        (self.root / "project.yml").write_text("packages: 1\n")

    def resolve(self, fail: int) -> tuple[int, int, int]:
        """Exit status, xcodebuild calls and pauses."""
        for name in ("calls", "sleeps"):
            (self.root / name).write_text("")
        (self.root / "fail").write_text(str(fail))
        status = subprocess.run([str(SCRIPT), "packages", "-project", "P.xcodeproj"], cwd=self.root, capture_output=True,
                                env={**os.environ, "PATH": f"{self.root}{os.pathsep}{os.environ['PATH']}"}).returncode
        calls = (self.root / "calls").read_text().splitlines()
        self.assertEqual(set(calls), {"-resolvePackageDependencies -clonedSourcePackagesDirPath packages "
                                      "-project P.xcodeproj"} if calls else set())
        return status, len(calls), len((self.root / "sleeps").read_text().split())

    def test_a_failed_download_is_tried_again_after_a_pause(self):
        self.assertEqual(self.resolve(fail=2), (0, 3, 2))

    def test_a_download_that_keeps_failing_fails(self):
        self.assertEqual(self.resolve(fail=99), (1, 4, 3))
        self.assertEqual(self.resolve(fail=0), (0, 1, 0), "a failure was recorded as done")

    def test_nothing_runs_again_until_the_pins_change(self):
        self.assertEqual(self.resolve(fail=0), (0, 1, 0))
        self.assertEqual(self.resolve(fail=0), (0, 0, 0))
        (self.root / "project.yml").write_text("packages: 2\n")
        self.assertEqual(self.resolve(fail=0), (0, 1, 0))

    def test_every_build_and_test_target_resolves_first(self):
        makefile = (REPO / "Makefile").read_text()
        for target in re.findall(r"^([a-z-]+):[^\n]*\n(?:[\t#][^\n]*\n)*?\t[^\n]*xcodebuild (?:build|test) ", makefile, re.M):
            with self.subTest(target=target):
                rule = re.search(rf"^{target}:.*\n(?:[\t#].*\n)*", makefile, re.M)[0]
                self.assertTrue(re.match(r"[a-z-]+:.*\bpackages\b", rule)
                                or rule.index("resolve-packages.sh") < rule.index("xcodebuild build"))


if __name__ == "__main__":
    unittest.main()
