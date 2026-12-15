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
    def result(self, p99, share):
        return {"p99": p99, "dropped_share": share}

    def test_ten_percent_is_the_limit(self):
        old = {"scroll": self.result(20.0, 0.10)}
        self.assertEqual(bench.regressions(old, {"scroll": self.result(22.0, 0.11)}), [])
        found = bench.regressions(old, {"scroll": self.result(22.1, 0.10)})
        self.assertEqual(len(found), 1)
        self.assertIn("p99", found[0])
        found = bench.regressions(old, {"scroll": self.result(10.0, 0.111)})
        self.assertEqual(len(found), 1)
        self.assertIn("dropped_share", found[0])

    def test_better_or_missing(self):
        old = {"a": self.result(20.0, 0.1), "b": self.result(20.0, 0.0)}
        self.assertEqual(bench.regressions(old, {"a": self.result(5.0, 0.0), "b": self.result(20.0, 0.0)}), [])
        # A scenario that no longer runs is reported, not passed over.
        self.assertEqual(bench.regressions(old, {"a": self.result(5.0, 0.0)}), ["b: measured in REF only"])


if __name__ == "__main__":
    unittest.main()
