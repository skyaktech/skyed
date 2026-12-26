#!/bin/bash
# Builds the download of a version, such as 1.2.3: app/.build/Skyed-1.2.3.zip.
# With SIGN_AS, the name of a certificate, it also signs the app and lets Apple check ("notarize") it. That
# needs a key for App Store Connect: its file in NOTARY_KEY, and NOTARY_KEY_ID and NOTARY_ISSUER.
set -eu
version=${1:-}
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "The version has to be three numbers, such as 1.2.3, and not \"$version\"." >&2
  exit 2
fi
if [ -n "${SIGN_AS:-}" ]; then
  for name in NOTARY_KEY NOTARY_KEY_ID NOTARY_ISSUER; do
    [ -n "${!name:-}" ] || { echo "Apple can't check the app without $name." >&2; exit 2; }
  done
fi
cd "$(dirname "$0")/../app"

# Not where `make app` puts its app, so that this doesn't replace it.
./build.sh "$version" .build/download
app=.build/download/Skyed.app
zip=.build/Skyed-$version.zip
# Without extended attributes, because some tools unpack those as extra files. The app doesn't need any.
pack() {
  rm -f "$zip"
  ditto -c -k --norsrc --noextattr --noqtn --noacl --keepParent "$app" "$zip"
}
pack

if [ -n "${SIGN_AS:-}" ]; then
  key=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
  result=.build/notarization.plist
  xcrun notarytool submit "$zip" "${key[@]}" --wait --timeout 30m --output-format plist >"$result" || true
  if [ "$(plutil -extract status raw "$result")" != Accepted ]; then
    cat "$result" >&2
    xcrun notarytool log "$(plutil -extract id raw "$result")" "${key[@]}" >&2
    exit 1
  fi
  # Puts Apple's answer into the app, so that it also opens without a network. The zip needs that app.
  xcrun stapler staple "$app"
  pack
else
  echo "This download isn't signed, so macOS blocks it on other Macs." >&2
fi
echo "$PWD/$zip"
