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
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp "$products/Skyed" "$app/Contents/MacOS/"
cp "$products/skyed-cli" "$app/Contents/Helpers/skyed"
cp ../LICENSE ../THIRD-PARTY-LICENSES.txt "$app/Contents/Resources/"
# The Info.plist names the icon already, but actool insists on writing its own lines for that.
# It also needs full paths, because it doesn't look in the current folder.
xcrun actool "$PWD/Skyed.icon" --compile "$PWD/$app/Contents/Resources" --app-icon Skyed --platform macosx \
  --minimum-deployment-target 27.0 --output-partial-info-plist "$PWD/.build/icon.plist" \
  --output-format human-readable-text --errors --warnings
strip -x "$app/Contents/MacOS/Skyed" "$app/Contents/Helpers/skyed"
codesign --force --sign - "$app/Contents/Helpers/skyed"
codesign --force --sign - "$app"
echo "$PWD/$app"
