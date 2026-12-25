#!/bin/bash
set -eu
export MACOSX_DEPLOYMENT_TARGET=26.0
cd "$(dirname "$0")"
temp=$(mktemp -d)
trap 'rm -f "$temp/check" "$temp/audio" "$temp/gifs" "$temp/agent"; rmdir "$temp"' EXIT
swiftc -O -j 2 -D DUCKING_TEST_FIXTURES Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Tests/main.swift -o "$temp/check"
"$temp/check"
swiftc App/Dictation.swift Tests/Audio.swift -o "$temp/audio"
"$temp/audio"
swiftc Shared/GIFs.swift Tests/GIFTests.swift -o "$temp/gifs"
"$temp/gifs"
swiftc Shared/Agent.swift Tests/AgentTests.swift -o "$temp/agent"
"$temp/agent"
