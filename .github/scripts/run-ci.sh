#!/usr/bin/env bash
# Runs the whole CI workflow (a manual run: build, unit tests and all the UI
# shards) on REF, whose head is SHA, waits for it, and prints the run id on
# stdout. With --reuse, a pull request, push or manual run that already
# passed on SHA counts and nothing is started, if its unit tests and every UI shard ran
# and passed (a docs-only push run skips them and is green all the same).
# A push run that skipped them because a pull request run had already
# proved its tree (DEC-258) counts too, if that run is a green, full pull
# request run; the log names it. One such run is enough, even if a later run
# failed. With none, the push and manual runs on SHA count together
# (DEC-319): see green_across_runs. While SHA is main's head, a red run there
# is resumed (only its failed jobs run again) instead of starting a new one
# (DEC-327): see resume.
# A pull request run counts only for another REF: it tests a merge with its
# base, not SHA, and main publishes SHA. A new run on main starts only while
# SHA is its head: a run is started on a branch, never on a commit.
# With --check, only that verdict: nothing is started or re-run, and SHA must
# be on the first-parent line of origin/REF in this checkout.
# Used by the Integrate dreamail-openpgp workflow for main (the baseline)
# and for its branch, by `make ui-test-ci` (and so `make release`), and by
# ci.yml on a release (--check).
# Needs jq and gh, logged in or with GH_TOKEN; GH_REPO outside a checkout.
#
# Usage: .github/scripts/run-ci.sh [--reuse|--check] REF SHA
# Exit status: 0 CI passed, 1 CI failed (--check: not proved), 2 the run
# could not be started, found or followed to its end.
set -euo pipefail

mode=""
case "${1:-}" in
  --reuse|--check) mode=$1; shift ;;
esac
ref=${1:?usage: run-ci.sh [--reuse|--check] REF SHA}
sha=${2:?usage: run-ci.sh [--reuse|--check] REF SHA}
# A detached checkout, as `make release` runs in: only main's head is accepted.
[ "$ref" != HEAD ] || ref=main

runs() {
  gh run list --workflow ci.yml --event workflow_dispatch --commit "$sha" --limit 50 \
    --json databaseId,status,conclusion --jq "$1"
}

# jq: the macOS jobs among the input's, and whether none is missing.
macos_jobs='def macos_jobs: map(select(.name == "Unit tests & build" or (.name | startswith("UI smoke tests ("))
      or .name == "UI tests with Google Calendar on" or .name == "UI tests with Google Chat on"));
  def complete: length >= 7 and any(.name == "Unit tests & build")
      and any(.name == "UI tests with Google Calendar on") and any(.name == "UI tests with Google Chat on");'
# jq: a job that never got a runner (as in unacquired-jobs.py), and each job
# of several runs with all its results and the newest one.
# shellcheck disable=SC2016  # ${{ is text here
job_results='def no_runner: (.conclusion == "failure" or .conclusion == "cancelled")
      and .steps == [] and (.runner_id // 0) == 0;
  def by_job: [.[] | select(.conclusion != "skipped" and (.name | . != "CI result"
                  and . != "Stop the run after a unit failure" and (contains("${{") | not)))]
    | group_by(.name)
    | map({name: .[0].name, results: map(select(no_runner | not))} | .last = (.results | max_by(.completed_at)));'

# Whether run $1 ran the unit tests, every UI shard and the Calendar and
# Chat UI jobs, and all of them passed.
full_run() {
  [ "$(gh run view "$1" --json jobs --jq "$macos_jobs"'
        .jobs | macos_jobs | complete and all(.conclusion == "success")')" = true ]
}

# Whether the push and manual runs $@ on SHA prove it together, when macOS
# runners are too few for one run to get all of its jobs. Each job's newest
# result counts, over every attempt of every run, and must be a pass: a
# newer failure is never hidden by an older pass, nor by its own re-run
# still going (a job with no end yet is older than any result). A job that
# never got a runner has no result (as in unacquired-jobs.py), and a job
# that passed in no run fails the check, so no shard can be missing. Pull
# request runs stay out: they test a merge with main, not SHA. Left out:
# `CI result` and the stop after a unit failure, which only follow the other
# jobs, and a skipped or cancelled job whose name was never filled in.
green_across_runs() {
  local all
  all=$(all_jobs "$@") || return 1
  jq -ers "$macos_jobs $job_results"'
    by_job | if all(.last.conclusion == "success") and (macos_jobs | complete)
      then .[] | "  \(.name): run \(.last.run_id)" else empty end' <<< "$all"
}

# Every job of the runs $@, over all their attempts.
all_jobs() {
  local id
  for id in "$@"; do
    # An unread run could hold the newer failure: no answer, no proof.
    gh api --paginate "repos/{owner}/{repo}/actions/runs/$id/jobs?filter=all&per_page=100" \
      --jq '.jobs[]' || return 1
  done
}

# The push and manual runs on SHA, newest first.
own_runs() {
  gh run list --workflow ci.yml --commit "$sha" --limit 200 --json databaseId,event \
    --jq '.[] | select(.event == "push" or .event == "workflow_dispatch") | .databaseId'
}

# Whether CI passed on SHA (see the top); prints the run id.
gate() {
  local candidates id proof own proved pull_request=pull_request
  [ "$ref" != main ] || pull_request=""
  candidates=$(gh run list --workflow ci.yml --commit "$sha" --limit 50 \
    --json databaseId,event,status,conclusion \
    --jq '.[] | select((.event == "'"$pull_request"'" or .event == "push" or .event == "workflow_dispatch")
                       and .status == "completed" and .conclusion == "success") | .databaseId') || return 1
  for id in $candidates; do
    if full_run "$id"; then
      echo "A CI run with the UI shards already passed on $ref ($sha): run $id." >&2
      echo "$id"
      return 0
    fi
    # A push run on main skipped by proof: its passed "Tree proved by run N"
    # job. Only a push run: a pull request run's workflow is the branch's own.
    proof=$(gh run view "$id" --json event,jobs --jq '[select(.event == "push") | .jobs[]
          | select(.conclusion == "success") | .name
          | capture("^Tree proved by run (?<run>[0-9]+)$").run][0] // empty') || return 1
    if [ -n "$proof" ] && [ "$(gh run view "$proof" --json event,status,conclusion \
          --jq '.event == "pull_request" and .status == "completed" and .conclusion == "success"')" = true ] \
        && full_run "$proof"; then
      echo "CI passed on $ref ($sha): run $id, whose tree pull request run $proof proved with the UI shards." >&2
      echo "$id"
      return 0
    fi
  done
  own=$(own_runs) || return 1
  # shellcheck disable=SC2086  # ids, one word each
  if [ -n "$own" ] && proved=$(green_across_runs $own); then
    echo "CI passed on $ref ($sha) over several runs, each job's newest result:" >&2
    echo "$proved" >&2
    head -n 1 <<< "$own"
    return 0
  fi
  return 1
}

main_head() {
  gh api "repos/{owner}/{repo}/git/ref/heads/main" --jq .object.sha
}

# Whether SHA is main's head right now: a re-run of an older push run on main
# would cancel the newest commit's run (they share a concurrency group).
is_main_head() {
  [ "$(main_head)" = "$sha" ]
}

# Waits up to $3 times 5 seconds for run $1 to have a newer attempt than $2.
new_attempt() {
  local now
  for _ in $(seq 1 "$3"); do
    now=$(gh run view "$1" --json attempt --jq .attempt) || now=""
    if [ -n "$now" ] && [ "$now" != "$2" ]; then
      return 0
    fi
    sleep 5
  done
  return 1
}

# Waits for run $1 to end, whatever its result.
follow() {
  gh run watch "$1" --exit-status --interval 30 > /dev/null || true
  if [ "$(gh run view "$1" --json status --jq .status)" != completed ]; then
    echo "CI run $1: could not follow it to its end." >&2
    exit 2
  fi
}

# Takes the newest push or manual run of SHA on main to its next result:
# follows it when it is going, re-runs its failed jobs when it ended red.
# Status 1 when there is nothing to resume, or in any doubt: the caller
# starts a new run. One re-run per job: a job that failed twice on SHA, on a
# runner, ends the script as a failure. A cancelled job that had a runner
# counts as failed (a job over its time limit ends that way too), unless the
# unit tests failed in that attempt: stop-on-unit-failure cancelled it. One
# that never got a runner does not count.
resume() {
  local newest id attempt status conclusion own all twice tries
  is_main_head || return 1
  newest=$(gh run list --workflow ci.yml --branch main --commit "$sha" --limit 50 \
    --json databaseId,event,attempt,status,conclusion \
    --jq '[.[] | select(.event == "push" or .event == "workflow_dispatch")][0] // empty
          | "\(.databaseId) \(.attempt) \(.status) \(.conclusion)"') || return 1
  read -r id attempt status conclusion <<< "$newest"
  [ -n "$id" ] || return 1
  if [ "$status" != completed ]; then
    echo "CI on $ref: run $id is going, waiting for it." >&2
    run=$id
    follow "$id"
    return 0
  fi
  case "$conclusion" in failure|timed_out|cancelled) ;; *) return 1 ;; esac
  own=$(own_runs) || return 1
  # shellcheck disable=SC2086  # ids, one word each
  all=$(all_jobs $own) || return 1
  # An attempt that did not repeat a job lists it again, with its old runner
  # and start time: one result, not two, and its first attempt is the real one.
  twice=$(jq -rs "$job_results"'
      map(select(.name == "Unit tests & build" and .conclusion == "failure") | [.run_id, .run_attempt]) as $stopped
      | by_job | map(select(.last.conclusion != "success")
      | select(.results | sort_by(.run_attempt) | unique_by([.runner_id, .started_at])
               | map(select(.conclusion == "failure" or .conclusion == "timed_out" or (.conclusion == "cancelled"
                            and ([.run_id, .run_attempt] as $attempt | any($stopped[]; . == $attempt) | not))))
               | length >= 2) | .name) | join(", ")' <<< "$all") || return 1
  run=$id
  if [ -n "$twice" ]; then
    echo "CI failed on $ref ($sha): failed again after its re-run: $twice." >&2
    echo "If that is not the code's fault, re-run it by hand and start again: gh run rerun $id --failed" >&2
    exit_red
  fi
  is_main_head || return 1
  echo "CI on $ref: run $id ended red, re-running its failed jobs." >&2
  # Refused when another re-run started first (rerun-unacquired.yml, or a
  # person): then that attempt shows up in a moment, and is followed.
  tries=60
  gh api -X POST "repos/{owner}/{repo}/actions/runs/$id/rerun-failed-jobs" > /dev/null || tries=12
  if ! new_attempt "$id" "$attempt" "$tries"; then
    [ "$tries" = 60 ] || return 1
    echo "CI run $id: its re-run did not start." >&2
    exit 2
  fi
  follow "$id"
}

run=""
exit_red() {
  echo "$run"
  exit 1
}

if [ "$mode" = --check ]; then
  if [[ ! "$sha" =~ ^[0-9a-f]{40}$ ]] \
      || ! line=$(git rev-list --first-parent "refs/remotes/origin/$ref") \
      || ! grep -qx "$sha" <<< "$line"; then
    echo "$sha is not a commit of $ref: not proved." >&2
    exit 1
  fi
  gate || { echo "No full green CI on $sha: not proved." >&2; exit 1; }
  exit 0
fi

# Starts a manual run on REF and finds it. The dispatch returns no run id:
# the new run is the one that was not there before (no clock comparison).
start() {
  local before head
  if [ "$ref" = main ]; then
    head=$(main_head) || head="an unknown commit (failed lookup)"
    if [ "$head" != "$sha" ]; then
      echo "main is at $head, not at $sha: a run started now would not test $sha. None started." >&2
      exit 2
    fi
  fi
  before=$(runs '[.[].databaseId] | map(tostring) | join(" ")') || exit 2
  gh workflow run ci.yml --ref "$ref" >&2 || exit 2
  run=""
  for _ in $(seq 1 60); do
    sleep 5
    run=$(runs "[.[].databaseId | tostring | select(. as \$id | \"$before\" | split(\" \") | index(\$id) | not)][0] // empty") || run=""
    if [ -n "$run" ]; then
      echo "CI on $ref: run $run." >&2
      return
    fi
  done
  echo "Could not find the CI run started on $ref ($sha)." >&2
  exit 2
}

if [ "$mode" = --reuse ]; then
  started=false
  # Each round waits for a run; jobs that keep missing a runner end it.
  for round in 1 2 3 4 5; do
    gate && exit 0
    [ "$round" -lt 5 ] || break
    resume && continue
    [ "$started" = false ] || break
    started=true
    start
    follow "$run"
  done
  echo "CI on $ref ($sha) is not green: run $run." >&2
  exit_red
fi

start
echo "$run"
if gh run watch "$run" --exit-status --interval 30 > /dev/null; then
  exit 0
fi
# A failed watch is a red run only if the run itself says so; an API error
# or a run still going is "could not follow it".
conclusion=$(gh run view "$run" --json conclusion --jq .conclusion || true)
case "$conclusion" in
  failure|timed_out|cancelled|action_required|startup_failure) exit 1 ;;
  *) echo "CI run $run: could not follow it to its end (conclusion '$conclusion')." >&2; exit 2 ;;
esac
