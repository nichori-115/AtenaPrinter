#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
swiftc -parse-as-library Sources/AtenaPrinter/{Models,Recipient,CSV}.swift \
    Checks/AddressBook.swift -o "$temp/check"
"$temp/check"
