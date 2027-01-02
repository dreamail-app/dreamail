#!/bin/bash
# Steps of the mail client comparison that .github/workflows/inbox-latency.yml
# runs before compare.py. Throwaway CI runners only.
#   prepare.sh tools WORK     compiles the measuring tools
#   prepare.sh display WORK   a display that holds a 1320 x 1120 window
#   prepare.sh mailbox WORK   Flectar's test mailbox, from its own repository
#   prepare.sh build WORK     DreaMail, Release, with every switch the release has, on that mailbox
#   prepare.sh server WORK    an IMAP server and an SMTP sink on localhost, their certificate trusted
set -euo pipefail
if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
    echo "Use the Inbox latency workflow: this changes the machine it runs on." >&2
    exit 1
fi
# The commit of DreaMail to measure; v0.14.6 if none is given.
ref=${DREAMAIL_REF:-fd01fa80f0c66524d9bd63d44fd5a22200a8853b}
[[ "$ref" =~ ^[0-9a-f]{40}$ ]] || { echo "::error::DREAMAIL_REF is not a full commit id" >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)
work=$2
mkdir -p "$work/bin" "$work/out"
case "$1" in
tools)
    failed=0
    for tool in ui screen; do
        swiftc -O -swift-version 5 -parse-as-library -suppress-warnings -o "$work/bin/$tool" "$here/$tool.swift" || failed=1
    done
    [[ $failed == 0 ]]
    ;;
display)
    "$work/bin/ui" info
    # High enough for the twelfth row of every mail list: see PLAIN in compare.py.
    "$work/bin/ui" mode 1600 1200 || { "$work/bin/ui" mode 1440 900; touch "$work/low-display"; }
    # Nothing but the app may move on the screen.
    defaults write com.apple.dock autohide -bool true
    killall Dock || true
    # An app that crashes leaves no window behind.
    defaults write com.apple.CrashReporter DialogType none
    sudo mdutil -a -i off > /dev/null || true
    sleep 3
    "$work/bin/ui" info
    sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize
    sw_vers
    system_profiler SPDisplaysDataType
    csrutil status || true
    screencapture -x "$work/out/desktop-screencapture.png" || true
    perl -e 'alarm 30; exec @ARGV' "$work/bin/screen" shot "$work/out/desktop.png" || echo "::warning::ScreenCaptureKit gave no picture"
    screencapture -x "$work/out/desktop-after.png" || true
    ls -l "$work/out"
    ;;
mailbox)
    [[ -f "$work/mail.json" ]] && exit 0  # kept from an earlier run, with the app that holds the same mail
    commit=6830bd2c94409041706acbaeddb98de706c04a45
    curl --fail --silent --show-error --location --retry 5 --retry-all-errors --max-time 60 --proto '=https' \
        -o "$work/generate-benchmark-mailbox.py" "https://raw.githubusercontent.com/flectar/mail/$commit/scripts/generate-benchmark-mailbox.py"
    echo "680bef6fc9c4f3e914617c6d095f23d5165c3861c3c2f3c5b13f25566e71ff41  $work/generate-benchmark-mailbox.py" | shasum -a 256 -c -
    python3 "$work/generate-benchmark-mailbox.py" "$work/Maildir"
    python3 "$here/mailbox.py" json "$work/Maildir" "$work/mail.json"
    ;;
build)
    [[ -d "$work/DreaMailBench.app" ]] && exit 0
    tree="$work/tree"
    mkdir -p "$tree"
    git fetch --quiet --depth=1 https://github.com/dreamail-app/dreamail.git "$ref"
    test "$(git rev-parse 'FETCH_HEAD^{commit}')" = "$ref"
    git archive FETCH_HEAD | tar -x -C "$tree"
    python3 "$here/mailbox.py" patch "$tree" "$work/mail.json"
    cd "$tree"
    # The flags of `make release`, with an ad-hoc signature.
    xcodegen generate > /dev/null
    xcodebuild build -project DreaMail.xcodeproj -scheme DreaMail -configuration Release \
        -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$work/dd" -quiet \
        CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
        DREAMAIL_APP_ENTITLEMENTS=Sources/DreaMail/DreaMail.entitlements \
        DREAMAIL_AI_FEATURES=YES DREAMAIL_PGP=YES DREAMAIL_CALENDAR=YES DREAMAIL_CHAT=YES
    ditto "$work/dd/Build/Products/Release/DreaMail.app" "$work/DreaMailBench.app"
    echo "$ref" > "$work/dreamail-ref"
    codesign -dv --entitlements - "$work/DreaMailBench.app" 2>&1 | head -40 || true
    rm -rf "$work/dd" "$tree"
    ;;
server)
    sudo PATH="${JAVA_HOME_21_arm64:-/usr}/bin:$PATH" IMAP_PORT=143 IMAPS_PORT=993 bash "$here/greenmail.sh" "$work/Maildir" "$work/mailserver"
    sudo chmod 644 "$work/mailserver/key.pem"
    # shellcheck disable=SC2024  # the log is ours, not root's
    sudo nohup python3 "$here/smtp-sink.py" "$work/mailserver/cert.pem" "$work/mailserver/key.pem" 587 465 > "$work/out/smtp.log" 2>&1 &
    sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "$work/mailserver/cert.pem" \
        || echo "::warning::the test certificate is not trusted"
    sleep 2
    python3 - <<'PY'
import imaplib
box = imaplib.IMAP4("127.0.0.1", 143)
box.login("testuser@bench.test", "bench")
print("IMAP:", {name: box.status(name, "(MESSAGES)")[1] for name in ("INBOX", "Archive", "Sent")})
PY
    curl -sS --max-time 10 "imaps://localhost:993/" --user testuser@bench.test:bench | head -3 || true
    ;;
esac
