#!/bin/bash
set -eu
export MACOSX_DEPLOYMENT_TARGET=26.0
cd "$(dirname "$0")"
dest="${1:-Ducking Preview.app}/Contents"
mkdir -p "$dest/MacOS" "$dest/Resources"
cp Engine/model.tsv Engine/detail.bin Engine/*.txt "$dest/Resources/"
cat > "$dest/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Ducking Preview</string>
<key>CFBundleExecutable</key><string>DuckingPreview</string>
<key>CFBundleIdentifier</key><string>local.ducking.preview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>NSMicrophoneUsageDescription</key><string>Dictate a message using Apple Speech on this Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Transcribe your dictation on this Mac.</string>
</dict></plist>
PLIST
swiftc -O App/Dictation.swift Engine/*.swift Shared/*.swift Preview/*.swift -o "$dest/MacOS/DuckingPreview"
codesign --force --sign - "$(dirname "$dest")"
