"""scripts/bench-smooth.py: nearest-rank percentiles, the dropped-frame
count (longer than 1.5 x refresh), the log parser and the 10% rule.

    python3 -m unittest discover -s scripts/tests -v
"""

import importlib.util
import json
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "bench-smooth.py"
spec = importlib.util.spec_from_file_location("bench_smooth", SCRIPT)
bench = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bench)


class PercentileTests(unittest.TestCase):
    def test_nearest_rank(self):
        values = list(range(1, 101))  # 1..100
        self.assertEqual(bench.percentile(values, 50), 50)
        self.assertEqual(bench.percentile(values, 99), 99)
        self.assertEqual(bench.percentile(values, 100), 100)
        self.assertEqual(bench.percentile([5, 1, 3], 50), 3)
        self.assertEqual(bench.percentile([7], 99), 7)
        # Fewer than 100 values: p99 is the largest.
        self.assertEqual(bench.percentile([1, 2, 3, 40], 99), 40)

    def test_empty_is_refused(self):
        with self.assertRaises(ValueError):
            bench.percentile([], 50)


class StatsTests(unittest.TestCase):
    def test_dropped_is_longer_than_one_and_a_half_refreshes(self):
        # 60 Hz: 16.67 ms; the threshold is 25 ms, itself not dropped.
        s = bench.stats([16.7, 16.6, 25.0, 25.1, 50.0, 16.7, 16.7, 16.7], 16.667)
        self.assertEqual(s["dropped"], 2)
        self.assertEqual(s["frames"], 8)
        self.assertAlmostEqual(s["dropped_share"], 0.25)
        self.assertEqual(s["p50"], 16.7)
        self.assertEqual(s["p99"], 50.0)

    def test_parse_reads_the_test_lines_and_skips_panels_off(self):
        record = {"scenario": "list scroll", "refresh_ms": 8.333, "intervals_ms": [8.3, 8.4, 30.0]}
        log = ("Test Case started\n"
               f"BENCH-SMOOTH {json.dumps(record)}\n"
               'BENCH-SMOOTH {"scenario": "panels", "off": true}\n')
        results = bench.parse(log)
        self.assertEqual(list(results), ["list scroll"])
        self.assertEqual(results["list scroll"]["dropped"], 1)


class RegressionTests(unittest.TestCase):
    def runs(self, p99s, shares=None, refresh=8.33):
        shares = shares or [0.0] * len(p99s)
        return [{"p99": p, "dropped_share": d, "refresh_ms": refresh} for p, d in zip(p99s, shares)]

    def check(self, old, new, **kw):
        return bench.regressions({"scroll": self.runs(old, **kw)}, {"scroll": self.runs(new, **kw)})

    def test_median_and_spread(self):
        self.assertEqual(bench.median([3, 1, 2]), 2)
        self.assertEqual(bench.median([4, 1, 2, 3]), 2.5)
        self.assertEqual(bench.spread([3, 1, 2]), 2)

    def test_overlapping_runs_pass_and_separated_runs_are_flagged(self):
        # Medians 25 -> 35 (+10, above the floor) but the runs overlap: noise.
        self.assertEqual(self.check([20.0, 25.0, 30.0], [30.0, 35.0, 40.0]), [])
        # The same medians gap with the runs apart: flagged.
        self.assertEqual(len(self.check([20.0, 20.0, 20.0], [30.0, 30.0, 40.0])), 1)

    def test_one_noisy_run_does_not_hide_a_regression(self):
        for old, new in [([20, 20, 20], [30, 30, 40]), ([20, 20, 20], [25, 35, 45]),
                         ([20, 20, 27], [30, 31, 30]), ([25, 25, 41.6], [41.6] * 3)]:
            with self.subTest(old=old, new=new):
                # Judged by the rule: the median is worse by > 10% and > 8.33 ms,
                # and the best new run beats the worst old run only in the last case.
                expected = 0 if max(old) >= min(new) else 1
                self.assertEqual(len(self.check([float(x) for x in old], [float(x) for x in new])), expected)

    def test_noisy_self_compare_passes(self):
        # The failure that motivated this: p99 23.7 vs 33.0 ms on identical code.
        self.assertEqual(self.check([23.7, 33.0, 25.0], [33.0, 24.0, 41.0]), [])
        self.assertEqual(self.check([23.7, 33.0, 25.0], [33.0, 33.0, 23.7]), [])

    def test_clear_regression_fails(self):
        found = self.check([20.0, 21.0, 20.5], [40.0, 41.0, 39.0])
        self.assertEqual(len(found), 1)
        self.assertIn("p99", found[0])
        self.assertIn("runs 39.000..41.000 vs 20.000..21.000", found[0])

    def test_small_real_regression_above_the_floor_fails(self):
        # 20 -> 30 ms (+50%), tight runs: above one refresh.
        self.assertEqual(len(self.check([20.0, 20.2, 20.4], [30.0, 30.2, 30.4])), 1)

    def test_ten_percent_and_floors(self):
        # 109 vs 100 clears the one-refresh floor (9 >= 8.33) but is not over 10%: not flagged.
        old10 = {"s": self.runs([100.0] * 3, [0.10] * 3)}
        self.assertEqual(bench.regressions(old10, {"s": self.runs([109.0] * 3, [0.11] * 3)}), [])
        self.assertEqual(len(bench.regressions(old10, {"s": self.runs([111.0] * 3, [0.10] * 3)})), 1)
        # Over 10% but within one refresh: not flagged.
        self.assertEqual(self.check([16.66] * 3, [24.5] * 3), [])
        self.assertEqual(len(self.check([16.66] * 3, [25.5] * 3)), 1)
        # Share: one drop in 1,000 frames is under 0.5 points, one in 100 is over.
        self.assertEqual(self.check([16.66] * 3, [16.66] * 3, shares=[0.0] * 3), [])
        old = {"s": self.runs([16.66] * 3, [0.0] * 3)}
        self.assertEqual(bench.regressions(old, {"s": self.runs([16.66] * 3, [0.001] * 3)}), [])
        found = bench.regressions(old, {"s": self.runs([16.66] * 3, [0.01] * 3)})
        self.assertIn("dropped_share", found[0])

    def test_one_outlier_run_does_not_move_the_median(self):
        self.assertEqual(self.check([20.0, 20.0, 20.0], [20.0, 20.0, 90.0]), [])

    def test_missing_scenario_is_reported(self):
        old = {"a": self.runs([20.0]), "b": self.runs([20.0])}
        self.assertEqual(bench.regressions(old, {"a": self.runs([5.0])}), ["b: measured in REF only"])

    def test_merge_and_table_show_the_spread(self):
        s = lambda p: bench.stats([8.3] * 98 + [p, p], 8.33)
        merged = bench.merge([{"scroll": s(10.0)}, {"scroll": s(30.0)}, {"scroll": s(20.0)}])
        self.assertEqual(len(merged["scroll"]), 3)
        out = bench.median_table(merged, "t")
        self.assertIn("median of 3 runs", out)
        self.assertIn("20.00 ms", out)

    def test_both_trees_get_every_switch_of_the_xcconfig(self):
        xcconfig = (Path(__file__).resolve().parents[2] / "Config" / "Signing.xcconfig").read_text()
        defined = {line.split("=")[0].strip() for line in xcconfig.splitlines()
                   if line.startswith("DREAMAIL_") and "=" in line}
        self.assertEqual(defined, {switch.split("=")[0] for switch in bench.SWITCHES})

if __name__ == "__main__":
    unittest.main()
