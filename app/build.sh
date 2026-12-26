#!/bin/bash
# Builds .build/Skyed.app. Its signature shows that nothing is damaged, but not who made it, unless SIGN_AS
# names a certificate.
# For a release: build.sh 1.2.3 .build/download. Then it has that version, and is in that folder.
set -eu
cd "$(dirname "$0")"

# Fails instead of silently updating if a dependency no longer matches Package.resolved.
for product in Skyed skyed-cli; do
  swift build -c release --product "$product" --only-use-versions-from-resolved-file
done
products=$(swift build -c release --show-bin-path)
app=${2:-.build}/Skyed.app

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
if [ $# -gt 0 ]; then
  for key in CFBundleShortVersionString CFBundleVersion; do
    plutil -replace "$key" -string "$1" "$app/Contents/Info.plist"
  done
fi
cp "$products/Skyed" "$app/Contents/MacOS/"
cp "$products/skyed-cli" "$app/Contents/Helpers/skyed"
cp ../LICENSE ../THIRD-PARTY-LICENSES.txt "$app/Contents/Resources/"
# The Info.plist names the icon already, but actool insists on writing its own lines for that.
# It also needs full paths, because it doesn't look in the current folder.
xcrun actool "$PWD/Skyed.icon" --compile "$PWD/$app/Contents/Resources" --app-icon Skyed --platform macosx \
  --minimum-deployment-target 27.0 --output-partial-info-plist "$PWD/.build/icon.plist" \
  --output-format human-readable-text --errors --warnings
strip -x "$app/Contents/MacOS/Skyed" "$app/Contents/Helpers/skyed"
signing=(--force --sign "${SIGN_AS:--}")
# Apple only accepts programs with the hardened runtime. `make app` does without, because that also keeps
# bench from loading its driver.
if [ $# -gt 0 ]; then signing+=(--options runtime); fi
if [ -n "${SIGN_AS:-}" ]; then signing+=(--timestamp); fi
codesign "${signing[@]}" "$app/Contents/Helpers/skyed"
codesign "${signing[@]}" "$app"
echo "$PWD/$app"
