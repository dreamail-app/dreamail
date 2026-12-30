"""`make release` with every outside command replaced by a stand-in: the CI gate
runs next to the local tests and the build, and nothing is published unless
all of them passed on the commit the release started from.

    python3 -m unittest discover -s scripts/tests -v
"""

from __future__ import annotations  # the unit tests run this under Python 3.9

import fcntl
import os
import pty
import shutil
import signal
import subprocess
import tempfile
import termios
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent

# Each part appends "<part> start" and "<part> end" to events, runs the shell
# text in <part>.do in between, and fails when that does.
PART = """part() {
  echo "$1 start" >> "$STUBS/events"
  if [ -f "$STUBS/$1.do" ]; then . "$STUBS/$1.do" || exit 1; fi
  echo "$1 end" >> "$STUBS/events"
}
wait_for() {
  for _ in $(seq 1 200); do grep -qx "$1" "$STUBS/events" && return 0; sleep 0.1; done
  return 1
}
"""
STUBS = {
    "xcodebuild": PART + """case "$*" in
  *-resolvePackageDependencies*) mkdir -p build/dd.noindex/SourcePackages build/ddship.noindex/SourcePackages ;;
  test*) part test ;;
  build*"-configuration Release"*) part build
    for arg; do case "$arg" in DREAMAIL_COMMIT=*) echo "${arg#*=}" > "$STUBS/commit" ;; esac; done
    helper=build/ddship.noindex/Build/Products/Release/DreaMail.app/Contents/Library/DreaMailRelauncher.app/Contents/MacOS
    mkdir -p "$helper"; echo x > "$helper/DreaMailRelauncher"; chmod +x "$helper/DreaMailRelauncher" ;;
esac
""",
    "xcodegen": "",
    "codesign": 'case "$*" in *-dvv*) echo TeamIdentifier=TEAM123456 ;; esac\n',
    "plutil": """case "$2" in
  CFBundleShortVersionString) awk '/MARKETING_VERSION:/ {print $2; exit}' project.yml ;;
  DreaMailUpdateChannel) echo example/app ;;
  DreaMailCommit) cat "$STUBS/commit" ;;
  *) echo YES ;;
esac
""",
    # The last argument is the file or the folder to make.
    "ditto": 'for out; do :; done; case "$out" in *.zip) echo zip > "$out" ;; *) mkdir -p "$out" ;; esac\n',
    "hdiutil": 'for out; do :; done; [ "$1" = verify ] || echo dmg > "$out"\n',
    "gh": """echo "$@" >> "$STUBS/gh.log"
case "$1 $2" in "repo view") echo example/app ;; "release view") echo skip ;; esac
""",
}


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        base = Path(tmp.name).resolve()
        self.stubs, self.repo, self.origin = base / "stubs", base / "repo", base / "origin.git"
        self.stubs.mkdir()
        for name, text in STUBS.items():
            (self.stubs / name).write_text("#!/bin/bash\n" + text)
            (self.stubs / name).chmod(0o755)
        for name in ("events", "gh.log"):
            (self.stubs / name).write_text("")
        for folder in ("scripts", ".github/scripts"):
            shutil.copytree(REPO / folder, self.repo / folder, ignore=shutil.ignore_patterns("__pycache__", "tests"))
        for name in ("project.yml", ".gitignore"):
            shutil.copy(REPO / name, self.repo / name)
        # The stand-ins go first in the PATH the Makefile pins, and in make's
        # own, where it looks for a command that needs no shell.
        makefile = (REPO / "Makefile").read_text()
        self.assertEqual(makefile.count("\nexport PATH := "), 1)
        (self.repo / "Makefile").write_text(makefile.replace("\nexport PATH := ", f"\nexport PATH := {self.stubs}:"))
        (self.repo / "scripts/gen-icon.sh").write_text("#!/bin/sh\n")
        (self.repo / ".github/scripts/run-ci.sh").write_text("#!/bin/bash\n" + PART + "part gate\n")
        # No GitHub login, should a real gh ever run here.
        self.env = {**os.environ, "STUBS": str(self.stubs), "PATH": f"{self.stubs}:{os.environ['PATH']}",
                    "GIT_CONFIG_GLOBAL": "/dev/null",
                    "GH_TOKEN": "none", "GH_CONFIG_DIR": str(self.stubs),
                    "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.com",
                    "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.com"}
        self.env = {k: v for k, v in self.env.items() if k not in ("MAKEFLAGS", "MFLAGS", "MAKELEVEL")}
        self.git("init", "-q", "-b", "main")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "Release")
        subprocess.run(["git", "clone", "-q", "--bare", str(self.repo), str(self.origin)], check=True, env=self.env)
        self.git("remote", "add", "origin", str(self.origin))
        self.sha = self.git("rev-parse", "HEAD")

    def git(self, *args: str) -> str:
        return subprocess.run(["git", *args], cwd=self.repo, env=self.env, check=True,
                              capture_output=True, text=True).stdout.strip()

    def do(self, part: str, text: str) -> None:
        (self.stubs / f"{part}.do").write_text(text)

    def start(self, terminal: int | None = None) -> subprocess.Popen:
        return subprocess.Popen(
            ["make", "release", "TEAM=TEAM123456", "VALID_SIGNING_IDENTITY=yes", "VALID_DEVELOPER_IDENTITY="],
            cwd=self.repo, env=self.env, stdin=terminal, stdout=terminal or subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True,
            start_new_session=True,
            preexec_fn=None if terminal is None else lambda: fcntl.ioctl(terminal, termios.TIOCSCTTY, 0))

    def release(self) -> tuple[int, str]:
        process = self.start()
        out, _ = process.communicate(timeout=60)
        return process.returncode, out

    def events(self) -> list[str]:
        return (self.stubs / "events").read_text().splitlines()

    def published(self) -> list[str]:
        return [line for line in (self.stubs / "gh.log").read_text().splitlines() if line.startswith("release create")]

    def assert_refused(self, out: str, status: int) -> None:
        self.assertNotEqual(status, 0, out)
        self.assertEqual(self.published(), [], out)

    def assert_stopped(self, part: str) -> None:
        """The part's process, whose id its .do wrote, is gone and never ended."""
        pid = int((self.stubs / f"{part}.pid").read_text())
        for _ in range(50):
            if subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True).stdout[:1] in ("", "Z"):
                break
            time.sleep(0.1)
        else:
            self.fail(f"{part} is still running")
        self.assertNotIn(f"{part} end", self.events())

    @staticmethod
    def screen(keyboard: int) -> str:
        """What is written to the terminal until every program has closed it."""
        out = b""
        try:
            while chunk := os.read(keyboard, 4096):
                out += chunk
        except OSError:  # how Linux says the same
            pass
        return out.decode()

    def endless(self, part: str) -> None:
        self.do(part, f'echo $$ > "$STUBS/{part}.pid"; echo "{part} waits" >> "$STUBS/events"; sleep 300')

    def test_the_gate_runs_next_to_the_tests_then_all_is_published_on_that_commit(self):
        # Each waits for the other: one after the other would fail.
        self.do("gate", "wait_for 'build end'")
        self.do("test", "wait_for 'gate start'; echo 'Executed 3 tests'")
        status, out = self.release()
        self.assertEqual(status, 0, out)
        self.assertEqual([e for e in self.events() if "gate" not in e], ["test start", "test end", "build start", "build end"])
        self.assertEqual(len(self.published()), 1)
        self.assertIn(f"--target {self.sha} ", self.published()[0])
        self.assertIn("Executed 3 tests", out)

    def test_a_red_gate_stops_the_tests_and_publishes_nothing(self):
        self.endless("test")
        self.do("gate", "wait_for 'test waits'; echo 'CI failed on main' >&2; return 1")
        status, out = self.release()
        self.assert_refused(out, status)
        self.assertIn("ui-test-ci: FAILED", out)
        self.assertIn("Release stopped: nothing published.", out)
        self.assertIn("CI failed on main", out)
        self.assert_stopped("test")
        self.assertNotIn("build start", self.events())

    def test_a_red_test_or_build_stops_the_gate_and_publishes_nothing(self):
        for part in ("test", "build"):
            with self.subTest(part):
                (self.stubs / "events").write_text("")
                self.do("test", "true")
                self.endless("gate")
                self.do(part, "wait_for 'gate waits'; echo 'it broke'; return 1")
                status, out = self.release()
                self.assert_refused(out, status)
                self.assertIn("it broke", out)
                self.assertIn("Release stopped: nothing published.", out)
                self.assert_stopped("gate")

    def test_an_interruption_stops_every_part_and_publishes_nothing(self):
        for sent in ("Ctrl-C", "closed", signal.SIGINT, signal.SIGTERM):
            with self.subTest(sent):
                (self.stubs / "events").write_text("")
                self.endless("gate")
                self.endless("test")
                keyboard, terminal = pty.openpty()
                self.addCleanup(os.close, keyboard)
                process = self.start(terminal if sent == "Ctrl-C" else None)
                os.close(terminal)
                for _ in range(300):
                    if {"gate waits", "test waits"} <= set(self.events()):
                        break
                    time.sleep(0.1)
                if sent == "Ctrl-C":
                    # The terminal sends it to its foreground group, which is the
                    # script's `sleep` most of the time, not make or the script.
                    os.write(keyboard, b"\x03")
                    out = self.screen(keyboard)
                    process.wait(timeout=60)
                elif sent == "closed":
                    # Nobody reads the output any more: its last message fails.
                    process.stdout.close()
                    os.killpg(process.pid, signal.SIGHUP)
                    self.assertNotEqual(process.wait(timeout=60), 0)
                    self.assertEqual(self.published(), [])
                    self.assert_stopped("gate")
                    self.assert_stopped("test")
                    continue
                else:
                    os.killpg(process.pid, sent)  # make and the script, not the parts' own groups
                    out, _ = process.communicate(timeout=60)
                self.assert_refused(out, process.returncode)
                self.assertIn("Release interrupted: nothing published.", out)
                self.assert_stopped("gate")
                self.assert_stopped("test")

    def test_a_commit_or_tree_that_changed_meanwhile_is_not_published(self):
        repo, origin = self.repo, self.origin
        commit = "git commit -q --allow-empty -m later"
        cases = {
            "HEAD and main moved": f"cd {repo}; {commit}; git push -q origin HEAD:main",
            "only HEAD moved": f"cd {repo}; {commit}",
            "only main moved": f"cd {repo}; {commit}; git push -q origin HEAD:main; git reset -q --hard HEAD~1",
            "a changed file": f"cd {repo}; echo >> project.yml",
            "origin is gone": f"mv {origin} {origin}.gone",
            "the tag is on another commit": f"cd {repo}; {commit}; git push -q origin HEAD:refs/tags/v$(awk "
                                            "'/MARKETING_VERSION:/ {print $2; exit}' project.yml); git reset -q --hard HEAD~1",
        }
        def refused(why: str = "Refusing release") -> None:
            status, out = self.release()
            self.assert_refused(out, status)
            self.assertIn(why, out)
            self.assertIn("ship-build: passed", out)

        for label, change in cases.items():
            with self.subTest(label):
                self.do("gate", f"( {change} )")
                refused()
            if Path(f"{origin}.gone").exists():
                Path(f"{origin}.gone").rename(origin)
            self.git("reset", "-q", "--hard", self.sha)
            self.git("push", "-q", "-f", "origin", "HEAD:main")
        # That tag alone would refuse the next one.
        self.git("push", "-q", "origin", "--delete", self.git("ls-remote", "--tags", "origin").split("\t")[1])
        with self.subTest("HEAD moved for the build and moved back"):
            self.do("gate", "true")
            self.do("test", commit)
            self.do("build", "git reset -q --hard HEAD~1")
            refused("Refusing release: the app was built from commit")
            self.assertEqual(self.git("rev-parse", "HEAD"), self.sha)


if __name__ == "__main__":
    unittest.main()
