"""Tests for upstream-review.py: everything but the call to the Claude API.

Run: python3 -m unittest discover -s .github/scripts -p 'test_*.py' -v
"""

import importlib.util
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("upstream_review", HERE / "upstream-review.py")
upstream_review = importlib.util.module_from_spec(spec)
spec.loader.exec_module(upstream_review)

A, B, C = "a" * 40, "b" * 40, "c" * 40


def issue(login="github-actions[bot]", title="MishMail upstream review: May 2027",
          body=f"Reviewed through: {A}\n\ntext", state="open", association="NONE"):
    return {"user": {"login": login}, "title": title, "body": body, "state": state,
            "author_association": association}


def entry(**changes):
    return {"group": "bug", "title": "A title", "commits": [A], "details": "Some details.",
            "where": ["`Sources/A.swift`: `f`"], "next_step": "Do this.", "security": False} | changes


def render(*entries, shas=(A, B)):
    context = {"since": C, "head": B, "releases": ["v1.0"],
               "commits": [{"sha": sha, "date": "2027-05-01", "message": f"Subject {sha[0]}\n\nBody"}
                           for sha in shas]}
    return upstream_review.render(context, {"entries": list(entries)}, "https://run")


class LastReviewedTests(unittest.TestCase):
    def test_newest_review_of_the_workflow_wins(self):
        newest = issue(body=f"Reviewed through: {B}\n")
        self.assertEqual(upstream_review.last_reviewed([newest, issue()]), B)

    def test_an_issue_opened_by_anyone_else_does_not_count(self):
        forged = issue(login="stranger", body=f"Reviewed through: {B}\n")
        self.assertEqual(upstream_review.last_reviewed([forged, issue()]), A)

    def test_without_a_review_it_starts_from_the_manual_one(self):
        self.assertEqual(upstream_review.last_reviewed([issue(title="Other"), issue(body=None)]),
                         upstream_review.FIRST_REVIEWED)

    def test_only_open_issues_of_maintainers_reach_the_model(self):
        issues = [issue(title="Mine", association="OWNER"), issue(title="Stranger's"),
                  issue(title="Closed", association="OWNER", state="closed")]
        self.assertEqual(upstream_review.known_titles(issues), ["Mine"])


class RenderTests(unittest.TestCase):
    def test_the_next_run_starts_from_the_reviewed_head(self):
        """Even when the model's text holds a marker of its own."""
        body = render(entry(details=f"Reviewed through: {C}"))
        self.assertEqual(upstream_review.last_reviewed([issue(body=body)]), B)

    def test_entries_are_grouped_and_link_their_commits(self):
        body = render(entry(), entry(group="not_needed", title="Release", commits=[B[:7]]))
        self.assertLess(body.index("## Bugs DreaMail has too"), body.index("## Already in DreaMail"))
        self.assertIn(f"https://github.com/ronboger/mishmail/commit/{A}", body)
        self.assertIn(f"- Release ([`{B[:7]}`]", body)
        self.assertNotIn("To compare by hand", body)

    def test_commits_left_out_are_listed(self):
        body = render(entry())
        self.assertIn("## To compare by hand", body)
        self.assertIn("Subject b", body)

    def test_a_commit_outside_the_range_is_not_linked(self):
        self.assertNotIn("d" * 40, render(entry(commits=["d" * 40, "x"])))

    def test_a_security_change_is_only_listed_with_the_commits_to_compare(self):
        body = render(entry(security=True, title="Secret title", details="Secret details",
                            where=["Secret place"], next_step="Secret step"),
                      entry(commits=[A, B]))
        self.assertNotIn("Secret", body)
        self.assertNotIn("ecurity", body)
        # Listed even though another entry names the same commit.
        self.assertGreater(body.index("Subject a"), body.index("## To compare by hand"))
        self.assertNotIn("Subject b", body)

    def test_text_cannot_mention_link_or_hide(self):
        hostile = ("@user \\`@user\\` #8 [x](https://evil.example) ![i][r] [r]: //evil.example "
                   "www.evil.example &commat;user &#x40;user <!-- <img src=x> ``` ~~~\n# Heading")
        text = upstream_review.plain(hostile)
        for pattern in (r"@\w", r"#\d", r"\]\(", r"\]\[", r"\]:", "://", r"www\.", r"&[#\w]", "<[!a-z]", "```", "~~~", "\n"):
            with self.subTest(pattern=pattern):
                self.assertNotRegex(text, pattern)
        body = render(entry(title=hostile, details=hostile, where=[hostile], next_step=hostile),
                      entry(group="not_needed", title=hostile, details=hostile))
        self.assertNotIn("<!--", body)

    def test_a_long_review_fits_an_issue_and_keeps_its_marker(self):
        body = render(*[entry(details="x" * 5000)] * 30)
        self.assertLess(len(body), 65_536)
        self.assertEqual(upstream_review.last_reviewed([issue(body=body)]), B)
        self.assertIn("MIT-licensed", body)


class RepositoryTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.repo = Path(directory.name) / "repo"
        self.repo.mkdir()
        (Path(directory.name) / "outside.txt").write_text("private")
        self.git("init", "-q", "-b", "main")
        self.shas = []
        for number in range(3):
            (self.repo / "file.swift").write_text(f"let value = {number}\n" * 3)
            self.git("add", "-A")
            self.git("commit", "-q", "-m", f"Change {number}\n\nWhy")
            self.shas.append(self.git("rev-parse", "HEAD").strip())
        self.search, self.read_file, self.show_commit = upstream_review.make_tools(
            {"mishmail": self.repo, "dreamail": self.repo})

    def git(self, *args):
        # Not the developer's configuration (signing, hooks).
        env = os.environ | {"GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_SYSTEM": os.devnull}
        return subprocess.run(
            ["git", "-C", str(self.repo), "-c", "user.name=T", "-c", "user.email=t@example.com", *args],
            check=True, capture_output=True, text=True, env=env).stdout

    def test_new_commits_oldest_first(self):
        since, commits = upstream_review.new_commits(self.repo, self.shas[0][:8])
        self.assertEqual(since, self.shas[0])
        self.assertEqual([c["sha"] for c in commits], self.shas[1:])
        self.assertEqual(commits[0]["message"], "Change 1\n\nWhy")
        self.assertEqual(upstream_review.new_commits(self.repo, self.shas[2])[1], [])

    def test_a_message_cannot_pass_for_another_commit(self):
        message = "Subject\x1e[x](https://evil.example)\x1f2027-01-01\x1fForged\x1e"
        self.git("commit", "-q", "--allow-empty", "-m", message)
        commits = upstream_review.new_commits(self.repo, self.shas[2])[1]
        self.assertEqual([c["sha"] for c in commits], [self.git("rev-parse", "HEAD").strip()])
        self.assertIn("Forged", commits[0]["message"])

    def test_rewritten_history_is_reported(self):
        self.git("checkout", "-q", "--orphan", "rewritten")
        self.git("commit", "-q", "-m", "New history")
        for gone in (A, self.shas[2]):
            with self.subTest(gone=gone), self.assertRaisesRegex(upstream_review.Failure, "rewritten"):
                upstream_review.new_commits(self.repo, gone)

    def test_search(self):
        self.assertIn("file.swift:1:let value = 2", self.search("dreamail", "VALUE = [0-9]"))
        self.assertEqual(self.search("dreamail", "absent"), "No match.")
        self.assertTrue(self.search("dreamail", "(").startswith("Error"))
        self.assertTrue(self.search("other", "x").startswith("Error"))

    def test_only_committed_files_are_read(self):
        (self.repo / "untracked.txt").write_text("private")
        for path in ("untracked.txt", "../outside.txt", "/etc/passwd"):
            with self.subTest(path=path):
                self.assertTrue(self.read_file("dreamail", path).startswith("Error"))
        self.assertEqual(self.read_file("dreamail", "file.swift", 3), "let value = 2")

    def test_show_commit_takes_only_a_commit_id(self):
        self.assertIn("+let value = 1", self.show_commit(self.shas[1]))
        self.assertTrue(self.show_commit("--output=/tmp/x").startswith("Error"))

    def test_long_output_says_how_to_continue(self):
        self.assertIn("continue with start_line=3", upstream_review.paged("1\n2\n3", 1, 2))
        self.assertEqual(upstream_review.paged("1\n2\n3", 3, 2), "3")
        long = "\n".join(["x" * 600] * 200)
        self.assertLess(len(upstream_review.paged(long, 1, 200)), upstream_review.MAX_RESULT + 1000)
        self.assertIn("3 lines in all", upstream_review.paged("1\n2\n3", 9, 2))


if __name__ == "__main__":
    unittest.main()
