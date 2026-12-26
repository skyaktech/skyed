#!/bin/bash
# Prints the file that tells Homebrew how to install a version, such as 1.2.3. Homebrew calls that a cask.
# usage: make-cask.sh <version> <zip> [another address of the zip, for a trial]
set -eu
version=${1:-}
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "The version has to be three numbers, such as 1.2.3, and not \"$version\"." >&2
  exit 2
fi
sum=$(shasum -a 256 <"$2")
url=${3:-'https://github.com/skyaktech/skyed/releases/download/v#{version}/Skyed-#{version}.zip'}

# Golden Gate is macOS 27. `quit` asks Skyed to quit, so it can still ask about unsaved text.
cat <<END
cask "skyed" do
  version "$version"
  sha256 "${sum%% *}"

  url "$url"
  name "Skyed"
  desc "Small, fast text editor"
  homepage "https://github.com/skyaktech/skyed"

  depends_on arch: :arm64
  depends_on macos: :golden_gate

  app "Skyed.app"
  binary "#{appdir}/Skyed.app/Contents/Helpers/skyed"

  uninstall quit: "tech.skyak.skyed"

  zap trash: "~/Library/Preferences/tech.skyak.skyed.plist"
end
END
