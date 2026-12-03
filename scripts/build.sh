#!/bin/bash
set -euo pipefail

repo_dir="$(cd -- "$(dirname -- "$0")/.." && pwd)"
output_dir="${1:-$repo_dir/build}"
mkdir -p "$output_dir"
output_dir="$(cd -- "$output_dir" && pwd)"
staging_dir="$(mktemp -d "$output_dir/.key-debounce.XXXXXX")"
trap 'rm -rf "$staging_dir"' EXIT

app="$staging_dir/KeyDebounce.app"
iconset="$staging_dir/AppIcon.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$iconset"
cp "$repo_dir/Resources/Info.plist" "$app/Contents/Info.plist"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$repo_dir/Resources/AppIcon.png" \
        --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina_size=$((size * 2))
    sips -z "$retina_size" "$retina_size" "$repo_dir/Resources/AppIcon.png" \
        --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns -o "$app/Contents/Resources/AppIcon.icns" "$iconset"
for architecture in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -target "$architecture-apple-macosx14.0" \
        -parse-as-library -warnings-as-errors -O "$repo_dir"/Sources/*.swift -o "$staging_dir/$architecture"
done
xcrun lipo -create "$staging_dir/arm64" "$staging_dir/x86_64" -output "$app/Contents/MacOS/KeyDebounce"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

rm -rf "$output_dir/KeyDebounce.app"
mv "$app" "$output_dir/KeyDebounce.app"
printf '%s\n' "$output_dir/KeyDebounce.app"
