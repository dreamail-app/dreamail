# Performance benchmarks

Reproducible startup and memory measurements of the Release app on the demo
mailbox (`DREAMAIL_DEMO=1`: fixed fictional mail, no Google account).
Inbox latency under UI automation is measured separately
(`.github/workflows/inbox-latency.yml`).

## Run

    make bench-startup     # cold and warm launch to the first inbox row
    make bench-memory      # idle phys_footprint after launch
    make bench-startup BENCH_RUNS=10

Each target builds Release (`make bench-build`) and runs
`scripts/bench-memory-startup.py`, which launches the app with `open`, reads
its PID and measures only that process. It opens the app window: run it with
the display awake, one benchmark at a time, with no other heavy work.
Results are the median of `BENCH_RUNS` (default 5) runs, with min and max.

## Method

- Build: Release, signing flags as `make install`; the AI, Calendar, Chat
  and PGP switches are off.
- Warm-up: the first launch of a new build is discarded; macOS checks a new
  binary and that launch takes about 30 s.
- Cold: the demo database is removed before the launch, so the app seeds it
  again. This is a cold database, not a cold disk cache (that needs `purge`
  with sudo).
- Warm: relaunch on the existing demo database.
- First inbox row: seconds from the launch command to the first
  `reload.total` perf event (`DREAMAIL_PERF=1`, unified log), when the thread
  list is loaded. The row is painted a few frames later.
- Memory: `phys_footprint` from `footprint` 15 s after the first row (idle).
  Memory after opening N conversations is not automated: it needs UI
  scripting, which needs the Accessibility permission.

## Results

Apple silicon Mac, macOS 27.2, v0.10.0 (`93471842`), 2026-12-11.

| Measurement | Median | Min to max |
|---|---|---|
| Cold launch to first row | 0.87 s | 0.85 to 0.91 s |
| Warm launch to first row | 0.83 s | 0.82 to 0.85 s |
| Idle phys_footprint | 96.5 MB | 96.2 to 97.5 MB |

Compare numbers only from the same machine. Add a row when a change affects
startup or memory. There is no CI threshold: the runners are shared.

## Smoothness

    make bench-smooth                    # this tree: p50, p99, dropped frames
    git fetch origin
    make bench-smooth-compare REF=origin/main   # REF and this tree, back to back

`scripts/bench-smooth.py` builds the UI-test app (Debug configuration with
`-O`; every `DREAMAIL_*` switch set on the command line, the same for both
trees: Calendar, Chat, AI and OpenPGP on, no update channel; the git-ignored
`Config/Local.xcconfig` changes nothing) and runs `SmoothnessBenchUITests`
(`Tests/DreaMailUITests/Bench/`, never run by CI). XCUITest takes over the
desktop: run it alone, with the display awake. Scenarios on the demo inbox:

- list scroll: the Inbox with both older pages loaded, top to bottom and back;
- html message scroll: the CI report message (t3) in the reading pane;
- window resize: the bottom-right corner to the minimum size and to the
  screen's edge, twice (a live resize, not macOS full screen);
- panels open/close: Calendar (⌥⌘K) and Chat (⌥⌘J), three times each.

The app (`FrameIntervalRecorder`, UI-test build with
`DREAMAIL_BENCH_FRAMES=1` only) records the time between its main-thread
display-link callbacks; the test reads them through accessibility. p50 and
p99 are nearest-rank percentiles; a dropped frame is an interval longer
than 1.5 × the refresh interval. `compare` runs each tree 3 times (`--runs N`), interleaved REF, this, REF,
this, ..., and fails when the median p99 or the median share of dropped
intervals is more than 10% worse than REF's, and worse by more than a noise
floor: one refresh interval (p99) or 0.5 percentage points (share), or 1.5
times the larger max-min spread of the two trees' runs, whichever is greater.
The spreads are printed under the tables (DEC-260).
`--this-first` (`python3 scripts/bench-smooth.py compare --this-first REF`)
runs this tree before REF, to check that the order does not decide.

The measured blocks avoid element queries beyond the window that anchors
the scroll and drag coordinates: a query walks the app's accessibility tree
on its main thread (over 1 s with a panel open) and would be counted as the
app's own stalls.

### Samples

Apple silicon Mac, macOS 27.2, 120 Hz display, 2026-12-15, with about ten
other agents building and testing on the same machine: samples from a busy
machine, not a baseline. `make bench-smooth-compare REF=HEAD` (identical
code, back to back):

| Scenario | Frames | p50 | p99 (run 1 / run 2) | Dropped (run 1 / run 2) |
|---|---|---|---|---|
| list scroll | 2,158 / 2,176 | 8.33 ms | 23.7 / 33.0 ms | 1.8% / 1.5% |
| html message scroll | 1,252 / 1,248 | 8.33 ms | 8.33 / 8.33 ms | 0.2% / 0.2% |
| window resize | 3,959 / 3,948 | 8.33 ms | 8.33 / 8.33 ms | 0.7% / 0.8% |
| panels open/close | 1,576 / 1,576 | 8.33 ms | 236 / 238 ms | 3.1% / 3.5% |

These samples predate the noise floors: with the bare 10% rule, identical
code failed on three metrics. With the floors, the panels (+0.4 points) and
the HTML message (0.2% both) pass; list scroll p99 (+9.3 ms, more than one
refresh) still fails. Read a failure as "look", and repeat it on a quiet
machine before calling it a regression.
