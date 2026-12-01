#!/usr/bin/env bash
# Publishes the Flatpak in our own repository on https://pkg.wolkenfunk.org/flatpak (not on
# Flathub, see packaging/flatpak/README.md):
#   flatpak/repo/                    the signed OSTree repository (branch "stable", x86_64)
#   flatpak/wolkenfunk.flatpakref    what the website links: one click or `flatpak install <url>`
#   flatpak/wolkenfunk.flatpakrepo   the repository alone (`flatpak remote-add`)
#
#   scripts/release-flatpak.sh              build, stage, sign, upload
#   SKIP_BUILD=1 scripts/release-flatpak.sh     export the build that is already in the work folder
#   DRY_RUN=1 ...                           build, stage and sign locally, upload nothing
#   FLATPAK_JOBS=2                          parallel jobs of the build (default 2: weak machine)
#
# The build runs offline from a clean export of HEAD (git archive), so the tree must be committed.
# Needs flatpak with org.flatpak.Builder (`flatpak install --user flathub org.flatpak.Builder`),
# and uv for the source lists (packaging/flatpak/update-sources.sh).
# Bump "version" in package.json first: a version that is already published is refused
# (REPLACE_PUBLISHED=1 publishes it again).
# Server: PKG_HOST and PKG_REMOTE from the environment or .env (scripts/pkg-env.sh).
# Signing key: the one of the APT repository, ~/.config/wolkenfunk/apt-gnupg (override with
# WOLKENFUNK_GNUPGHOME). Its public half is part of the .flatpakref and .flatpakrepo files.
set -euo pipefail
cd "$(dirname "$0")/.."

source ../scripts/pkg-env.sh
HOST="$PKG_HOST"
REMOTE="$PKG_REMOTE"
STAGE="${PKG_STAGE:-$HOME/.cache/wolkenfunk/pkg}"
WORK="${FLATPAK_WORK:-$HOME/.cache/wolkenfunk/flatpak-build}"
GPGHOME="${WOLKENFUNK_GNUPGHOME:-$HOME/.config/wolkenfunk/apt-gnupg}"
ID=org.wolkenfunk.Wolkenfunk
BRANCH=stable
ARCH=x86_64
KEEP=3
URL=https://pkg.wolkenfunk.org/flatpak
FP=packaging/flatpak
ROOT="$(cd .. && pwd)"

VERSION=$(node -p 'require("./package.json").version')
KEY=$(gpg --homedir "$GPGHOME" --batch --list-secret-keys --with-colons | awk -F: '$1 == "fpr" { print $10; exit }')
[ -n "$KEY" ] || { echo "no signing key in $GPGHOME" >&2; exit 1; }
flatpak info org.flatpak.Builder >/dev/null 2>&1 || { echo "org.flatpak.Builder is not installed" >&2; exit 1; }

# --- Build -----------------------------------------------------------------------------------
if [ "${SKIP_BUILD:-0}" != 1 ]; then
  # Source lists for the offline build: again whenever a lock file changed.
  STAMP=$(cat package-lock.json ../core/Cargo.lock | sha256sum | cut -d' ' -f1)
  if [ ! -f "$FP/generated-sources.json" ] || [ ! -f "$FP/cargo-sources.json" ] || [ "$(cat "$FP/.sources-stamp" 2>/dev/null)" != "$STAMP" ]; then
    "$FP/update-sources.sh"
    echo "$STAMP" > "$FP/.sources-stamp"
  fi

  # A clean export of the commit, with the manifest and its files next to it.
  [ -z "$(git -C "$ROOT" status --porcelain)" ] || { echo "working tree not clean: the Flatpak is built from HEAD" >&2; exit 1; }
  mkdir -p "$WORK"
  find "$WORK" -mindepth 1 -maxdepth 1 ! -name state -exec rm -rf {} +
  mkdir "$WORK/src"
  git -C "$ROOT" archive HEAD | tar -x -C "$WORK/src"
  cp "$FP/generated-sources.json" "$FP/cargo-sources.json" "$FP/wolkenfunk.sh" "$FP/$ID.desktop" "$WORK/"
  # The manifest points at the working tree (three folders up); here the export lies next to it.
  sed 's|^\(  *\)path: \.\./\.\./\.\.$|\1path: src|' "$FP/$ID.yml" > "$WORK/$ID.yml"
  grep -q '^ *path: src$' "$WORK/$ID.yml" || { echo "manifest: source path not found" >&2; exit 1; }

  # --disable-rofiles-fuse: the FUSE helper of the builder does not start on every system
  # ("fusermount: … is not a socket"); without it the build only checks out a little slower.
  flatpak run org.flatpak.Builder --user --force-clean --disable-rofiles-fuse --install-deps-from=flathub \
    --jobs="${FLATPAK_JOBS:-2}" --state-dir="$WORK/state" --repo="$WORK/repo" \
    --default-branch="$BRANCH" --subject="Wolkenfunk $VERSION" \
    "$WORK/build" "$WORK/$ID.yml"
fi
[ -d "$WORK/repo" ] || { echo "no build in $WORK/repo" >&2; exit 1; }
REF="app/$ID/$ARCH/$BRANCH"
# The debug symbols come as an extension of their own; it follows every version.
DEBUG_REF="runtime/$ID.Debug/$ARCH/$BRANCH"
# The subject of the commit is "Wolkenfunk X.Y.Z" (--subject above).
BUILT=$(LC_ALL=C flatpak repo "$WORK/repo" --commits="$REF" | awk '/^ +Wolkenfunk [0-9]/ { print $2; exit }')
[ "$BUILT" = "$VERSION" ] || { echo "the build in $WORK/repo is ${BUILT:-unknown}, not $VERSION" >&2; exit 1; }

# --- Stage -----------------------------------------------------------------------------------
# Mirror the published repository, so the update keeps its history (deltas, older versions).
DIR="$STAGE/flatpak"
mkdir -p "$DIR"
if [ "${DRY_RUN:-0}" != 1 ]; then
  if ssh "$HOST" test -d "$REMOTE/flatpak"; then rsync -a --delete "$HOST:$REMOTE/flatpak/" "$DIR/"; else find "$DIR" -mindepth 1 -delete; fi
fi
if [ -f "$DIR/wolkenfunk-$VERSION.flatpakref" ] && [ "${REPLACE_PUBLISHED:-0}" != 1 ]; then
  echo "$VERSION is published already (REPLACE_PUBLISHED=1 to publish it again)" >&2; exit 1
fi

# Our commits into the published repository, signed (the first time the repository is the build's
# own: build-commit-from needs one that exists); then the summary, signed, with deltas, and only
# the last $KEEP versions.
if [ -d "$DIR/repo/objects" ]; then
  flatpak build-commit-from --src-repo="$WORK/repo" --gpg-sign="$KEY" --gpg-homedir="$GPGHOME" \
    --subject="Wolkenfunk $VERSION" --no-update-summary "$DIR/repo" "$REF" "$DEBUG_REF"
else
  rm -rf "$DIR/repo"
  cp -a "$WORK/repo" "$DIR/repo"
  flatpak build-sign --gpg-sign="$KEY" --gpg-homedir="$GPGHOME" "$DIR/repo" "$ID" "$BRANCH"
  flatpak build-sign --runtime --gpg-sign="$KEY" --gpg-homedir="$GPGHOME" "$DIR/repo" "$ID.Debug" "$BRANCH"
fi
flatpak build-update-repo --title="Wolkenfunk" --comment="Chats und Anrufe mit deiner eigenen Nextcloud" \
  --homepage="https://wolkenfunk.org/" --default-branch="$BRANCH" \
  --gpg-sign="$KEY" --gpg-homedir="$GPGHOME" \
  --generate-static-deltas --prune --prune-depth=$((KEEP - 1)) "$DIR/repo"

# The files people open. The key is the public half of the signing key (base64, one line).
PUBKEY=$(gpg --homedir "$GPGHOME" --batch --export "$KEY" | base64 -w0)
cat > "$DIR/wolkenfunk.flatpakrepo" <<EOF
[Flatpak Repo]
Title=Wolkenfunk
Comment=Chats und Anrufe mit deiner eigenen Nextcloud
Url=$URL/repo/
Homepage=https://wolkenfunk.org/
DefaultBranch=$BRANCH
GPGKey=$PUBKEY
EOF
cat > "$DIR/wolkenfunk.flatpakref" <<EOF
[Flatpak Ref]
Name=$ID
Branch=$BRANCH
Title=Wolkenfunk
IsRuntime=false
Url=$URL/repo/
SuggestRemoteName=wolkenfunk
Homepage=https://wolkenfunk.org/
RuntimeRepo=https://dl.flathub.org/repo/flathub.flatpakrepo
GPGKey=$PUBKEY
EOF
# The same file under the name with the version: so SHA256SUMS tells the website which version
# lies behind the fixed link (website/scripts/stage.py).
find "$DIR" -maxdepth 1 -name 'wolkenfunk-*.flatpakref' -delete
cp "$DIR/wolkenfunk.flatpakref" "$DIR/wolkenfunk-$VERSION.flatpakref"
(cd "$DIR" && sha256sum wolkenfunk.flatpakref "wolkenfunk-$VERSION.flatpakref" wolkenfunk.flatpakrepo > SHA256SUMS)

if [ "${DRY_RUN:-0}" = 1 ]; then
  echo "DRY_RUN: staged in $DIR, nothing uploaded"
  exit 0
fi

# Upload: new objects first, then the summary and the refs (--delay-updates), old objects last.
rsync -a --links --delay-updates --delete-after --chown=101000:101000 "$DIR/" "$HOST:$REMOTE/flatpak/"
echo "→ published Flatpak $VERSION on $URL (wolkenfunk.flatpakref)"
