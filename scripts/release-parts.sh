#!/usr/bin/env bash
# What must pass before `make release` publishes: the CI gate (`make
# ui-test-ci`), next to the local tests (`make test`) and then the Release
# build (`make ship-build`). Each part writes its own log; its last lines are
# printed when it ends. The first failure, or an interruption, stops the
# others and exits non-zero. The CI run itself goes on on GitHub.
#
# Usage: MAKE=make scripts/release-parts.sh   (from the repository root)
set -euo pipefail
# Job control: each lane is its own process group, so stopping one also stops
# the xcodebuild or gh it started.
set -m

logs=build/release-logs
mkdir -p "$logs"

part() {
  local name=$1 began=$SECONDS log="$logs/$1.log"
  echo "$name: started, log in $log"
  if "${MAKE:-make}" --no-print-directory "$name" > "$log" 2>&1 < /dev/null; then
    echo "$name: passed in $((SECONDS - began)) s"
    tail -n 12 "$log" | sed 's/^/    /'
  else
    echo "$name: FAILED after $((SECONDS - began)) s, the end of $log:"
    tail -n 60 "$log" | sed 's/^/    /'
    return 1
  fi
}

lanes=""
stop() {
  local status=$?
  trap - EXIT
  trap '' INT TERM HUP
  stop_lanes
  # Last: with the terminal or a pipe closed, this can end the script. Also
  # after Ctrl-C in a terminal: it reaches only the `sleep` below, in a group
  # of its own, and its status ends the script without the INT trap.
  if [ "$status" -gt 128 ]; then
    echo "Release interrupted: nothing published." >&2
  elif [ "$status" != 0 ]; then
    echo "Release stopped: nothing published." >&2
  fi
}
stop_lanes() {
  local pid
  for pid in $lanes; do kill -TERM -- "-$pid" 2> /dev/null || true; done
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    for pid in $lanes; do
      if kill -0 -- "-$pid" 2> /dev/null; then sleep 1; continue 2; fi
    done
    # 0 in full: in a trap, bash before 5.3 takes a bare `return` as the status
    # from before the trap, and `set -e` would end the script here, unsaid.
    return 0
  done
  for pid in $lanes; do kill -KILL -- "-$pid" 2> /dev/null || true; done
}
trap stop EXIT
trap 'exit 130' INT TERM HUP

part ui-test-ci &
lanes=$!
{ part test && part ship-build; } &
lanes="$lanes $!"

left=$lanes
while [ -n "$left" ]; do
  running=""
  for pid in $left; do
    if kill -0 "$pid" 2> /dev/null; then
      running="$running $pid"
    elif ! wait "$pid"; then
      exit 1
    fi
  done
  left=$running
  [ -z "$left" ] || sleep 1
done
