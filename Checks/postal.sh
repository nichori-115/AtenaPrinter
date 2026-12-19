#!/bin/bash
# Run offline by default. Pass --live to also fetch Japan Post's public archive.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
source=Sources/AtenaPrinter/ZipLookup.swift
if [[ $(uname) == Linux ]]; then
    # Compile the real cache and field model without the SwiftUI views.
    awk '/^import SwiftUI/ { print "import FoundationNetworking"; next }
         /^struct ZipAddressFields:/ { skip = 1 }
         /^@MainActor/ { skip = 0 }
         /^struct ZipDataSettingRow:/ { exit }
         !skip' "$source" > "$tmp/ZipLookup.swift"
    source="$tmp/ZipLookup.swift"
else
    export MACOSX_DEPLOYMENT_TARGET=14.0
fi
swiftc -O -parse-as-library "$source" Checks/PostalChecks.swift -o "$tmp/check"
"$tmp/check" "$tmp" "$@"
