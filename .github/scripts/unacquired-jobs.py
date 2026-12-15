#!/usr/bin/env python3
"""Which jobs of a failed CI run to re-run because they never got a runner.

Usage: unacquired-jobs.py JOBS_JSON    (the API's runs/{id}/jobs answer)

Prints the ids of the jobs to re-run, one per line, and nothing when the
run must stay red. A job never acquired a runner when it ended failed or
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


def main(argv: list[str]) -> int:
    with open(argv[0]) as handle:
        jobs = json.load(handle)["jobs"]
    for job_id in jobs_to_rerun(jobs):
        print(job_id)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
