"""scripts/fidelity.py: the corpus list parses, only pinned https files on the
allowed host pass, a download with the wrong sha256 or size is refused, the
shipped list is valid, and the pixel metric counts what changed.

    python3 -m unittest discover -s scripts/tests -v
"""

from __future__ import annotations

import hashlib
import importlib.util
import struct
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "fidelity.py"
spec = importlib.util.spec_from_file_location("fidelity", SCRIPT)
fidelity = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fidelity)

COMMIT = "0123456789abcdef0123456789abcdef01234567"
URL = f"https://raw.githubusercontent.com/owner/repo/{COMMIT}/dir/mail.html"
SHA = "a" * 64


def bmp(width: int, rows: list[list[tuple[int, int, int]]], bpp: int = 32,
        top_down: bool = True) -> bytes:
    stride = (width * bpp + 31) // 32 * 4
    body = b""
    for row in (rows if top_down else list(reversed(rows))):
        line = b"".join(bytes(p) + (b"\xff" if bpp == 32 else b"") for p in row)
        body += line + b"\0" * (stride - len(line))
    height = -len(rows) if top_down else len(rows)
    header = struct.pack("<iiHHIIiiII", width, height, 1, bpp, 0, len(body), 0, 0, 0, 0)
    info = struct.pack("<I", 40) + header
    return b"BM" + struct.pack("<IHHI", 14 + len(info) + len(body), 0, 0, 14 + len(info)) + info + body


class CorpusTests(unittest.TestCase):
    def test_parses_entries_and_skips_comments(self):
        entries = fidelity.parse_corpus(f"# comment\n\none {SHA} MIT {URL}\n")
        self.assertEqual(entries, [{"name": "one", "sha256": SHA, "licence": "MIT", "url": URL}])

    def test_refuses_malformed_lines(self):
        for text in (f"one {SHA} MIT", f"One! {SHA} MIT {URL}", f"one {'g' * 64} MIT {URL}",
                     f"one {SHA} GPL-3.0 {URL}", f"one {SHA} MIT {URL}\none {SHA} MIT {URL}"):
            with self.subTest(text=text), self.assertRaises(fidelity.CorpusError):
                fidelity.parse_corpus(text)

    def test_url_rules(self):
        fidelity.validate_url(URL)
        bad = [
            URL.replace("https:", "http:"),
            URL.replace("raw.githubusercontent.com", "example.com"),
            URL.replace("raw.githubusercontent.com", "raw.githubusercontent.com.example.com"),
            URL.replace("raw.githubusercontent.com", "user@raw.githubusercontent.com"),
            URL.replace("raw.githubusercontent.com", "raw.githubusercontent.com:8443"),
            URL.replace(COMMIT, "main"),
            URL.replace("dir/", "../"),
            URL + "?x=1",
            URL.replace(".html", ".js"),
        ]
        for url in bad:
            with self.subTest(url=url), self.assertRaises(fidelity.CorpusError):
                fidelity.validate_url(url)

    def test_shipped_corpus_is_valid(self):
        text = (SCRIPT.parent / "fidelity-corpus.txt").read_text(encoding="utf-8")
        entries = fidelity.parse_corpus(text)
        self.assertGreaterEqual(len(entries), 10)
        self.assertEqual({e["licence"] for e in entries}, fidelity.LICENCES)

    def test_curl_is_https_only_capped_and_timed(self):
        command = fidelity.curl_command(URL, Path("out"))
        for flag in ("-q", "--fail", "--max-time", "--max-filesize", "--proto", "=https"):
            self.assertIn(flag, command)
        self.assertEqual(command[-2:], ["--", URL])


class DownloadTests(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.tmp = self.dir / "x.part"
        self.dest = self.dir / "one.html"

    def entry(self, content: bytes) -> dict[str, str]:
        return {"name": "one", "sha256": hashlib.sha256(content).hexdigest()}

    def test_matching_sha_is_kept(self):
        self.tmp.write_bytes(b"<p>hi</p>")
        fidelity.accept_download(self.entry(b"<p>hi</p>"), self.tmp, self.dest)
        self.assertEqual(self.dest.read_bytes(), b"<p>hi</p>")
        self.assertFalse(self.tmp.exists())

    def test_sha_mismatch_is_refused_and_removed(self):
        self.tmp.write_bytes(b"<p>changed</p>")
        with self.assertRaises(fidelity.CorpusError):
            fidelity.accept_download(self.entry(b"<p>hi</p>"), self.tmp, self.dest)
        self.assertFalse(self.dest.exists())
        self.assertFalse(self.tmp.exists())

    def test_oversize_is_refused(self):
        big = b"x" * (fidelity.MAX_BYTES + 1)
        self.tmp.write_bytes(big)
        with self.assertRaises(fidelity.CorpusError):
            fidelity.accept_download(self.entry(big), self.tmp, self.dest)
        self.assertFalse(self.dest.exists())


class DiffTests(unittest.TestCase):
    WHITE, BLACK = (255, 255, 255), (0, 0, 0)

    def test_reads_top_down_and_bottom_up(self):
        rows = [[self.WHITE, self.BLACK], [self.BLACK, self.BLACK]]
        for top_down in (True, False):
            for bpp in (24, 32):
                width, height, out = fidelity.read_bmp(bmp(2, rows, bpp, top_down))
                self.assertEqual((width, height), (2, 2))
                self.assertEqual(out[0], b"\xff\xff\xff\xff\x00\x00\x00\xff")

    def test_identical_is_zero(self):
        image = fidelity.read_bmp(bmp(2, [[self.WHITE, self.BLACK]]))
        self.assertEqual(fidelity.diff_fraction(image, image), 0.0)

    def test_counts_changed_pixels_with_tolerance(self):
        a = fidelity.read_bmp(bmp(2, [[self.WHITE, self.WHITE], [self.WHITE, self.WHITE]]))
        b = fidelity.read_bmp(bmp(2, [[(254, 254, 254), self.BLACK], [self.WHITE, self.WHITE]]))
        self.assertEqual(fidelity.diff_fraction(a, b), 0.25)

    def test_size_change_counts_uncovered_pixels(self):
        a = fidelity.read_bmp(bmp(1, [[self.WHITE]]))
        b = fidelity.read_bmp(bmp(1, [[self.WHITE], [self.WHITE]]))
        self.assertEqual(fidelity.diff_fraction(a, b), 0.5)

    def test_missing_pair_sorts_first_identical_scores_zero(self):
        ref, new = Path(tempfile.mkdtemp()), Path(tempfile.mkdtemp())
        for folder in (ref, new):
            (folder / "same.png").write_bytes(b"png")
        (new / "only-new.png").write_bytes(b"png")
        self.assertEqual(fidelity.score_pairs(ref, new), [(1.0, "only-new.png"), (0.0, "same.png")])

    def test_report_is_escaped_in_order(self):
        text = fidelity.report_html([(0.5, "a<b>.png"), (0.0, "c.png")], "ref", "new")
        self.assertIn("a&lt;b&gt;.png", text)
        self.assertLess(text.index("a&lt;b"), text.index("c.png"))


if __name__ == "__main__":
    unittest.main()
