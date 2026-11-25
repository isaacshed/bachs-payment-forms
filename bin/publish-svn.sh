#!/usr/bin/env bash
# Publish the committed plugin to the WordPress.org plugin directory (SVN).
#
# Usage: bin/publish-svn.sh [svn-username]     (default username: bachs)
#
# Builds the release zip from HEAD (bin/build-zip.sh), checks out the SVN repository into a
# temporary folder, mirrors the zip into trunk/, copies .wordpress-org/ into assets/, creates
# tags/<version>, shows what will change, and commits only after you type "yes".
# SVN asks for your password itself (use your WordPress.org SVN password from your profile).
#
# Needs: git, unzip, rsync and subversion (macOS: brew install subversion;
# Ubuntu/Debian: sudo apt install subversion; Windows: run from WSL).
set -euo pipefail

SLUG="bachs-payment-forms"
SVN_URL="https://plugins.svn.wordpress.org/$SLUG"
SVN_USER="${1:-bachs}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

for tool in svn git unzip rsync; do
	command -v "$tool" >/dev/null || { echo "Please install $tool first." >&2; exit 1; }
done

if [[ -n "$(git status --porcelain)" ]]; then
	echo "You have uncommitted changes. Commit or stash them first; only committed code is published." >&2
	exit 1
fi

BUILD_OUTPUT="$(bin/build-zip.sh)"
ZIP="$(printf '%s\n' "$BUILD_OUTPUT" | sed -n 1p)"
VERSION="$(sed -n 's/^Stable tag:[[:space:]]*//p' readme.txt | tr -d '\r')"
echo "Publishing $SLUG $VERSION from $ZIP"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

svn checkout --depth immediates "$SVN_URL" "$WORK/svn" >/dev/null
svn update --set-depth infinity "$WORK/svn/trunk" "$WORK/svn/assets" >/dev/null
svn update --set-depth immediates "$WORK/svn/tags" >/dev/null

if [[ -d "$WORK/svn/tags/$VERSION" ]]; then
	echo "tags/$VERSION already exists in SVN. Bump the version (header, constant and Stable tag) before publishing again." >&2
	exit 1
fi

unzip -q "$ZIP" -d "$WORK/unzipped"
rsync -a --delete --exclude=.svn "$WORK/unzipped/$SLUG/" "$WORK/svn/trunk/"
mkdir -p "$WORK/svn/assets"
rsync -a --delete --exclude=.svn "$ROOT/.wordpress-org/" "$WORK/svn/assets/"

cd "$WORK/svn"
svn status | awk '/^\?/ {print $2}' | while read -r f; do svn add --parents "$f" >/dev/null; done
svn status | awk '/^!/ {print $2}' | while read -r f; do svn delete "$f" >/dev/null; done
svn copy trunk "tags/$VERSION" >/dev/null

# Correct image types, so WordPress.org serves the assets properly.
find assets -name '*.png' -exec svn propset svn:mime-type image/png {} + >/dev/null 2>&1 || true

echo
svn status
echo
read -r -p "Commit these changes to WordPress.org as $SVN_USER? Type yes to continue: " answer
if [[ "$answer" != "yes" ]]; then
	echo "Nothing was committed."
	exit 0
fi

svn commit --username "$SVN_USER" -m "Release $VERSION"
echo
echo "Done. The plugin page updates within a few minutes: https://wordpress.org/plugins/$SLUG/"
