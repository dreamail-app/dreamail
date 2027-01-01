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
    make bench-smooth-compare REF=origin/main   # REF and this tree, interleaved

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
intervals is more than 10% worse than REF's, worse by at least one refresh
interval (p99) or 0.5 percentage points (share), and the runs do not
overlap: even the best run of this tree is worse than REF's worst. One high
outlier among REF's runs can still hide a regression; `--runs 5` narrows
that. The spread of the runs is printed under the tables (DEC-260, DEC-279).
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

These single-run samples predate the repeated runs: with the bare 10% rule
identical code failed on three metrics, and with the fixed floors list
scroll p99 (+9.3 ms) still did. Since DEC-279 a compare judges the median of
3 interleaved runs and flags only runs that do not overlap, so that
self-compare passes. A failure still deserves a second look.

## Other mail clients

`scripts/benchmarks/clients/` compares DreaMail with other mail clients on one
GitHub macOS runner, after the method of Flectar Mail's own
[performance page](https://github.com/flectar/mail/blob/main/docs/performance.md).
Start it by hand on a branch: workflow "Inbox latency", input `clients`, for
example `dreamail thunderbird betterbird flectar nimbra`. They are
measured in that order, each one's results are uploaded as soon as it is done,
and a run that measures none ends red.

**Plain-text messages only.** WebKit paints no HTML message on the virtual
runner, so this comparison says nothing about HTML messages.

Compare the apps within one table, never a figure of one table with a figure
of another: the runners differ.

Every DreaMail measured here is older than 0.14.8, so what that version
changes in launch and clicks does not show.

**With Flectar Mail and Nimbra.** Run 52998369149, 31 December 2026: a virtual
M1 Mac without a GPU of its own, 3 cores, 7.5 GB, macOS 27.0.1, a window of
1320 x 1120 points. DreaMail is `main` at 32451d07, after 0.14.7. Median
(lowest – highest) of the valid samples. **DreaMail reads a local database
filled before and does not sync; the other two had downloaded the mail and
stayed connected to a local IMAP server.**

| | Samples | DreaMail | Flectar Mail 0.1.0 | Nimbra 0.1.89 |
|---|---:|---:|---:|---:|
| Launch to window, ms | 5 | 1673 (1395 – 2190) | 464 (399 – 590) | 678 (663 – 697), 4 samples |
| Launch to list, ms | 5 | 2820 (2279 – 3423) | 531 (499 – 674) | 691 (663 – 883) |
| Click to first change, ms | 42 | 216 (181 – 325) | 99 (91 – 108) | 49 (39 – 68), 40 samples |
| Click to whole message, ms | 42 | 216 (181 – 325) | 99 (91 – 108) | 49 (39 – 68), 40 samples |
| Memory, footprint, MB | 2 | 146.6 (145.9 – 147.3) | 68.2 (68.1 – 68.2) | 79.2 (79.0 – 79.4) |
| Memory, RSS summed, MB | 2 | 244.8 (244.1 – 245.4) | 252.1 (252.1 – 252.1) | 210.8 (210.5 – 211.0) |
| CPU at rest, ms per s | 2 | 0.30 (0.29 – 0.30) | 0.35 (0.34 – 0.36) | 1.26 (1.24 – 1.28) |
| Wakeups at rest, per s | 2 | 0.04 (0.03 – 0.05) | 0.37 (0.32 – 0.42) | 0.88 (0.83 – 0.93) |

- The three messages, the same for every app: "Notes report deploy travel
  metrics", "Budget planning release customer update" and "Hiring draft
  quarterly customer partner".
- Nimbra: one click opened nothing within 1.5 s, and the next one was then on
  the message already open, so two of 42 clicks give no figure. In one launch
  the time of the window could not be read.
- Here Flectar Mail's memory and use at rest were taken like the others', 60 s
  after the launch, unlike in the next table.
- Hyperbox is left out: it accepts only certificates from public authorities.

**With Flectar Mail, Thunderbird and Betterbird.** Run 52985034710,
31 December 2026: the same kind of virtual Mac, in a window of
1320 x 1120 points. DreaMail is `main` at
32451d07, after 0.14.7. Median (lowest – highest), all samples valid. **DreaMail
reads a local database filled before and does not sync; the others had all 860
messages on the disk and stayed connected to a local IMAP server.**

| | Samples | DreaMail | Thunderbird 162.0 | Betterbird 153.9.0 | Flectar Mail 0.1.0 |
|---|---:|---:|---:|---:|---:|
| Launch to window, ms | 5 | 1559 (1422 – 1695) | 1281 (1239 – 1398) | 1499 (1417 – 1749) | 450 (380 – 566) |
| Launch to list, ms | 5 | 2715 (2255 – 3156) | 2073 (2064 – 2182) | 2514 (2334 – 2816) | 533 (446 – 630) |
| Click to first change, ms | 42 | 240 (184 – 340) | 81 (63 – 150) | 88 (73 – 106) | 105 (92 – 131) |
| Click to whole message, ms | 42 | 240 (184 – 340) | 98 (66 – 183) | 110 (75 – 131) | 105 (92 – 131) |
| Memory, footprint, MB | 2 | 146.6 (145.2 – 148.0) | 482.6 (482.3 – 482.9) | 468.6 (464.5 – 472.6) | 81.8 (81.5 – 82.1) * |
| Memory, RSS summed, MB | 2 | 244.6 (243.1 – 246.1) | 1273.8 (1272.6 – 1275.0) | 1192.3 (1185.1 – 1199.6) | 321.6 (321.1 – 322.2) * |
| CPU at rest, ms per s | 2 | 0.07 (0.06 – 0.09) | 5.07 (4.49 – 5.65) | 8.35 (4.25 – 12.46) | 0.88 (0.78 – 0.97) * |
| Wakeups at rest, per s | 2 | 0.06 (0.05 – 0.07) | 1.25 (1.25 – 1.25) | 1.65 (1.08 – 2.21) | 0.54 (0.53 – 0.55) * |

\* Not taken quite like the others: about two minutes after the launch instead
of one, after its list had been scrolled up and down and read through
accessibility. Flectar Mail opens where it was left, which the script did not
expect.

- This DreaMail loads a message's text when the mouse button goes down. The
  benchmark lets go of the button at once, so it gives that almost no time; a
  person holds it longer. Its clicks here, as in the table above, do not show
  what that change brings.
- Nimbra 0.1.89 has no figures in this run: it connected and showed its list,
  but puts an answer and its message in one row, so one of the three messages
  had no row of its own and the script scrolled past the other two.

**An earlier run.** Run 52724932153, 30 December 2026: a virtual M1 Mac
without a GPU of its own, 3 cores, 7.5 GB, macOS 27.0.1. Median (lowest – highest), all samples
valid. DreaMail is v0.14.6. **It reads a local database filled before and does
not sync, while the others stay connected to a local IMAP server**: this
favours it at rest, and perhaps at launch.

| | Samples | DreaMail | Thunderbird 162.0 | Betterbird 153.9.0 |
|---|---:|---:|---:|---:|
| Launch to window, ms | 5 | 1420 (1376 – 2487) | 2008 (1592 – 2348) | 1183 (1014 – 1381) |
| Launch to list, ms | 5 | 2229 (2103 – 2487) | 2724 (2515 – 3546) | 1883 (1464 – 2098) |
| Click to first change, ms | 40 | 210 (162 – 278) | 80 (54 – 103) | 83 (58 – 97) |
| Click to whole message, ms | 40 | 210 (162 – 278) | 92 (71 – 120) | 91 (75 – 130) |
| Memory, footprint, MB | 2 | 146.9 (146.8 – 147.0) | 484.1 (482.2 – 485.9) | 478.2 (473.6 – 482.8) |
| Memory, RSS summed, MB | 2 | 242.7 (242.6 – 242.8) | 1274.1 (1274.1 – 1274.2) | 1200.0 (1198.9 – 1201.2) |
| CPU at rest, ms per s | 2 | 0.42 (0.36 – 0.47) | 6.57 (4.39 – 8.75) | 4.12 (3.81 – 4.43) |
| Wakeups at rest, per s | 2 | 0.04 (0.03 – 0.05) | 1.75 (1.18 – 2.31) | 1.06 (1.00 – 1.12) |

DreaMail opens a plain-text message in about 2.3 times the time of the other
two. The cause was found afterwards on a real Mac, not in this run: the main
thread is busy for nearly the whole click, first with a screen update that
still shows the old message while the text loads, then with creating, laying
out and drawing the new reading pane once. The steps and their times are in
[#737](https://github.com/dreamail-app/dreamail/issues/737); they come from
another machine and method, so they do not belong in this table.

**Launch, the earlier run.** Run 52531291234, 29 December 2026, measured the
launch of the same versions on the same kind of runner, in a window of
1320 x 800 points. Median (lowest – highest) of 5 launches:

| | DreaMail | Thunderbird 162.0 | Betterbird 153.9.0 |
|---|---:|---:|---:|
| Launch to window, ms | 1306 (1165 – 1758) | 1510 (1351 – 1610) | 1365 (1251 – 1473) |
| Launch to list, ms | 1839 (1748 – 2067) | 2410 (2268 – 2715) | 2190 (2099 – 2389) |

The order changes from run to run. DreaMail showed its list before Thunderbird
in these two runs and after it in run 52985034710; before Betterbird here and
after it in the two later runs with both. So the runs name no winner among
these three.

In run 52724932153 the script failed on Flectar Mail, Hyperbox and Nimbra.

- Mailbox: Flectar's generator at a pinned commit, 860 messages. The IMAP
  clients get them from GreenMail on localhost. DreaMail has no IMAP: a
  throwaway copy of the source (`mailbox.py patch`) puts the same messages in
  its demo database once and keeps them between launches. Nothing of it is in
  the app.
- DreaMail is a Release build with the switches of `make release` on and an
  ad-hoc signature. In the demo mailbox it does not sync, while the IMAP
  clients stay connected to the local server.
- The same plain-text messages for every app, in a window of 1320 x 1120
  points that shows them all. Each is opened once, then ten times more for 40
  clicks: median, fastest, slowest and number of samples. A click, a memory or
  an at-rest sample without the message's text on the screen gives no figure.
- After run 52724932153 there are three messages, opened 14 times each for 42
  clicks, all from the ninth row on: where rows are tall the list is scrolled
  until they are in sight, and the text must be as long as that message's was
  when first opened. After run 52985034710 they are three without an answer and
  not an answer themselves, which every app shows in a row of their own.
- Nimbra replaces itself with a newer version when it quits. In the run it
  cannot reach one, and an app whose version changed has no figures.
- Memory: `footprint` and RSS 60 s after launch with one of these messages
  open, summed over the app, its descendants and every process macOS holds it
  responsible for (WebKit's).
- Speed: read from the screen with ScreenCaptureKit, at the display's 60 Hz,
  so a time is exact to about 17 ms.
- At rest: CPU time and wakeups from `proc_pid_rusage` over 60 s.
- The runner is a virtual Mac without a GPU of its own. Compare apps within
  one run only.

### On a Mac in daily use

`scripts/benchmarks/clients/mac.py` measures DreaMail, Thunderbird and
Betterbird on a real Mac, HTML messages included. In this order:

1. `make bench-mac-preflight` changes nothing and says what is missing.
2. `make bench-mac-prepare` downloads and builds. The Mac stays usable.
3. `make bench-mac-measure` takes about 36 minutes and needs the Mac left
   alone. A moved mouse or a pressed key ends it and keeps what is measured.
4. `make bench-mac-clean` lists what is left; with `YES=1` it removes that.

Everything is in `~/DreaMailBench.noindex` (`BENCH_MAC=` for another folder),
except what macOS keeps for an app that runs, which `clean` lists.

- No sudo, no system setting, no certificate, no Keychain item, nothing in
  /Applications. Only processes it started are ended.
- The measured DreaMail has its own bundle identifier, so its own container,
  database, settings and Keychain services. `isolate.py` removes what that
  does not separate: link schemes, update helper, updates, the notification
  question and the local Ollama. An app that still has one is refused.
- Thunderbird and Betterbird get a profile of their own, but share
  `~/Library/Thunderbird`: on a Mac that has it already they are left out.
- Pictures hold the measured app's windows only. It clicks only while that app
  is in front and its window is under the pointer.
- Memory is `phys_footprint` from `proc_pid_rusage`, as `footprint` needs
  sudo. Never put these figures in one table with those of a CI run.
