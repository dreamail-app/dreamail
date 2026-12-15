#!/usr/bin/env python3
"""Which jobs of a failed CI run to re-run because they never got a runner.

Usage: unacquired-jobs.py JOBS_JSON RUN_ID RUNS_JSON
  JOBS_JSON  the API's runs/{RUN_ID}/jobs answer
  RUNS_JSON  the API's newest CI run of the same branch and event
             (workflows/ci.yml/runs?branch=...&event=...&per_page=1)

Prints the ids of the jobs to re-run, one per line, and nothing when the
run must stay red. Only the newest run of its branch and event is re-run:
a re-run joins the concurrency group again (`push:main`, or the branch)
and would cancel a newer run. A job never acquired a runner when it ended failed or
cancelled with no step run and no runner assigned: GitHub's "The job was
not acquired by Runner of type hosted even after multiple attempts"
leaves `steps: []`, `runner_id: 0` and `runner_name: ""` (recorded in
fixtures/jobs-not-acquired.json). A job that started a step, or ran on a
runner, ran: when any such job failed, timed out or was cancelled, nothing
is re-run, so a test that ran and failed is never retried. `CI result`
only reports the other jobs and is ignored.

Standard library only.
"""

from __future__ import annotations

import json
import sys

REPORT_JOB = "CI result"


def never_acquired(job: dict) -> bool:
    return (job["conclusion"] in ("failure", "cancelled")
            and not job.get("steps") and not job.get("runner_id") and not job.get("runner_name"))


def jobs_to_rerun(jobs: list[dict]) -> list[int]:
    bad = [job for job in jobs
           if job["name"] != REPORT_JOB and job["conclusion"] not in ("success", "skipped", "neutral")]
    if not bad or not all(never_acquired(job) for job in bad):
        return []
    return [job["id"] for job in bad]


def is_newest(run_id: int, runs: dict) -> bool:
    newest = runs.get("workflow_runs") or [{}]
    return newest[0].get("id") == run_id


def main(argv: list[str]) -> int:
    with open(argv[0]) as handle:
        jobs = json.load(handle)["jobs"]
    with open(argv[2]) as handle:
        runs = json.load(handle)
    if not is_newest(int(argv[1]), runs):
        print(f"Run {argv[1]} is no longer the newest of its branch: not re-run", file=sys.stderr)
        return 0
    for job_id in jobs_to_rerun(jobs):
        print(job_id)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
