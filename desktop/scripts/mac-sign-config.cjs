// electron-builder config for a signed macOS build: the "build" field of package.json plus a
// Developer ID signature and the update feed. Used by scripts/release-mac.sh when MAC_SIGN=1,
// in two runs, because the app gets Apple's ticket attached in between:
//
//   npx electron-builder --mac zip --universal --publish never --config scripts/mac-sign-config.cjs
//   npx electron-builder --mac dmg zip --universal --publish never --config scripts/mac-sign-config.cjs \
//     --prepackaged dist/mac-universal/Wolkenfunk.app
//
// The certificate comes from the environment, never from the repo:
//
//   MAC_SIGN_SHA1    SHA-1 fingerprint of the "Developer ID Application" certificate. The
//                    fingerprint, not the name: it is unique, also with two certificates of one team.
//   MAC_UPDATE_URL   optional: another address of the update feed (a fork's server, a test feed)
//
// The certificate and its key sit in a keychain of the build host that is on the search list and
// unlocked (security unlock-keychain). Without this config the build stays ad-hoc signed
// ("identity": "-" in package.json) and has no update feed, so a fork builds without any
// certificate and its app never tries to update itself (src/main/update.ts).
const base = require('../package.json').build

const fingerprint = (process.env.MAC_SIGN_SHA1 || '').replace(/\s/g, '')
if (!/^[0-9A-Fa-f]{40}$/.test(fingerprint)) {
  throw new Error('MAC_SIGN_SHA1 is not set or not a SHA-1 fingerprint (40 hex digits)')
}

module.exports = {
  ...base,
  mac: {
    ...base.mac,
    // electron-builder looks for this text in the lines of `security find-identity`, which name
    // each certificate with its fingerprint. A fingerprint that is not there fails the build.
    identity: fingerprint.toUpperCase(),
    // Same team on the app, on Electron's frameworks and on our core (native/talk_node.node), so
    // the hardened runtime checks the libraries it loads: no disable-library-validation here.
    entitlements: 'resources/entitlements.mac.signed.plist',
    entitlementsInherit: 'resources/entitlements.mac.signed.plist',
    // Apple's notary service is asked from the release machine (scripts/mac-notarize.py), so the
    // API key is never on the build host.
    notarize: false,
    // The disk image is the download, the zip is what the updater fetches. With this feed in the
    // config, electron-builder puts app-update.yml into the app (the address the app asks) and
    // writes latest-mac.yml next to the zip (what the app finds there).
    target: ['dmg', 'zip'],
    publish: [{ provider: 'generic', url: process.env.MAC_UPDATE_URL || 'https://pkg.wolkenfunk.org/mac', channel: 'latest' }],
  },
  dmg: {
    ...base.dmg,
    // The ticket of the notary service can only be attached to a signed disk image.
    sign: true,
    // The updater takes the zip. The disk image stays out of latest-mac.yml: attaching its
    // ticket changes the file after its checksum would have been written there.
    writeUpdateInfo: false,
  },
}
