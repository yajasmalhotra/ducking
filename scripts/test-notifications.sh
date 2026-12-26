#!/bin/bash
# Companion to testNotificationTrigger on a disposable simulator only.
set -eu
cd "$(dirname "$0")/.."
id=${1:?Pass the UDID of a booted Ducking Codes simulator}
[[ "$id" =~ ^[a-fA-F0-9-]{36}$ ]] || exit 1
if ! xcrun simctl list devices booted | grep -E "^[[:space:]]*Ducking Codes .*\\($id\\)" >/dev/null; then
    echo "Expected a booted simulator named Ducking Codes followed by a suffix" >&2
    exit 1
fi
log=$(mktemp -t ducking-notifications)
echo "Test log: $log"
deliver() {
    local marker=$1 bundle=$2 body=$3
    for ((i=0; i<480; i++)); do
        if grep -q "READY_FOR_$marker" "$log" 2>/dev/null; then
            printf '{"aps":{"alert":{"title":"%s","body":"%s"}}}\n' "$marker" "$body" |
                xcrun simctl push "$id" "$bundle" -
            return
        fi
        if ! kill -0 "$runner" 2>/dev/null; then break; fi
        sleep 0.25
    done
    echo "Missing test marker for $marker" >&2
    exit 1
}
TEST_RUNNER_DUCKING_NOTIFICATION_FIXTURE=1 xcodebuild test \
    -project Tests/Host/KeyboardHost.xcodeproj -scheme KeyboardUITests \
    -destination "platform=iOS Simulator,id=$id" -parallel-testing-enabled NO \
    -only-testing:KeyboardUITests/KeyboardUITests/testNotificationTrigger >"$log" 2>&1 &
runner=$!
deliver PROMOTION com.apple.MobileSMS 'Your promo code is 014562. Do not share it.'
deliver MESSAGES com.apple.MobileSMS 'Your verification code is 024389. Never share it.'
deliver SECOND com.apple.MobileSMS '613527 is your Sample Cloud code. Do not share it.'
wait "$runner"
tail -12 "$log"
grep -q "testNotificationTrigger.* passed" "$log"
