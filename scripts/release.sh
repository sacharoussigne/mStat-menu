#!/usr/bin/env bash
# Maintainers only. Publishes a new mStat version that installed apps offer as an update:
#   1. bumps VERSION (patch by default; `minor`, `major` or an explicit x.y.z),
#   2. runs the tests and builds the app, checks no local path is left in it,
#   3. zips and signs it (Ed25519, ~/.mstat-release/updater.key), writes latest.json,
#   4. commits the version bump, tags it, pushes, and creates the GitHub release.
# Notes shown in the app ("What's new"): RELEASE_NOTES=<markdown file>, else the commit subjects
# since the last tag, grouped by type (scripts/release-notes.py).
# DRY_RUN=1 stops before committing and publishing (artifacts stay in build/release/).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
repo="sacharoussigne/mStat-menu"
key="$HOME/.mstat-release/updater.key"

[[ -f "$key" ]] || { echo "missing $key (swift scripts/release-keys.swift keygen $key)" >&2; exit 1; }
[[ -n "${DRY_RUN:-}" ]] || command -v gh >/dev/null || { echo "gh (GitHub CLI) is required" >&2; exit 1; }
notes_file="${RELEASE_NOTES:-}"
[[ -z "$notes_file" || -s "$notes_file" ]] || { echo "RELEASE_NOTES: $notes_file is missing or empty" >&2; exit 1; }
if [[ -z "${DRY_RUN:-}" && -n "$(git status --porcelain)" ]]; then
  echo "uncommitted changes: commit them first, a release is built from a commit" >&2
  exit 1
fi

# The key must match the public key built into the app, or no installed app will accept the update.
embedded="$(sed -n 's/.*releasePublicKey = "\(.*\)".*/\1/p' Sources/MStatCore/UpdateVerifier.swift)"
[[ "$(swift scripts/release-keys.swift pubkey "$key")" == "$embedded" ]] \
  || { echo "updater.key does not match UpdateVerifier.releasePublicKey" >&2; exit 1; }

current="$(tr -d '[:space:]' < VERSION)"
IFS=. read -r major minor patch <<< "$current"
case "${1:-patch}" in
  major) next="$((major + 1)).0.0" ;;
  minor) next="$major.$((minor + 1)).0" ;;
  patch) next="$major.$minor.$((patch + 1))" ;;
  *) [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "bad version: $1" >&2; exit 1; }; next="$1" ;;
esac
echo "release $current -> $next"
echo "$next" > VERSION
restore() { echo "$current" > VERSION; }

scripts/test.sh >/dev/null || { restore; echo "tests failed" >&2; exit 1; }
scripts/bundle.sh
if grep -a -q -r "$HOME" build/mStat.app/Contents/MacOS build/mStat.app/Contents/Library; then
  restore
  echo "the binary contains $HOME" >&2
  exit 1
fi

out="build/release"
rm -rf "$out"
mkdir -p "$out"
zip="mStat-$next.zip"
ditto -c -k --keepParent build/mStat.app "$out/$zip"
signature="$(swift scripts/release-keys.swift sign "$key" "$out/$zip")"
sha="$(shasum -a 256 "$out/$zip" | cut -d' ' -f1)"

if [[ -n "$notes_file" ]]; then
  notes="$(cat "$notes_file")"
else
  # Commit subjects since the last tag, grouped for the in-app "What's new" window:
  # feat → Nouveautés, fix → Corrections, perf → Performances; other types are left out.
  last_tag="$(git describe --tags --abbrev=0 2>/dev/null || true)"
  notes="$(git log --format='%s' ${last_tag:+"$last_tag"..HEAD} | python3 "$root/scripts/release-notes.py")"
  [[ -n "$notes" ]] || notes="Améliorations internes."
fi

NOTES="$notes" VERSION_="$next" URL="https://github.com/$repo/releases/download/v$next/$zip" \
SHA="$sha" SIG="$signature" python3 - > "$out/latest.json" <<'PY'
import json, os
print(json.dumps({
    "version": os.environ["VERSION_"],
    "notes": os.environ["NOTES"],
    "url": os.environ["URL"],
    "sha256": os.environ["SHA"],
    "signature": os.environ["SIG"],
    "minimumSystemVersion": "14.0",
}, indent=2, ensure_ascii=False))
PY

if [[ -n "${DRY_RUN:-}" ]]; then
  restore
  echo "dry run: artifacts in $out, nothing committed or published"
  exit 0
fi

git add VERSION
git commit -m "chore: release $next"
git tag "v$next"
git push
git push origin "v$next"
gh release create "v$next" "$out/$zip" "$out/latest.json" --repo "$repo" --title "mStat $next" --notes "$notes"
echo "published https://github.com/$repo/releases/tag/v$next"
