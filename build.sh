#!/bin/bash
# Bumps the version, then builds dist/Tenbar.app (universal: arm64 + x86_64) and dist/Tenbar-<version>.zip.
#   ./build.sh [patch|minor|major]   (default: patch; the build number is always incremented)
set -euo pipefail
cd "$(dirname "$0")"

PLIST="Resources/Info.plist"
plist() { /usr/libexec/PlistBuddy -c "$1" "$PLIST"; }

PART="${1:-patch}"
IFS=. read -r MAJOR MINOR PATCH <<< "$(plist 'Print :CFBundleShortVersionString')"
case "$PART" in
    major) MAJOR=$((MAJOR + 1)); MINOR=0; PATCH=0 ;;
    minor) MINOR=$((MINOR + 1)); PATCH=0 ;;
    patch) PATCH=$((PATCH + 1)) ;;
    *) echo "Fehler: unbekannter Teil '$PART' (patch|minor|major)" >&2; exit 1 ;;
esac

# Restore the previous version if the build fails, so failed builds don't consume version numbers.
BACKUP="$(mktemp)"
cp "$PLIST" "$BACKUP"
trap 'cp "$BACKUP" "$PLIST"; rm -f "$BACKUP"' ERR
plist "Set :CFBundleShortVersionString $MAJOR.$MINOR.$PATCH"
plist "Set :CFBundleVersion $(( $(plist 'Print :CFBundleVersion') + 1 ))"

VERSION="$(plist 'Print :CFBundleShortVersionString')"
DIST="dist"
APP="$DIST/Tenbar.app"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Tenbar"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Tenbar"
cp "$PLIST" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"

ditto -c -k --keepParent "$APP" "$DIST/Tenbar-$VERSION.zip"
trap - ERR
rm -f "$BACKUP"

echo "Version: $VERSION ($(plist 'Print :CFBundleVersion'))"
echo "App:     $APP"
echo "Archiv:  $DIST/Tenbar-$VERSION.zip"
