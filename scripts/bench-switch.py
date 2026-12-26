#!/usr/bin/env python3
"""How long a mailbox or account switch takes (`SwitchBench` in the app).

  scripts/bench-switch.py [--threads N] [--rows N] [--rounds N] [--no-build]

Launches the UI-test build on the demo inbox, by itself (no XCUITest), and
prints the median (min..max) per scenario, in ms from the switch:
- list / counts: SQL of the thread list / of the sidebar badges, off the main thread;
- shown: the main thread is idle again after the first layout of the new list;
- stall: the longest stretch the main thread was busy; busy: all of them;
- layout: `recomputeLayout`, all passes; passes, reloads: how many.
"""
import argparse
import importlib.util
import json
import os
import re
import shutil
import signal
import statistics
import subprocess
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("bench_smooth", REPO / "scripts/bench-smooth.py")
smooth = importlib.util.module_from_spec(spec)
spec.loader.exec_module(smooth)
LINE = re.compile(r"BENCH-SWITCH (\{.*\})")
DEMO_DB = (Path.home() / "Library/Containers" / smooth.UI_TEST_BUNDLE_ID
           / "Data/Library/Application Support/DreaMailUITests")
COLUMNS = ["reloads", "list", "counts", "total", "layout", "passes", "stall", "busy", "shown"]


def metrics(r):
    """One switch's record -> its numbers. `[at, ms]` pairs end at `at`."""
    spans = r["busy"]
    end = r["total"][-1][0] if r["total"] else 0
    first = next((at for at, _ in r["layout"] if at >= end), None)
    shown = next((stop for _, stop in spans if first is not None and stop >= first), None)
    return {"reloads": len(r["list"]), "passes": len(r["layout"]),
            **{k: sum(ms for _, ms in r[k]) for k in ("list", "counts", "total", "layout")},
            "stall": max((b - a for a, b in spans), default=0),
            "busy": sum(b - a for a, b in spans), "shown": shown}


def app_path():
    found = [p for p in (REPO / "build/bench-smooth.noindex/this/Build/Products").glob("*/DreaMail*.app")
             if "Runner" not in p.name]
    return found[0]


def launch(app, args, log):
    running = subprocess.run(["pgrep", "-f", r"/DreaMail[^/]*\.app/Contents/MacOS/"], capture_output=True, text=True)
    for pid in running.stdout.split():
        info = subprocess.run(["lsappinfo", "info", "-only", "bundleid", pid], capture_output=True, text=True).stdout
        if smooth.UI_TEST_BUNDLE_ID in info:
            raise SystemExit(f"the UI-test app is running (pid {pid}): quit it first")
    # A fresh demo database: nothing a previous run left (indexes, statistics).
    shutil.rmtree(DEMO_DB, ignore_errors=True)
    env = {"DREAMAIL_DEMO": "1", "DREAMAIL_UI_TEST": "1", "DREAMAIL_BENCH_SWITCH": "1",
           "DREAMAIL_UI_TEST_WINDOW_WIDTH": "1200", "DREAMAIL_UI_TEST_NO_AUTOLOAD": "1",
           "DREAMAIL_BENCH_THREADS": str(args.threads), "DREAMAIL_BENCH_ROWS": str(args.rows),
           "DREAMAIL_BENCH_ROUNDS": str(args.rounds)}
    cmd = ["open", "-n", "--stdout", str(log), "--stderr", str(log) + ".err"]
    for k, v in env.items():
        cmd += ["--env", f"{k}={v}"]
    subprocess.run([*cmd, str(app), "--args", "-ApplePersistenceIgnoreState", "YES", "-sidebarHidden", "NO",
                    "-threadOpenStyle", "readingPane", "-readingPaneHidden", "NO",
                    # The one-time metadata rebuild drops threads with no message row.
                    "-meta.rebuilt.v2", "YES"], check=True)
    for _ in range(100):
        pids = subprocess.run(["pgrep", "-f", str(app / "Contents/MacOS")], capture_output=True, text=True).stdout.split()
        if pids:
            return int(pids[0])
        time.sleep(0.1)
    raise SystemExit("the app did not start")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--threads", type=int, default=0, help="extra threads per account, two accounts (0: the demo inbox)")
    ap.add_argument("--rows", type=int, default=100, help="rows each list loads")
    ap.add_argument("--rounds", type=int, default=12)
    ap.add_argument("--no-build", action="store_true")
    ap.add_argument("--raw", help="keep the run's log here")
    args = ap.parse_args()
    if not args.no_build:
        smooth.build(REPO, "this")
    log = Path(tempfile.mkdtemp(prefix="bench-switch-")) / "out.log"
    log.touch()
    pid = launch(app_path(), args, log)
    deadline = time.time() + 900
    alive = True
    try:
        while "BENCH-SWITCH-DONE" not in log.read_text() and alive and time.time() < deadline:
            time.sleep(1)
            alive = subprocess.run(["kill", "-0", str(pid)], capture_output=True).returncode == 0
    finally:
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        time.sleep(1)
        shutil.rmtree(DEMO_DB, ignore_errors=True)
    text = log.read_text()
    if args.raw:
        Path(args.raw).write_text(text)
    if "BENCH-SWITCH-DONE" not in text:
        raise SystemExit(f"the run did not finish: see {log}")
    by = {}
    for m in LINE.finditer(text):
        r = json.loads(m[1])
        if r["round"] >= (10 if r["scenario"].startswith("account") else 1):
            by.setdefault(r["scenario"], []).append((r["rows"], metrics(r)))
    print(f"threads/account +{args.threads}, rows {args.rows}")
    print(f"{'scenario':<14}{'n':>3}{'rows':>6}" + "".join(f"{c:>17}" for c in COLUMNS))
    for name, runs in by.items():
        cells = ""
        for c in COLUMNS:
            v = [r[c] for _, r in runs if r[c] is not None]
            cells += f"{f'{statistics.median(v):.0f} ({min(v):.0f}..{max(v):.0f})' if v else '-':>17}"
        print(f"{name:<14}{len(runs):>3}{max(n for n, _ in runs):>6}{cells}")


if __name__ == "__main__":
    main()
