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
case ${2:-} in
    --prepare-mail)
        # Stock simulator runtimes don't ship Mail or Gmail. Use a second
        # simulator-only bundle with alert permission and no inbox.
        build=$(mktemp -d)
        trap 'rm -rf "$build"' EXIT
        cp -R Tests/Host "$build/Mail"
        cat > "$build/Mail/KeyboardHost.swift" <<'SWIFT'
#if targetEnvironment(simulator)
import SwiftUI
import UserNotifications
@main struct FixtureMail:App {
    @State private var status = "Waiting for permission"
    var body:some Scene {
        WindowGroup {
            Text(status).task {
                let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert])
                status = granted == true ? "Ready for simulated notifications" : "Notifications unavailable"
            }
        }
    }
}
#endif
SWIFT
        xcodebuild -quiet -project "$build/Mail/KeyboardHost.xcodeproj" -target KeyboardHost \
            -configuration Debug -sdk iphonesimulator ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" \
            CONFIGURATION_BUILD_DIR="$build/Product" OBJROOT="$build/Objects" SYMROOT="$build/Products" \
            PRODUCT_BUNDLE_IDENTIFIER=local.ducking.FixtureMail PRODUCT_NAME=FixtureMail build
        xcrun simctl install "$id" "$build/Product/FixtureMail.app"
        xcrun simctl launch "$id" local.ducking.FixtureMail
        echo "Allow the test alerts and add FixtureMail alongside Messages in your simulator automation."
        exit 0 ;;
    --with-mail)
        xcrun simctl get_app_container "$id" local.ducking.FixtureMail app >/dev/null
        export TEST_RUNNER_DUCKING_MAIL_FIXTURE=1 ;;
    "") export TEST_RUNNER_DUCKING_MAIL_FIXTURE=0 ;;
    *) echo "Usage: $0 UDID [--prepare-mail | --with-mail]" >&2; exit 1 ;;
esac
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
if [[ "$TEST_RUNNER_DUCKING_MAIL_FIXTURE" == 1 ]]; then
    deliver MAIL local.ducking.FixtureMail 'Your login code is 018568. This code will expire in 10 minutes.'
fi
wait "$runner"
tail -12 "$log"
grep -q "testNotificationTrigger.* passed" "$log"
