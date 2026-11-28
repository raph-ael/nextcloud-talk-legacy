#!/usr/bin/env bash
# Publishes the macOS build on https://pkg.wolkenfunk.org/mac: a universal .dmg (x86_64 + arm64).
# Runs on the Linux release machine and builds on a Mac build host over SSH (scripts/mac-sync.sh).
#
#   scripts/release-mac.sh                    sync, build on the Mac (npm run dist:mac), fetch, upload
#   MAC_SIGN=1 scripts/release-mac.sh         the same with a Developer ID signature, notarized by Apple
#   SKIP_BUILD=1 scripts/release-mac.sh       fetch the .dmg already built on the Mac
#   DRY_RUN=1 ...                             stage locally, upload nothing
#
# Without MAC_SIGN=1 the app is ad-hoc signed (anyone can build it, Gatekeeper asks on first open)
# and never updates itself. With MAC_SIGN=1 (docs/release.md, "macOS signieren"):
#   1. unlock the signing keychain on the Mac and build the app with scripts/mac-sign-config.cjs:
#      signed, hardened runtime, secure timestamp,
#   2. send the app to Apple's notary service from here (scripts/mac-notarize.py) and attach the
#      ticket to it on the Mac (xcrun stapler staple),
#   3. only then pack it on the Mac: the .dmg (signed) for the download, the .zip and
#      latest-mac.yml for the updater. Both hold the app with its ticket,
#   4. notarize the .dmg as well, attach its ticket, fetch everything,
#   5. check it on the Mac (scripts/mac-verify.sh). If a check fails, nothing is uploaded.
# The values come from the environment or from the KEY=value file named in WOLKENFUNK_MAC_SIGN_ENV,
# never from the repository, and reach the Mac on the SSH session's stdin, not in a file:
#   MAC_SIGN_SHA1               SHA-1 fingerprint of the "Developer ID Application" certificate
#   MAC_SIGN_KEYCHAIN           the keychain on the Mac that holds it (on the search list)
#   MAC_SIGN_KEYCHAIN_PASSWORD  its password
#   MAC_UPDATE_URL              optional: another update feed than pkg.wolkenfunk.org/mac (tests, forks)
# The notary service needs an App Store Connect API key: see scripts/mac-notarize.py
# (WOLKENFUNK_ASC_ENV).
#
# Set the version with scripts/set-version.sh first: a version that is already published (with
# other content) is refused. REPLACE_PUBLISHED=1 lifts that for one deliberate run (how the first
# signed build took the place of the ad-hoc one of the same version); the checksum of that
# version changes then.
# MAC_HOST (user@host) comes from the environment or from the .env file (WOLKENFUNK_ENV, default
# .env in the repository root); MAC_DIR is the checkout on the Mac (default repos/wolkenfunk-desktop).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(cd .. && pwd)"

source ../scripts/pkg-env.sh
HOST="$PKG_HOST"
REMOTE="$PKG_REMOTE"
STAGE="${PKG_STAGE:-$HOME/.cache/wolkenfunk/pkg}/mac"
KEEP=3

ENV_FILE="${WOLKENFUNK_ENV:-$ROOT/.env}"
if [ -z "${MAC_HOST:-}" ] && [ -f "$ENV_FILE" ]; then
  MAC_HOST="$(grep -E '^MAC_HOST=' "$ENV_FILE" | cut -d= -f2- || true)"
fi
: "${MAC_HOST:?set MAC_HOST=user@host (environment or .env)}"
export MAC_HOST
export MAC_DIR="${MAC_DIR:-repos/wolkenfunk-desktop}"

VERSION=$(node -p 'require("./package.json").version')
DMG="Wolkenfunk-$VERSION-universal.dmg"
LINK=Wolkenfunk.dmg
# What the updater of the signed app fetches: the feed file and the zip it names.
ZIP="Wolkenfunk-$VERSION-universal-mac.zip"
FEED=latest-mac.yml
APP=dist/mac-universal/Wolkenfunk.app

SIGN="${MAC_SIGN:-0}"
if [ "$SIGN" = 1 ]; then
  # Only the three named values of the file, whatever else it holds.
  for key in MAC_SIGN_SHA1 MAC_SIGN_KEYCHAIN MAC_SIGN_KEYCHAIN_PASSWORD; do
    if [ -z "${!key:-}" ] && [ -n "${WOLKENFUNK_MAC_SIGN_ENV:-}" ]; then
      value="$(grep -E "^$key=" "$WOLKENFUNK_MAC_SIGN_ENV" | tail -n1 | cut -d= -f2- || true)"
      value="${value%[\"\']}"
      value="${value#[\"\']}"
      printf -v "$key" %s "$value"
    fi
    [ -n "${!key:-}" ] || { echo "MAC_SIGN=1: $key is not set (environment or WOLKENFUNK_MAC_SIGN_ENV)" >&2; exit 1; }
  done
fi

# Runs the script on stdin in a login shell on the Mac, with the signing values in front of it.
# The script is one function that is called with /dev/null as its input, so no command in it can
# take the rest of the script for its own input.
on_mac_signing() {
  {
    printf 'export MAC_SIGN_SHA1=%q MAC_UPDATE_URL=%q\nKEYCHAIN=%q\nKEYCHAIN_PASSWORD=%q\n' \
      "$MAC_SIGN_SHA1" "${MAC_UPDATE_URL:-}" "$MAC_SIGN_KEYCHAIN" "$MAC_SIGN_KEYCHAIN_PASSWORD"
    printf 'run() {\n  set -e\n  cd %q\n' "$MAC_DIR/desktop"
    cat
    printf '}\nrun </dev/null\n'
  } | ssh "$MAC_HOST" 'zsh -l -s'
}
BUILDER="npx electron-builder --universal --publish never --config scripts/mac-sign-config.cjs"

# The keychain is unlocked right before electron-builder signs: a keychain may lock itself again
# after a while, and compiling the core takes longer than that.
signed_app() {
  on_mac_signing <<REMOTE_SCRIPT
  npm ci
  PROFILE=release UNIVERSAL=1 scripts/build-core.sh
  npx electron-vite build
  rm -rf dist/mac-universal dist/notarize.zip
  security unlock-keychain -p "\$KEYCHAIN_PASSWORD" "\$KEYCHAIN"
  unset KEYCHAIN_PASSWORD
  # The zip target only so that electron-builder puts the feed address into the app
  # (app-update.yml, which it leaves out of a bare folder). What goes to Apple is packed by ditto.
  $BUILDER --mac zip
  ditto -c -k --keepParent "$APP" dist/notarize.zip
REMOTE_SCRIPT
}

# The app carries its ticket now: pack it as it is (--prepackaged signs nothing again).
signed_packages() {
  on_mac_signing <<REMOTE_SCRIPT
  xcrun stapler staple "$APP"
  # What the first run packed holds the app without its ticket.
  find dist -maxdepth 1 -type f \( -name "Wolkenfunk-*" -o -name "$FEED" -o -name notarize.zip \) -delete
  security unlock-keychain -p "\$KEYCHAIN_PASSWORD" "\$KEYCHAIN"
  unset KEYCHAIN_PASSWORD
  $BUILDER --mac dmg zip --prepackaged "$APP"
  hdiutil verify "dist/$DMG"
REMOTE_SCRIPT
}

fetch() {
  mkdir -p dist
  local file
  for file in "$@"; do
    rsync -a "$MAC_HOST:$MAC_DIR/desktop/dist/$file" "dist/$file"
    [ -s "dist/$file" ] || { echo "missing dist/$file" >&2; exit 1; }
  done
}

if [ "${SKIP_BUILD:-0}" != 1 ]; then
  if [ "$SIGN" = 1 ]; then
    "$ROOT/scripts/mac-sync.sh"
    signed_app
    fetch notarize.zip
    python3 scripts/mac-notarize.py dist/notarize.zip
    rm -f dist/notarize.zip
    signed_packages
  else
    "$ROOT/scripts/mac-sync.sh" "cd desktop && npm ci && npm run dist:mac && hdiutil verify dist/$DMG"
  fi
fi

fetch "$DMG"
FILES=("$DMG")
if [ "$SIGN" = 1 ]; then
  REMOTE_DMG="$MAC_DIR/desktop/dist/$DMG"
  # Apple's verdict belongs to the content of the file. A .dmg that carries its ticket already
  # (SKIP_BUILD=1 after an earlier run) is not sent again.
  if ! ssh "$MAC_HOST" "xcrun stapler validate -q '$REMOTE_DMG'" >/dev/null 2>&1; then
    python3 scripts/mac-notarize.py "dist/$DMG"
    ssh "$MAC_HOST" "xcrun stapler staple '$REMOTE_DMG'"
  fi
  FILES=("$DMG" "$ZIP" "$ZIP.blockmap" "$FEED")
  fetch "${FILES[@]}"
  # The checks run on the Mac. The upload below is not reached if one of them fails, or if a
  # file here is not the one that was checked.
  # ... and the app asks the address this run is for: files left on the Mac by a build for a test
  # feed (SKIP_BUILD=1) stop here.
  FEED_URL="${MAC_UPDATE_URL:-https://pkg.wolkenfunk.org/mac}"
  ssh "$MAC_HOST" "cd '$MAC_DIR/desktop' && bash -s -- 'dist/$DMG' 'dist/$ZIP' 'dist/$FEED' '$FEED_URL'" < scripts/mac-verify.sh
  checked="$(ssh "$MAC_HOST" "cd '$MAC_DIR/desktop/dist' && shasum -a 256 ${FILES[*]}")"
  (cd dist && sha256sum --check --quiet <<<"$checked") \
    || { echo "a file in dist/ differs from the checked one on the Mac" >&2; exit 1; }
fi

# Mirror the published folder (this script touches mac/ only), so the older versions stay.
mkdir -p "$STAGE"
if [ "${DRY_RUN:-0}" != 1 ]; then
  # Nothing published yet: start empty, not with leftovers of a dry run.
  if ssh "$HOST" test -d "$REMOTE/mac"; then rsync -a --delete "$HOST:$REMOTE/mac/" "$STAGE/"; else find "$STAGE" -mindepth 1 -delete; fi
fi
if [ -e "$STAGE/$DMG" ] && ! cmp -s "$STAGE/$DMG" "dist/$DMG"; then
  if [ "${REPLACE_PUBLISHED:-0}" != 1 ]; then
    echo "$DMG is already published with different content; set a new version" >&2
    exit 1
  fi
  echo "REPLACE_PUBLISHED=1: $DMG replaces the published file of the same version" >&2
fi

# Versioned files, fixed link for the download page, checksums, the last $KEEP versions. The
# feed file names the newest zip; an unsigned run leaves the feed of the last signed one alone.
for file in "${FILES[@]}"; do cp "dist/$file" "$STAGE/$file"; done
ln -sfn "$DMG" "$STAGE/$LINK"
ls "$STAGE"/Wolkenfunk-*-universal.dmg | sort -V | head -n -"$KEEP" | xargs -r rm -v
for old in "$STAGE"/Wolkenfunk-*-universal-mac.zip; do
  [ -e "${old%-mac.zip}.dmg" ] || rm -fv "$old" "$old.blockmap"
done
(cd "$STAGE" && sha256sum "$LINK" Wolkenfunk-*-universal.dmg > SHA256SUMS)

if [ "${DRY_RUN:-0}" = 1 ]; then
  echo "DRY_RUN: staged in $STAGE, nothing uploaded"
  exit 0
fi

# Upload: new files first, then switch the link over (--delay-updates), old files last.
rsync -a --links --delay-updates --delete-after --chown=101000:101000 "$STAGE/" "$HOST:$REMOTE/mac/"
echo "→ published ${FILES[*]} on https://pkg.wolkenfunk.org/mac/ ($LINK)"
