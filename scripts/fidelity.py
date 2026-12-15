#!/usr/bin/env python3
"""HTML rendering fidelity harness (#542, DEC-259): a manual tool, not a gate.

    fidelity.py fetch CORPUS DEST
        Download each template in CORPUS (scripts/fidelity-corpus.txt) into
        DEST as <name>.html, over https from the allowed hosts only, with a
        size cap and a timeout, and keep it only if its sha256 matches.
    fidelity.py compare REF_DIR NEW_DIR REPORT
        Pixel-diff each pair of PNG snapshots (same file name in both
        folders) and write an HTML report, worst first, the pair side by side.

The snapshots come from Tests/DreaMailTests/HTMLFidelityTests.swift, run by
`make fidelity`. Downloaded templates are untrusted: they are written to the
git-ignored build folder, never executed, and only rendered by the test with
the reading pane's configuration (no JavaScript, CSP).
"""

from __future__ import annotations

import hashlib
import html
import os
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlsplit

ALLOWED_HOSTS = {"raw.githubusercontent.com"}
MAX_BYTES = 2 * 1024 * 1024  # the reading pane's own automatic-render cap
TIMEOUT_SECONDS = 30
# A raw file pinned to a commit: /<owner>/<repo>/<40 hex>/<path>.html
PINNED_PATH = re.compile(r"^/[\w.-]+/[\w.-]+/[0-9a-f]{40}/(?:[\w.-]+/)*[\w.-]+\.html$", re.ASCII)
NAME = re.compile(r"^[a-z0-9][a-z0-9._-]{0,63}$")
SHA256 = re.compile(r"^[0-9a-f]{64}$")
LICENCES = {"MIT", "Apache-2.0", "CC-BY-SA-3.0"}
# A channel may differ by this much (of 255) before the pixel counts as changed.
TOLERANCE = 2


class CorpusError(ValueError):
    pass


def validate_url(url: str) -> None:
    parts = urlsplit(url)
    if parts.scheme != "https":
        raise CorpusError(f"not https: {url}")
    if parts.hostname not in ALLOWED_HOSTS or parts.netloc != parts.hostname:
        raise CorpusError(f"host not allowed (or user/port given): {url}")
    if parts.query or parts.fragment or ".." in parts.path.split("/"):
        raise CorpusError(f"query, fragment or '..' in: {url}")
    if not PINNED_PATH.match(parts.path):
        raise CorpusError(f"not an .html file pinned to a commit: {url}")


def parse_corpus(text: str) -> list[dict[str, str]]:
    """`name sha256 licence url` per line; # comments and blank lines skipped."""
    entries, names = [], set()
    for number, line in enumerate(text.splitlines(), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        fields = line.split()
        if len(fields) != 4:
            raise CorpusError(f"line {number}: want name sha256 licence url")
        name, sha, licence, url = fields
        if not NAME.match(name) or name in names:
            raise CorpusError(f"line {number}: bad or repeated name {name!r}")
        if not SHA256.match(sha):
            raise CorpusError(f"line {number}: bad sha256")
        if licence not in LICENCES:
            raise CorpusError(f"line {number}: unknown licence {licence!r}")
        try:
            validate_url(url)
        except CorpusError as error:
            raise CorpusError(f"line {number}: {error}") from None
        names.add(name)
        entries.append({"name": name, "sha256": sha, "licence": licence, "url": url})
    return entries


def sha256_of(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def curl_command(url: str, out: Path) -> list[str]:
    # -q: no ~/.curlrc. https only, also across redirects; no redirect needed
    # for a raw file. --max-filesize stops a declared oversize; the size is
    # checked again after the download for a body without Content-Length.
    return ["curl", "-q", "--proto", "=https", "--proto-redir", "=https",
            "--max-redirs", "0", "--fail", "--silent", "--show-error",
            "--max-time", str(TIMEOUT_SECONDS), "--max-filesize", str(MAX_BYTES),
            "--output", str(out), "--", url]


def accept_download(entry: dict[str, str], tmp: Path, dest: Path) -> None:
    """Move `tmp` to `dest` only when it is small enough and its sha256 matches."""
    try:
        if tmp.stat().st_size > MAX_BYTES:
            raise CorpusError(f"{entry['name']}: larger than {MAX_BYTES} bytes")
        got = sha256_of(tmp)
        if got != entry["sha256"]:
            raise CorpusError(f"{entry['name']}: sha256 {got} does not match the list")
        os.replace(tmp, dest)
    finally:
        tmp.unlink(missing_ok=True)


def fetch(corpus: Path, dest: Path) -> int:
    entries = parse_corpus(corpus.read_text(encoding="utf-8"))
    dest.mkdir(parents=True, exist_ok=True)
    wanted = {f"{e['name']}.html" for e in entries}
    for stale in dest.glob("*.html"):
        if stale.name not in wanted:
            stale.unlink()
    for entry in entries:
        target = dest / f"{entry['name']}.html"
        if target.exists() and sha256_of(target) == entry["sha256"]:
            continue
        fd, name = tempfile.mkstemp(dir=dest, suffix=".part")
        os.close(fd)
        tmp = Path(name)
        result = subprocess.run(curl_command(entry["url"], tmp), check=False)
        if result.returncode != 0:
            tmp.unlink(missing_ok=True)
            raise CorpusError(f"{entry['name']}: download failed (curl {result.returncode})")
        accept_download(entry, tmp, target)
        print(f"fetched {entry['name']} ({entry['licence']})")
    print(f"{len(entries)} templates in {dest}")
    return 0


# MARK: - Pixel diff

def read_bmp(data: bytes) -> tuple[int, int, list[bytes]]:
    """Width, height and top-down rows of 4-byte pixels of an uncompressed
    24- or 32-bit BMP (what `sips -s format bmp` writes)."""
    if data[:2] != b"BM" or len(data) < 54:
        raise ValueError("not a BMP")
    offset = struct.unpack_from("<I", data, 10)[0]
    width, height, _, bpp, compression = struct.unpack_from("<iiHHI", data, 18)
    if bpp not in (24, 32) or compression not in (0, 3) or width <= 0 or height == 0:
        raise ValueError(f"unsupported BMP ({bpp} bpp, compression {compression})")
    stride = (width * bpp + 31) // 32 * 4
    rows_count = abs(height)
    if offset + stride * rows_count > len(data):
        raise ValueError("truncated BMP")
    rows = []
    for y in range(rows_count):
        row = data[offset + y * stride: offset + y * stride + width * bpp // 8]
        if bpp == 24:
            row = b"".join(row[i:i + 3] + b"\xff" for i in range(0, len(row), 3))
        rows.append(row)
    if height > 0:  # bottom-up
        rows.reverse()
    return width, rows_count, rows


def diff_fraction(a: tuple[int, int, list[bytes]], b: tuple[int, int, list[bytes]]) -> float:
    """Share of pixels that differ: over the larger canvas, a pixel only one
    image covers counts as changed; a channel within TOLERANCE does not."""
    (wa, ha, ra), (wb, hb, rb) = a, b
    width, height = max(wa, wb), max(ha, hb)
    if width * height == 0:
        return 0.0
    changed = width * height - min(wa, wb) * min(ha, hb)
    overlap = min(wa, wb) * 4
    for y in range(min(ha, hb)):
        row_a, row_b = ra[y][:overlap], rb[y][:overlap]
        if row_a == row_b:
            continue
        for x in range(0, overlap, 4):
            if any(abs(row_a[x + c] - row_b[x + c]) > TOLERANCE for c in range(4)):
                changed += 1
    return changed / (width * height)


def decode_png(path: Path, workdir: Path) -> tuple[int, int, list[bytes]]:
    out = workdir / (path.stem + ".bmp")
    subprocess.run(["sips", "-s", "format", "bmp", str(path), "--out", str(out)],
                   check=True, capture_output=True)
    return read_bmp(out.read_bytes())


def score_pairs(ref: Path, new: Path) -> list[tuple[float, str]]:
    names = sorted({p.name for p in ref.glob("*.png")} | {p.name for p in new.glob("*.png")})
    scores = []
    with tempfile.TemporaryDirectory() as work:
        for name in names:
            a, b = ref / name, new / name
            if not a.exists() or not b.exists():
                scores.append((1.0, name))
            elif a.read_bytes() == b.read_bytes():
                scores.append((0.0, name))
            else:
                scores.append((diff_fraction(decode_png(a, Path(work)),
                                             decode_png(b, Path(work))), name))
    scores.sort(key=lambda s: (-s[0], s[1]))
    return scores


def report_html(scores: list[tuple[float, str]], ref: str, new: str) -> str:
    def cell(folder: str, name: str) -> str:
        src = html.escape(f"{folder}/{name}", quote=True)
        return f'<td><a href="{src}"><img src="{src}" loading="lazy"></a></td>'

    rows = "\n".join(
        f"<tr><th>{html.escape(name)}<br>{score * 100:.3f}% changed</th>"
        f"{cell(ref, name)}{cell(new, name)}</tr>" for score, name in scores)
    return f"""<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>DreaMail fidelity: {html.escape(ref)} vs {html.escape(new)}</title>
<style>body{{font:13px -apple-system,sans-serif}} td,th{{vertical-align:top;padding:6px;text-align:left}}
img{{width:350px;border:1px solid #ccc}}</style></head><body>
<h1>{html.escape(ref)} (left) vs {html.escape(new)} (right)</h1>
<p>Share of pixels changed (any channel off by more than {TOLERANCE}/255), worst first.</p>
<table>{rows}</table></body></html>
"""


def compare(ref: Path, new: Path, report: Path) -> int:
    scores = score_pairs(ref, new)
    if not scores:
        print("no snapshots to compare", file=sys.stderr)
        return 1
    base = report.parent.resolve()
    text = report_html(scores, os.path.relpath(ref.resolve(), base),
                       os.path.relpath(new.resolve(), base))
    report.write_text(text, encoding="utf-8")
    worst = scores[0]
    print(f"{len(scores)} pairs, worst {worst[1]} {worst[0] * 100:.3f}%, "
          f"{sum(1 for s, _ in scores if s > 0)} with any change")
    print(f"report: {report}")
    return 0


def main(argv: list[str]) -> int:
    try:
        if len(argv) == 3 and argv[0] == "fetch":
            return fetch(Path(argv[1]), Path(argv[2]))
        if len(argv) == 4 and argv[0] == "compare":
            return compare(Path(argv[1]), Path(argv[2]), Path(argv[3]))
    except CorpusError as error:
        print(f"fidelity: {error}", file=sys.stderr)
        return 1
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
