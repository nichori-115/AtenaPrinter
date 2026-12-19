#!/bin/bash
# Run without XCTest. Supply a new output filename to keep the sample PDF.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export MACOSX_DEPLOYMENT_TARGET=14.0
swiftc -parse-as-library Sources/AtenaPrinter/{Models,Recipient,Vertical,PostcardView,Printing}.swift \
    Checks/PostcardChecks.swift -o "$tmp/check"
"$tmp/check" "$@"
