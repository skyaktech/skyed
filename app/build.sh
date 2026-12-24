#!/bin/bash
# Builds .build/Skyed.app, signed for this Mac only.
set -eu
cd "$(dirname "$0")"

# Fails instead of silently updating if a dependency no longer matches Package.resolved.
swift build -c release --product Skyed --only-use-versions-from-resolved-file
products=$(swift build -c release --show-bin-path)
app=.build/Skyed.app

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
cp "$products/Skyed" "$app/Contents/MacOS/"
strip -x "$app/Contents/MacOS/Skyed"
codesign --force --sign - "$app"
echo "$PWD/$app"
