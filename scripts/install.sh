#!/bin/sh
# Installs the latest mStat release into /Applications.
#   curl -fsSL https://raw.githubusercontent.com/sacharoussigne/mStat-menu/main/scripts/install.sh | sh
# Files downloaded with curl are not quarantined, so macOS opens the app without the
# "unidentified developer" prompt that a browser download would get.
set -eu

repo="sacharoussigne/mStat-menu"
dest="${MSTAT_INSTALL_DIR:-/Applications}"

[ "$(uname -s)" = "Darwin" ] || { echo "mStat runs on macOS only." >&2; exit 1; }
[ "$(uname -m)" = "arm64" ] || { echo "mStat needs an Apple Silicon Mac (M1 or later)." >&2; exit 1; }
major="$(sw_vers -productVersion | cut -d. -f1)"
[ "$major" -ge 14 ] || { echo "mStat needs macOS 14 Sonoma or later." >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "Looking for the latest release…"
curl -fsSL "https://github.com/$repo/releases/latest/download/latest.json" -o "$tmp/latest.json"
url="$(sed -n 's/.*"url" *: *"\([^"]*\)".*/\1/p' "$tmp/latest.json")"
sha="$(sed -n 's/.*"sha256" *: *"\([^"]*\)".*/\1/p' "$tmp/latest.json")"
version="$(sed -n 's/.*"version" *: *"\([^"]*\)".*/\1/p' "$tmp/latest.json")"
[ -n "$url" ] && [ -n "$sha" ] || { echo "Could not read the release description." >&2; exit 1; }

echo "Downloading mStat ${version}…"
curl -fsSL "$url" -o "$tmp/mStat.zip"
echo "$sha  $tmp/mStat.zip" | shasum -a 256 -c - >/dev/null || { echo "Checksum mismatch, aborting." >&2; exit 1; }

ditto -x -k "$tmp/mStat.zip" "$tmp"
if pgrep -x mStat >/dev/null; then
  echo "Quitting the running mStat…"
  pkill -x mStat || true
  sleep 1
fi
if [ -w "$dest" ]; then
  rm -rf "$dest/mStat.app"
  mv "$tmp/mStat.app" "$dest/mStat.app"
else
  echo "Administrator password needed to write to $dest:"
  sudo rm -rf "$dest/mStat.app"
  sudo mv "$tmp/mStat.app" "$dest/mStat.app"
fi

open "$dest/mStat.app"
echo "mStat ${version} installed in ${dest}. Look for it in the menu bar."
