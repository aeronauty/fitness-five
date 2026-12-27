#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -parse-as-library ios/Fitness/Figure.swift ios/Fitness/Library.swift \
    ios/Fitness/Training.swift ios/Fitness/Loop.swift ios/Fitness/CheckIns.swift \
    scripts/WebExport.swift -o "$tmp/export"
"$tmp/export" "$@"
