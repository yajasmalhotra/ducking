#!/bin/bash
# Run on a Mac signed in to Xcode with App Store distribution access.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${TEAM_ID:?Set TEAM_ID to your Apple Developer team ID}"
: "${BUILD_NUMBER:?Set BUILD_NUMBER to the next unused TestFlight build number}"
[[ "$TEAM_ID" =~ ^[A-Z0-9]{10}$ && "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]] || exit 2
xcrun --sdk iphoneos --show-sdk-version
bash test.sh
dest="$PWD/build/TestFlight-$BUILD_NUMBER"
mkdir -p "$dest"
xcodebuild -project Ducking.xcodeproj -scheme Ducking -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$dest/Ducking.xcarchive" \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM_ID" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" archive
cat > "$dest/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>manageAppVersionAndBuildNumber</key><false/>
<key>testFlightInternalTestingOnly</key><true/>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$dest/Ducking.xcarchive" \
  -exportPath "$dest/export" -exportOptionsPlist "$dest/ExportOptions.plist" -allowProvisioningUpdates
