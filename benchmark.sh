#!/bin/bash
set -eu
export MACOSX_DEPLOYMENT_TARGET=26.0
cd "$(dirname "$0")"
root=$PWD
temp=$(mktemp -d)
trap 'rm -f "$temp/benchmark"; rmdir "$temp"' EXIT
cd "${1:-.}"
swiftc -O Engine/*.swift Shared/Typing.swift "$root"/Benchmarks/*.swift -o "$temp/benchmark"
"$temp/benchmark"
