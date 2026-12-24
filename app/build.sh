#!/bin/bash
# Builds .build/Skyed.app, signed for this Mac only.
set -eu
cd "$(dirname "$0")"

# Fails instead of silently updating if a dependency no longer matches Package.resolved.
for product in Skyed skyed-cli; do
  swift build -c release --product "$product" --only-use-versions-from-resolved-file
done
products=$(swift build -c release --show-bin-path)
app=.build/Skyed.app

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers"
cp Info.plist "$app/Contents/"
cp "$products/Skyed" "$app/Contents/MacOS/"
cp "$products/skyed-cli" "$app/Contents/Helpers/skyed"
strip -x "$app/Contents/MacOS/Skyed" "$app/Contents/Helpers/skyed"
codesign --force --sign - "$app/Contents/Helpers/skyed"
codesign --force --sign - "$app"
echo "$PWD/$app"
