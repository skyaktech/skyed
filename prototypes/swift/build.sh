#!/bin/bash
# Builds .build/SkyedSwift.app, signed for this Mac only.
set -eu
cd "$(dirname "$0")"

# Fails instead of silently updating if a dependency no longer matches Package.resolved.
swift build -c release --only-use-versions-from-resolved-file
products=$(swift build -c release --show-bin-path)
app=.build/SkyedSwift.app

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp "$products/SkyedSwift" "$app/Contents/MacOS/"
strip -x "$app/Contents/MacOS/SkyedSwift"
# The highlighting queries.
cp -R "$products"/TreeSitter{JSON,Rust}_*.bundle "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "$PWD/$app"
