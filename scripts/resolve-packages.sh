#!/bin/sh
# Usage: resolve-packages.sh <packages dir> <xcodebuild arguments>
# Downloads the project's Swift packages, GRDB and DreaMailRPGP's binaries
# included, into <packages dir> before the build or the tests need them. The
# download is tried up to four times, 20 seconds apart: a CI job failed on
# "The request timed out" before any test. Only the download is repeated. The
# pins are project.yml's, and SwiftPM checks each archive's checksum on every
# try, so a wrong archive fails every time. Run it from the project's folder.
set -eu
dir=${1:?packages dir}
shift
stamp="$dir/.resolved"
pins=$(cksum < project.yml)
[ "$(cat "$stamp" 2>/dev/null || true)" = "$pins" ] && exit 0

try=1
until xcodebuild -resolvePackageDependencies -clonedSourcePackagesDirPath "$dir" "$@"; do
	[ "$try" -lt 4 ] || { echo "Swift packages: failed $try times, giving up" >&2; exit 1; }
	echo "Swift packages: try $try failed, trying again in 20 seconds" >&2
	sleep 20
	try=$((try + 1))
done
printf '%s\n' "$pins" > "$stamp"
