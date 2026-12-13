#!/usr/bin/env bash
# Publishes the Linux build on https://pkg.wolkenfunk.org: the .deb into the signed APT repository,
# the AppImage plus its update feed (latest-linux.yml, read by electron-updater in the app).
#
#   scripts/release-linux.sh            build (npm run dist:linux), stage, sign, upload
#   SKIP_BUILD=1 scripts/release-linux.sh   use what is already in dist/
#   DRY_RUN=1 ...                       stage and sign locally, upload nothing
#
# Bump "version" in package.json first: a version that is already published is refused.
# Server: PKG_HOST and PKG_REMOTE from the environment or .env (scripts/pkg-env.sh).
# Signing key: ~/.config/wolkenfunk/apt-gnupg (override with WOLKENFUNK_GNUPGHOME).
set -euo pipefail
cd "$(dirname "$0")/.."

source ../scripts/pkg-env.sh
HOST="$PKG_HOST"
REMOTE="$PKG_REMOTE"
STAGE="${PKG_STAGE:-$HOME/.cache/wolkenfunk/pkg}"
KEEP=3

[ "${SKIP_BUILD:-0}" = 1 ] || npm run dist:linux

VERSION=$(node -p 'require("./package.json").version')
DEB=$(ls dist/wolkenfunk_"$VERSION"_*.deb)
APPIMAGE=$(ls dist/Wolkenfunk-"$VERSION"-*.AppImage)
FEED=dist/latest-linux.yml
for f in $DEB $APPIMAGE $FEED; do [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }; done
grep -q "version: $VERSION" "$FEED" || { echo "$FEED is not for $VERSION" >&2; exit 1; }

# The packages must start on older distributions than this machine: check the Rust core inside both.
CHECK=$(mktemp -d)
trap 'rm -rf "$CHECK"' EXIT
dpkg-deb -x "$DEB" "$CHECK/deb"
scripts/check-glibc.sh "$CHECK/deb/opt/Wolkenfunk/resources/native/talk_node.node"
(cd "$CHECK" && "$OLDPWD/$APPIMAGE" --appimage-extract 'resources/native/talk_node.node' >/dev/null)
scripts/check-glibc.sh "$CHECK/squashfs-root/resources/native/talk_node.node"

# Only apt/ and appimage/ are ours; the other folders belong to the other channel scripts.
DIRS=(apt appimage)

# Mirror the published state, so the pool keeps the older versions.
mkdir -p "$STAGE"
if [ "${DRY_RUN:-0}" != 1 ]; then
  for d in "${DIRS[@]}"; do
    mkdir -p "$STAGE/$d"
    # Nothing published yet: start empty, not with leftovers of a dry run.
    if ssh "$HOST" test -d "$REMOTE/$d"; then rsync -a --delete "$HOST:$REMOTE/$d/" "$STAGE/$d/"; else find "$STAGE/$d" -mindepth 1 -delete; fi
  done
fi

# APT
scripts/apt-repo.py "$STAGE/apt" --add $DEB --keep "$KEEP"
# Checksums for the download page: the fixed link(s) wolkenfunk_<arch>.deb and every package in the pool.
(cd "$STAGE/apt" && { ls wolkenfunk_*.deb; find pool -name '*.deb' | sort; } | xargs -r sha256sum > SHA256SUMS)

# AppImage: versioned file, "latest" symlink for the download link, feed for the updater.
mkdir -p "$STAGE/appimage"
cp "$APPIMAGE" "$STAGE/appimage/"
cp "$FEED" "$STAGE/appimage/latest-linux.yml"
ARCH_FILE=$(basename "$APPIMAGE" | sed "s/-$VERSION-/-/")   # Wolkenfunk-x86_64.AppImage
ln -sfn "$(basename "$APPIMAGE")" "$STAGE/appimage/$ARCH_FILE"
ls -t "$STAGE"/appimage/Wolkenfunk-*-*.AppImage | grep -v -- "/$ARCH_FILE$" | tail -n +$((KEEP + 1)) | xargs -r rm -v
(cd "$STAGE/appimage" && sha256sum "$ARCH_FILE" Wolkenfunk-*-*.AppImage > SHA256SUMS)

if [ "${DRY_RUN:-0}" = 1 ]; then
  echo "DRY_RUN: staged in $STAGE, nothing uploaded"
  exit 0
fi

# Upload: new files first, then switch the metadata over (--delay-updates), old files last.
for d in "${DIRS[@]}"; do
  rsync -a --links --delay-updates --delete-after --chown=101000:101000 "$STAGE/$d/" "$HOST:$REMOTE/$d/"
done
echo "→ published $VERSION on https://pkg.wolkenfunk.org"
