#!/bin/zsh
# FreeCoffee guided install (free-signing path: ad-hoc signed, not notarized).
#
# What this does, in order: checks the release checksum, mounts the DMG, verifies
# the app bundle is the build this script pins, copies only FreeCoffee.app to
# /Applications, then removes the quarantine flag from that one app so macOS
# stops blocking it. Nothing else on the Mac is touched.
#
# Why it asks you to type a phrase: this build has no Apple Developer
# certificate, so macOS blocks it on first open. Removing the quarantine flag
# skips that warning for this app only. That is a real decision, so it is
# spelled out before anything downloads.
set -euo pipefail

VERSION='1.2.4'
DMG_SHA256='c85a07b444603a4a7851c1d0b0b6f94de28548c7037be4b8a77e89cf7fb820b7'
DMG_BYTES='476817'
DMG_URL="https://github.com/ayodhyamohanthy/freecoffee-dist/releases/download/v${VERSION}/FreeCoffee.dmg"
BUNDLE_ID='com.freecoffee.demo.menubar'
APP='/Applications/FreeCoffee.app'

WORK="$(mktemp -d "${TMPDIR:-/tmp}/freecoffee-install.XXXXXX")"
MOUNT="$WORK/mount"
cleanup() { hdiutil detach "$MOUNT" -quiet 2>/dev/null || true; rm -rf "$WORK"; }
trap cleanup EXIT INT TERM

cat <<'NOTICE'
FreeCoffee advanced pilot install

This build is ad-hoc signed and not Apple-notarized. This script verifies the
pinned release checksum and app bundle, copies only FreeCoffee.app to
/Applications, then removes com.apple.quarantine from that app only. That
bypasses Apple's normal first-open warning for this copy of FreeCoffee.

Type exactly: I understand
NOTICE
read 'reply?> '
[[ "$reply" == 'I understand' ]] || { print 'Stopped. Nothing installed.'; exit 1; }

command -v curl >/dev/null && command -v hdiutil >/dev/null && command -v codesign >/dev/null \
  || { print -u2 'Required macOS tools are missing.'; exit 1; }

print "Downloading FreeCoffee ${VERSION}…"
curl --fail --location --proto '=https' --tlsv1.2 --output "$WORK/FreeCoffee.dmg" "$DMG_URL"

bytes="$(wc -c < "$WORK/FreeCoffee.dmg" | tr -d ' ')"
[[ "$bytes" == "$DMG_BYTES" ]] || { print -u2 "Unexpected download size: $bytes bytes (expected $DMG_BYTES). Re-download."; exit 1; }

actual="$(shasum -a 256 "$WORK/FreeCoffee.dmg" | awk '{print $1}')"
[[ "$actual" == "$DMG_SHA256" ]] || { print -u2 "Checksum mismatch. Expected $DMG_SHA256, got $actual"; exit 1; }
print "Checksum verified."

mkdir "$MOUNT"
hdiutil attach "$WORK/FreeCoffee.dmg" -nobrowse -readonly -mountpoint "$MOUNT" -quiet
SOURCE="$MOUNT/FreeCoffee.app"
[[ -d "$SOURCE" ]] || { print -u2 'FreeCoffee.app is missing from the DMG.'; exit 1; }

codesign --verify --deep --strict --verbose=2 "$SOURCE" 2>/dev/null || { print -u2 'The app bundle signature does not verify.'; exit 1; }
identity="$(codesign -dv --verbose=4 "$SOURCE" 2>&1 | sed -n 's/^Signature=//p')"
[[ "$identity" == 'adhoc' ]] || { print -u2 "Unexpected signature: $identity"; exit 1; }

version="$(defaults read "$SOURCE/Contents/Info" CFBundleShortVersionString)"
bundle_id="$(defaults read "$SOURCE/Contents/Info" CFBundleIdentifier)"
[[ "$version" == "$VERSION" && "$bundle_id" == "$BUNDLE_ID" ]] || { print -u2 "Unexpected app identity/version: $bundle_id $version"; exit 1; }

# The executable name comes from the bundle, never hardcoded: this build ships
# Contents/MacOS/FreeCoffeeMenuBar, and a wrong path here aborts every install.
EXEC_NAME="$(defaults read "$SOURCE/Contents/Info" CFBundleExecutable)"
EXEC_PATH="$SOURCE/Contents/MacOS/$EXEC_NAME"
[[ -x "$EXEC_PATH" ]] || { print -u2 "Missing executable: Contents/MacOS/$EXEC_NAME"; exit 1; }
archs="$(lipo -archs "$EXEC_PATH")"
[[ " $archs " == *' arm64 '* && " $archs " == *' x86_64 '* ]] || { print -u2 "Unexpected architectures: $archs"; exit 1; }

[[ ! -e "$APP" ]] || { print -u2 "$APP already exists. Remove it first so this script never overwrites an installed copy."; exit 1; }
ditto "$SOURCE" "$APP"
hdiutil detach "$MOUNT" -quiet 2>/dev/null || true

xattr -dr com.apple.quarantine "$APP"
print "Installed $APP (v${VERSION}, $archs). Opening…"
open "$APP"
print "FreeCoffee is running in the status area. Earnings in this build are simulated."
