#!/bin/bash
# Builds the download of a version, such as 1.2.3: app/.build/Skyed-1.2.3.zip.
set -eu
version=${1:-}
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "The version has to be three numbers, such as 1.2.3, and not \"$version\"." >&2
  exit 2
fi
cd "$(dirname "$0")/../app"

# Not where `make app` puts its app, so that this doesn't replace it.
./build.sh "$version" .build/download
zip=.build/Skyed-$version.zip
rm -f "$zip"
# Without extended attributes, because some tools unpack those as extra files. The app doesn't need any.
ditto -c -k --norsrc --noextattr --noqtn --noacl --keepParent .build/download/Skyed.app "$zip"
echo "$PWD/$zip"
