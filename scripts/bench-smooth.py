#!/usr/bin/env python3
"""Scroll and resize smoothness on the demo inbox (DEC-260, issue #543).

  scripts/bench-smooth.py run              this tree: build, run, print the table
  scripts/bench-smooth.py compare REF      REF (branch or sha) and this tree,
                                           interleaved; exit 1 on a regression

Run it through `make bench-smooth` / `make bench-smooth-compare REF=...`.
A local tool, never a CI job: XCUITest takes over the desktop, so run one at
a time, with the display awake.

The UI test class Tests/DreaMailUITests/Bench/SmoothnessBenchUITests drives
each scenario; the app (UI-test build, DREAMAIL_BENCH_FRAMES=1) measures the
time between its main-thread display-link callbacks and the test prints them
as `BENCH-SMOOTH {json}` lines, read here from the xcodebuild output.

Metrics, per scenario:
- p50, p99: nearest-rank percentiles of the frame intervals, in ms.
- dropped: intervals longer than 1.5 x the display's refresh interval
  (one long interval counts once, however many refreshes it spans).
Compare runs each tree --runs times (default 3), interleaved REF, this, REF,
this, ..., and judges the medians. Regression: the median p99, or the median
share of dropped intervals, more than 10% worse than REF's. The share, not
the count: a run's length varies. It must also be worse by more than a noise
floor: at least one refresh interval for p99 (it moves in whole refreshes),
0.5 percentage points for the share (from a REF with no drop, one drop is not
a regression); and the runs must not overlap: even the best run of this tree
is worse than REF's worst. A loaded machine, which widens the runs, therefore
cannot make identical code fail. One high outlier among REF's runs can still
hide a regression; --runs 5 narrows that. Each run's table is printed as it
ends, and the spread of the runs under the medians.

The build is the Debug configuration (the recorder is compiled out of
Release) with Swift optimisation on (-O). Every DREAMAIL_* switch of
Config/Signing.xcconfig is set on the command line (SWITCHES), so the
git-ignored Config/Local.xcconfig, present only in this tree, changes
nothing: Calendar, Chat, AI and OpenPGP on, no update channel. Each tree gets its own DerivedData under
build/bench-smooth.noindex.
"""
import argparse
import json
import math
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
BENCH_CLASS = "DreaMailUITests/SmoothnessBenchUITests"
BENCH_SOURCE = Path("Tests/DreaMailUITests/Bench/SmoothnessBenchUITests.swift")
UI_TEST_BUNDLE_ID = "io.github.bateman.DreaMail.uitest"
DROP_FACTOR = 1.5
WORSE = 1.10
SHARE_FLOOR = 0.005
DEFAULT_RUNS = 3
# Every DREAMAIL_* setting of Config/Signing.xcconfig, the same for both trees.
SWITCHES = ["DREAMAIL_CALENDAR=YES", "DREAMAIL_CHAT=YES", "DREAMAIL_AI_FEATURES=YES",
            "DREAMAIL_PGP=YES", "DREAMAIL_UPDATE_CHANNEL=", "DREAMAIL_BUILD_NUMBER=0",
            "DREAMAIL_COMMIT=", "DREAMAIL_COMMIT_DATE="]
LINE = re.compile(r"BENCH-SMOOTH (\{.*\})")


def percentile(values, p):
    """Nearest rank: the smallest value with at least p% of them at or below it."""
    if not values:
        raise ValueError("no values")
    ordered = sorted(values)
    rank = max(1, math.ceil(p / 100 * len(ordered)))
    return ordered[rank - 1]


def stats(intervals, refresh_ms):
    dropped = sum(1 for i in intervals if i > DROP_FACTOR * refresh_ms)
    return {"frames": len(intervals), "refresh_ms": refresh_ms,
            "p50": percentile(intervals, 50), "p99": percentile(intervals, 99),
            "dropped": dropped, "dropped_share": dropped / len(intervals)}


def parse(log):
    """Scenario name -> stats, from the BENCH-SMOOTH lines of a test log."""
    results = {}
    for match in LINE.finditer(log):
        record = json.loads(match[1])
        if record.get("off"):
            continue
        if record["intervals_ms"]:
            results[record["scenario"]] = stats(record["intervals_ms"], record["refresh_ms"])
    return results


def median(values):
    ordered = sorted(values)
    mid = len(ordered) // 2
    return ordered[mid] if len(ordered) % 2 else (ordered[mid - 1] + ordered[mid]) / 2


def spread(values):
    return max(values) - min(values)


def regressions(old, new):
    """`old`, `new`: scenario -> list of stats, one per run. Messages for each
    metric whose median is more than 10% worse in `new`, worse by at least its
    fixed floor (a refresh interval for p99, 0.5 points for the share), and
    whose runs do not overlap REF's: even the best run of `new` is worse than
    the worst run of `old`. One high outlier among REF's runs can still hide a
    regression; more runs (--runs 5) narrow that."""
    found = []
    for name in sorted(old.keys() & new.keys()):
        floors = {"p99": new[name][0]["refresh_ms"], "dropped_share": SHARE_FLOOR}
        for metric, floor in floors.items():
            before = [r[metric] for r in old[name]]
            after = [r[metric] for r in new[name]]
            b, a = median(before), median(after)
            if a > b * WORSE and a - b >= floor and min(after) > max(before):
                found.append(f"{name}: {metric} median {b:.3f} -> {a:.3f} "
                             f"(runs {min(after):.3f}..{max(after):.3f} vs {min(before):.3f}..{max(before):.3f})")
    for name in sorted(old.keys() - new.keys()):
        found.append(f"{name}: measured in REF only")
    return found


def spreads(results):
    """Per scenario, the min-max range of p99 and of the dropped share over the runs."""
    return {name: (spread([r["p99"] for r in runs]), spread([r["dropped_share"] for r in runs]))
            for name, runs in results.items()}


def merge(runs):
    """A list of per-run {scenario: stats} -> {scenario: [stats, ...]}."""
    merged = {}
    for run_results in runs:
        for name, s in run_results.items():
            merged.setdefault(name, []).append(s)
    return merged


def median_table(results, title):
    """The table of the per-scenario median runs, plus the spread of each metric."""
    med = {n: {**runs[0], "p50": median([r["p50"] for r in runs]), "p99": median([r["p99"] for r in runs]),
               "dropped_share": median([r["dropped_share"] for r in runs]),
               "dropped": round(median([r["dropped"] for r in runs]))} for n, runs in results.items()}
    lines = [table(med, f"{title} (median of {max(len(r) for r in results.values())} runs)"),
             "  spread over the runs (max - min): p99 / dropped share"]
    for name, (p99, share) in sorted(spreads(results).items()):
        lines.append(f"  {name:<22}{p99:>7.2f} ms / {share:.1%}")
    return "\n".join(lines)


def table(results, title):
    lines = [title, f"{'scenario':<22}{'frames':>8}{'refresh':>9}{'p50 ms':>9}{'p99 ms':>9}{'dropped':>14}"]
    for name, s in sorted(results.items()):
        lines.append(f"{name:<22}{s['frames']:>8}{s['refresh_ms']:>9.2f}{s['p50']:>9.2f}{s['p99']:>9.2f}"
                     f"{s['dropped']:>7} ({s['dropped_share']:.1%})")
    return "\n".join(lines)


def xcodebuild(action, src, dd, extra=()):
    arch = subprocess.run(["uname", "-m"], capture_output=True, text=True).stdout.strip()
    cmd = ["xcodebuild", action, "-project", "DreaMail.xcodeproj", "-scheme", "DreaMailUITests",
           "-destination", f"platform=macOS,arch={arch}", "-derivedDataPath", str(dd),
           f"-only-testing:{BENCH_CLASS}", *extra,
           f"DREAMAIL_DEBUG_BUNDLE_ID={UI_TEST_BUNDLE_ID}",
           "CODE_SIGN_STYLE=Manual", "CODE_SIGN_IDENTITY=-", "DEVELOPMENT_TEAM=",
           "SWIFT_OPTIMIZATION_LEVEL=-O", *SWITCHES]
    return subprocess.run(cmd, cwd=src, capture_output=True, text=True)


def build(src, label):
    dd = REPO / "build" / "bench-smooth.noindex" / label
    print(f"building {label} ({src}) ...", flush=True)
    done = xcodebuild("build-for-testing", src, dd)
    if done.returncode != 0:
        sys.stderr.write(done.stdout[-4000:] + done.stderr[-2000:])
        raise SystemExit(f"build of {label} failed")
    return dd


def measure(src, dd, label):
    # The window frame a previous run saved would change the first size.
    subprocess.run(["defaults", "delete", UI_TEST_BUNDLE_ID], capture_output=True)
    print(f"running {label} ...", flush=True)
    done = xcodebuild("test-without-building", src, dd)
    log = dd.parent / f"{dd.name}.log"  # outside dd: the ref folder is deleted at the end
    log.write_text(done.stdout + done.stderr)
    results = parse(done.stdout)
    if done.returncode != 0 or not results:
        raise SystemExit(f"the benchmark run of {label} failed: see {log}")
    return results


def gen(src):
    if subprocess.run(["make", "gen"], cwd=src).returncode != 0:
        raise SystemExit(f"make gen failed in {src}")


def run(_args):
    results = measure(REPO, build(REPO, "this"), "this")
    print(table(results, "this tree"))
    return 0


def compare(args):
    if args.runs < 1:
        raise SystemExit("--runs must be at least 1")
    if args.ref.startswith("-"):
        raise SystemExit(f"not a branch or sha: {args.ref}")
    with tempfile.TemporaryDirectory(prefix="bench-smooth-") as tmp:
        ref_src = Path(tmp) / "ref"
        # git's own message ("invalid reference") reaches the terminal.
        if subprocess.run(["git", "worktree", "add", "--detach", str(ref_src), args.ref],
                          cwd=REPO).returncode != 0:
            raise SystemExit(f"cannot check out {args.ref}")
        try:
            if not (ref_src / BENCH_SOURCE).exists():
                raise SystemExit(f"{args.ref} predates the benchmark ({BENCH_SOURCE} is missing)")
            gen(ref_src)
            ref_dd, this_dd = build(ref_src, "ref"), build(REPO, "this")
            # A B A B ...: load that drifts during the session hits both trees alike.
            # --this-first starts with this tree, to see whether running first costs.
            trees = [("ref", ref_src, ref_dd), ("this", REPO, this_dd)]
            if args.this_first:
                trees.reverse()
            runs = {"ref": [], "this": []}
            for i in range(args.runs):
                for label, src, dd in trees:
                    runs[label].append(measure(src, dd, f"{label} {i + 1}/{args.runs}"))
                    print(table(runs[label][-1], f"{label} run {i + 1}/{args.runs}"), flush=True)
            old, new = merge(runs["ref"]), merge(runs["this"])
        finally:
            subprocess.run(["git", "worktree", "remove", "--force", str(ref_src)],
                           cwd=REPO, capture_output=True)
            shutil.rmtree(REPO / "build" / "bench-smooth.noindex" / "ref", ignore_errors=True)
    print(median_table(old, f"REF {args.ref}"))
    print()
    print(median_table(new, "this tree"))
    found = regressions(old, new)
    print()
    print("\n".join(["more than 10% worse:"] + found) if found else "no metric more than 10% worse")
    return 1 if found else 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("run").set_defaults(func=run)
    cmp = sub.add_parser("compare")
    cmp.add_argument("ref")
    cmp.add_argument("--runs", type=int, default=DEFAULT_RUNS, help="runs per tree, interleaved")
    cmp.add_argument("--this-first", action="store_true", help="run this tree before REF")
    cmp.set_defaults(func=compare)
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
