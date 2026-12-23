#!/bin/bash
set -eu
cd "$(dirname "$0")"
temp=$(mktemp -d)
trap 'rm -f "$temp/check" "$temp/audio"; rmdir "$temp"' EXIT
swiftc -O Engine/Predictor.swift Shared/Typing.swift Shared/Transfer.swift Tests/main.swift -o "$temp/check"
"$temp/check"
export MACOSX_DEPLOYMENT_TARGET=26.0
swiftc App/Dictation.swift Tests/Audio.swift -o "$temp/audio"
"$temp/audio"
