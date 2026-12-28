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
# (DEC-319): see green_across_runs.
# Used by the Integrate dreamail-openpgp workflow for main (the baseline)
# and for its branch, and by `make ui-test-ci` (and so `make release`).
# Needs jq and gh, logged in or with GH_TOKEN; GH_REPO outside a checkout.
#
# Usage: .github/scripts/run-ci.sh [--reuse] REF SHA
# Exit status: 0 CI passed, 1 CI failed, 2 the run could not be started,
# found or followed to its end.
set -euo pipefail

reuse=false
if [ "${1:-}" = "--reuse" ]; then
  reuse=true
  shift
fi
ref=${1:?usage: run-ci.sh [--reuse] REF SHA}
sha=${2:?usage: run-ci.sh [--reuse] REF SHA}

runs() {
  gh run list --workflow ci.yml --event workflow_dispatch --commit "$sha" --limit 50 \
    --json databaseId,status,conclusion --jq "$1"
}

# jq: the macOS jobs among the input's, and whether none is missing.
macos_jobs='def macos_jobs: map(select(.name == "Unit tests & build" or (.name | startswith("UI smoke tests ("))
      or .name == "UI tests with Google Calendar on" or .name == "UI tests with Google Chat on"));
  def complete: length >= 7 and any(.name == "Unit tests & build")
      and any(.name == "UI tests with Google Calendar on") and any(.name == "UI tests with Google Chat on");'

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
  local id jobs all=""
  for id in "$@"; do
    # An unread run could hold the newer failure: no answer, no proof.
    jobs=$(gh api --paginate "repos/{owner}/{repo}/actions/runs/$id/jobs?filter=all&per_page=100" \
      --jq '.jobs[]') || return 1
    all+="$jobs"$'\n'
  done
  jq -ers "$macos_jobs"'
    [.[] | select(.conclusion != "skipped" and (.name | . != "CI result"
                  and . != "Stop the run after a unit failure" and (contains("${{") | not)))]
    | group_by(.name)
    | map({name: .[0].name,
           last: (map(select((.conclusion == "failure" or .conclusion == "cancelled")
                             and .steps == [] and (.runner_id // 0) == 0 | not))
                  | max_by(.completed_at))})
    | if all(.last.conclusion == "success") and (macos_jobs | complete)
      then .[] | "  \(.name): run \(.last.run_id)" else empty end' <<< "$all"
}

if [ "$reuse" = true ]; then
  candidates=$(gh run list --workflow ci.yml --commit "$sha" --limit 50 \
    --json databaseId,event,status,conclusion \
    --jq '.[] | select((.event == "pull_request" or .event == "push" or .event == "workflow_dispatch")
                       and .status == "completed" and .conclusion == "success") | .databaseId')
  for id in $candidates; do
    if full_run "$id"; then
      echo "A CI run with the UI shards already passed on $ref ($sha): run $id." >&2
      echo "$id"
      exit 0
    fi
    # A push run on main skipped by proof: its passed "Tree proved by run N"
    # job. Only a push run: a pull request run's workflow is the branch's own.
    proof=$(gh run view "$id" --json event,jobs --jq '[select(.event == "push") | .jobs[]
          | select(.conclusion == "success") | .name
          | capture("^Tree proved by run (?<run>[0-9]+)$").run][0] // empty')
    if [ -n "$proof" ] && [ "$(gh run view "$proof" --json event,status,conclusion \
          --jq '.event == "pull_request" and .status == "completed" and .conclusion == "success"')" = true ] \
        && full_run "$proof"; then
      echo "CI passed on $ref ($sha): run $id, whose tree pull request run $proof proved with the UI shards." >&2
      echo "$id"
      exit 0
    fi
  done
  own=$(gh run list --workflow ci.yml --commit "$sha" --limit 200 --json databaseId,event \
    --jq '.[] | select(.event == "push" or .event == "workflow_dispatch") | .databaseId')
  # shellcheck disable=SC2086  # ids, one word each
  if [ -n "$own" ] && proved=$(green_across_runs $own); then
    echo "CI passed on $ref ($sha) over several runs, each job's newest result:" >&2
    echo "$proved" >&2
    echo "$own" | head -n 1
    exit 0
  fi
fi

# The dispatch returns no run id: the new run is the one that was not there
# before (no clock comparison).
before=$(runs '[.[].databaseId] | map(tostring) | join(" ")')
gh workflow run ci.yml --ref "$ref" >&2 || exit 2
run=""
for _ in $(seq 1 60); do
  sleep 5
  run=$(runs "[.[].databaseId | tostring | select(. as \$id | \"$before\" | split(\" \") | index(\$id) | not)][0] // empty")
  if [ -n "$run" ]; then
    break
  fi
done
if [ -z "$run" ]; then
  echo "Could not find the CI run started on $ref ($sha)." >&2
  exit 2
fi

echo "CI on $ref: run $run." >&2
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
