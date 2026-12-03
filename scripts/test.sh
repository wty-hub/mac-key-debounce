#!/bin/bash
set -euo pipefail

repo_dir="$(cd -- "$(dirname -- "$0")/.." && pwd)"
test_root="${1:-${TMPDIR:-/tmp}}"
mkdir -p "$test_root"
test_dir="$(mktemp -d "$test_root/key-debounce-tests.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT

xcrun swiftc -swift-version 5 -warnings-as-errors "$repo_dir/Sources/Model.swift" \
    "$repo_dir/Sources/InputAuthorization.swift" "$repo_dir/Tests/main.swift" -o "$test_dir/KeyDebounceTests"
"$test_dir/KeyDebounceTests"
