#!/bin/bash
set -eu
export MACOSX_DEPLOYMENT_TARGET=26.0
cd "$(dirname "$0")"
root=$PWD
temp=$(mktemp -d)
trap 'rm -f "$temp/benchmark"; rmdir "$temp"' EXIT
cd "${1:-.}"
flags=(-O)
if [[ "${DUCKING_SKIP_NEURAL:-0}" == 1 ]]; then flags+=(-D DUCKING_SKIP_NEURAL); fi
# The other benchmark files have their own entry points or need XCTest.
sources=(Engine/*.swift Shared/Typing.swift)
if [[ -f Shared/Transfer.swift ]]; then sources+=(Shared/Transfer.swift); fi
swiftc "${flags[@]}" -j 2 "${sources[@]}" "$root"/Benchmarks/{Benchmark,ThumbReplay,Words}.swift -o "$temp/benchmark"
"$temp/benchmark"
