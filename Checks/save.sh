#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export MACOSX_DEPLOYMENT_TARGET=14.0
swiftc -parse-as-library Sources/AtenaPrinter/{Models,Recipient}.swift Checks/SaveChecks.swift -o "$temp/check"
"$temp/check" "$temp/data.json"
