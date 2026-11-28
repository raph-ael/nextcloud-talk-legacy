#!/bin/bash
# Checks a signed, notarized macOS release the way a user's Mac will: signature and ticket of the
# disk image, Gatekeeper's verdict on the image and on the app inside, the signature of every
# program and library in the app, and that the updater's zip holds that same app under the
# checksum the feed file names. Runs on macOS (bash 3.2); scripts/release-mac.sh sends it to the
# build host on stdin and uploads nothing if it fails. (Hence main: bash has read the whole
# script before a command could take the rest of it for its own input.)
#
#   scripts/mac-verify.sh dist/Wolkenfunk-X.Y.Z-universal.dmg dist/Wolkenfunk-X.Y.Z-universal-mac.zip dist/latest-mac.yml
#   ... https://pkg.wolkenfunk.org/mac      also: the app asks exactly this address for updates
set -euo pipefail

main() {
  DMG="${1:?usage: mac-verify.sh FILE.dmg FILE.zip latest-mac.yml}"
  ZIP="${2:?usage: mac-verify.sh FILE.dmg FILE.zip latest-mac.yml}"
  FEED="${3:?usage: mac-verify.sh FILE.dmg FILE.zip latest-mac.yml [FEED-URL]}"
  EXPECTED_FEED="${4:-}"
  APP_NAME=Wolkenfunk.app
  ARCHS="x86_64 arm64"

  fail() { echo "mac-verify: $*" >&2; exit 1; }

  # No `producer | grep -q` below: grep leaves at the first match, the producer dies of the closed
  # pipe, and with pipefail a check that found what it looked for would count as failed.

  # What `codesign -dvvv` says about a signature: the field NAME=value of FILE.
  field() {
    local info
    info=$(codesign -dvvv "$2" 2>&1) || true
    sed -n "s/^$1=//p" <<<"$info"
  }

  # Gatekeeper accepts FILE as notarized software of an identified developer.
  gatekeeper() {
    local out
    out=$(spctl -a -vv "$@" 2>&1) || { echo "$out" >&2; fail "Gatekeeper refuses ${*: -1}"; }
    echo "$out"
    grep -q '^source=Notarized Developer ID$' <<<"$out" || fail "${*: -1}: not notarized Developer ID software"
  }

  WORK=$(mktemp -d)
  MOUNT="$WORK/image"
  mkdir "$MOUNT"
  trap 'hdiutil detach -quiet "$MOUNT" 2>/dev/null || hdiutil detach -quiet -force "$MOUNT" 2>/dev/null || true; rm -rf "$WORK"' EXIT

  echo "== disk image"
  codesign --verify --strict --verbose=2 "$DMG"
  [ -n "$(field Timestamp "$DMG")" ] || fail "the disk image has no secure timestamp"
  xcrun stapler validate "$DMG"
  gatekeeper -t open --context context:primary-signature "$DMG"

  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MOUNT" "$DMG"
  APP="$MOUNT/$APP_NAME"
  [ -d "$APP" ] || fail "no $APP_NAME in the disk image"

  echo "== app"
  codesign --verify --deep --strict "$APP"
  echo "$APP_NAME: valid on disk, with everything in it"
  TEAM=$(field TeamIdentifier "$APP")
  [ -n "$TEAM" ] && [ "$TEAM" != "not set" ] || fail "the app has no team: ad-hoc signed"
  [ -n "$(field Timestamp "$APP")" ] || fail "the app has no secure timestamp"
  case "$(codesign -dv "$APP" 2>&1)" in *"flags="*"(runtime)"*) ;; *) fail "hardened runtime is off" ;; esac
  entitlements=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null) || fail "cannot read the app's entitlements"
  case "$entitlements" in *disable-library-validation*) fail "the app still asks for disable-library-validation" ;; esac
  # The app carries its own ticket, so it also opens without network once it is out of the image.
  xcrun stapler validate "$APP"
  gatekeeper -t exec "$APP"
  [ -f "$APP/Contents/Resources/app-update.yml" ] || fail "the app has no update feed (app-update.yml)"
  # Sealed into the signed app and never changed again: a build with a test address must not go
  # out. With the expected address as fourth argument, any other one fails here.
  feed_url=$(sed -n 's/^url: //p' "$APP/Contents/Resources/app-update.yml")
  echo "update feed of the app: $feed_url"
  [ -z "$EXPECTED_FEED" ] || [ "$feed_url" = "$EXPECTED_FEED" ] || fail "the app asks $feed_url for updates, not $EXPECTED_FEED"

  # Every Mach-O file in the app (programs, frameworks, helpers, our core talk_node.node): a valid
  # signature of the same team, for both processor types. The arm64 half cannot be started on an
  # Intel build host, so this check is all it gets there.
  echo "== programs and libraries"
  count=0
  while IFS= read -r -d '' f; do
    case "$(file -b "$f")" in *Mach-O*) ;; *) continue ;; esac
    name="${f#"$MOUNT/"}"
    [ "$(lipo -archs "$f")" = "$ARCHS" ] || fail "$name: is $(lipo -archs "$f"), not $ARCHS"
    for arch in $ARCHS; do
      codesign --verify --strict --architecture "$arch" "$f" 2>/dev/null || fail "$name: no valid signature ($arch)"
    done
    [ "$(field TeamIdentifier "$f")" = "$TEAM" ] || fail "$name: signed by another team or ad-hoc"
    count=$((count + 1))
  done < <(find "$APP" -type f -print0)
  [ "$count" -gt 0 ] || fail "no Mach-O file found in the app"
  [ -f "$APP/Contents/Resources/native/talk_node.node" ] || fail "the core is missing in the app"
  echo "$count programs and libraries in the app: all signed by the app's team, $ARCHS"

  # The zip the updater fetches, unpacked the way the updater does it (ditto): the same signed app
  # as in the disk image, intact and with its ticket. And the feed file names this very zip.
  echo "== update"
  ditto -x -k "$ZIP" "$WORK/zip"
  UPDATE="$WORK/zip/$APP_NAME"
  [ -d "$UPDATE" ] || fail "no $APP_NAME in the zip"
  codesign --verify --deep --strict "$UPDATE"
  xcrun stapler validate "$UPDATE"
  [ "$(field CDHash "$UPDATE")" = "$(field CDHash "$APP")" ] || fail "the app in the zip is not the app in the disk image"
  version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
  sum=$(openssl dgst -sha512 -binary "$ZIP" | base64 | tr -d '\n')
  grep -qx "version: $version" "$FEED" || fail "$FEED is not for version $version"
  grep -qx "path: $(basename "$ZIP")" "$FEED" || fail "$FEED does not name $(basename "$ZIP")"
  grep -qx "sha512: $sum" "$FEED" || fail "$FEED has another checksum than $(basename "$ZIP")"
  echo "$(basename "$ZIP"): the app of the disk image, version $version, checksum as in $(basename "$FEED")"
}

main "$@" </dev/null
