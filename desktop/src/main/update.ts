// Self-update for the AppImage, the Windows installer (NSIS) and the macOS app with a Developer ID
// signature: none of them has a package manager behind it. The .deb gets its updates from the APT
// repository, the Flatpak from Flathub; those must never update themselves.
// Feeds (publish config in package.json, for macOS in scripts/mac-sign-config.cjs):
// https://pkg.wolkenfunk.org/appimage/latest-linux.yml, .../windows/latest.yml and
// .../mac/latest-mac.yml.
//
// macOS installs an update only if it is signed like the running app (Squirrel.Mac checks it
// against the app's designated requirement). An ad-hoc signed app (a fork, a developer's build,
// the versions up to 0.6.15) can never pass that, so it does not even ask: only the signed build
// carries the feed address (app-update.yml in its resources), and that file decides here.

import { existsSync } from 'node:fs'
import { rm } from 'node:fs/promises'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { app, autoUpdater as squirrel, Notification } from 'electron'
import { autoUpdater, type UpdateCheckResult } from 'electron-updater'
import type { UpdateCheck } from '@shared/core'

const CHECK_EVERY_MS = 6 * 60 * 60 * 1000
const NOTIFICATION = {
  title: 'Wolkenfunk {version} ist bereit',
  body: 'Das Update wird beim nächsten Beenden installiert.',
}

let active = false
/** Version downloaded and waiting for the next quit. */
let readyVersion: string | null = null
/** This run has found a newer version: it is loading, waits for the quit, or its download failed. */
let found = false

/** „Nach Updates suchen“ in „Über Wolkenfunk“ only where this updater runs. */
export function updatesActive(): boolean {
  return active
}

export function installAutoUpdate(): void {
  if (!app.isPackaged) return
  const appImage = process.platform === 'linux' && !!process.env.APPIMAGE
  const signedMac = process.platform === 'darwin' && existsSync(join(process.resourcesPath, 'app-update.yml'))
  if (!appImage && !signedMac && process.platform !== 'win32') return
  active = true
  // Downloads in the background, installs when the app quits (the tray keeps it running, so
  // the notification says when).
  autoUpdater.autoDownload = true
  autoUpdater.autoInstallOnAppQuit = true
  autoUpdater.logger = null
  // macOS: no second copy of the zip (update.zip) as the base for a partial download of the next
  // update. It would stay for good, and clearMacCache removes it anyway.
  if (process.platform === 'darwin') autoUpdater.disableDifferentialDownload = true
  autoUpdater.on('error', (err) => console.warn('update check failed:', err.message))
  autoUpdater.on('update-available', () => {
    found = true
  })
  autoUpdater.on('update-downloaded', (info) => {
    // On macOS this only says that the zip is here, see checkOnMac.
    if (process.platform !== 'darwin') readyVersion = info.version
  })
  const check = (): void => {
    const run = process.platform === 'darwin' ? checkOnMac() : checkAndNotify()
    run.catch((err: Error) => console.warn('update check failed:', err.message))
  }
  check()
  setInterval(check, CHECK_EVERY_MS).unref()
}

/** One check at a time on macOS: the timer and „Nach Updates suchen“ share it. */
let macCheck: Promise<string | null> | null = null

/**
 * macOS: electron-updater only fetches the zip. Then Squirrel.Mac (Electron's own updater) takes
 * it over, checks its signature against the running app and puts it in place for the next quit.
 * Only its word counts: an update it refuses is never installed, so it is not announced either.
 * Resolves with the version that waits for the next quit, or null when there is no newer one.
 */
function checkOnMac(): Promise<string | null> {
  macCheck ??= (async () => {
    if (readyVersion) return readyVersion
    const result = await autoUpdater.checkForUpdates()
    if (!result?.isUpdateAvailable) {
      await clearMacCache()
      return null
    }
    let settle: (err?: Error) => void = () => undefined
    const verdict = new Promise<void>((resolve, reject) => {
      settle = (err) => (err ? reject(err) : resolve())
    })
    const accepted = (): void => settle()
    const refused = (err: Error): void => settle(err)
    squirrel.once('update-downloaded', accepted)
    squirrel.once('error', refused)
    // A refusal can come before the download below is through with it; it is thrown there.
    verdict.catch(() => undefined)
    try {
      await result.downloadPromise
      await verdict
    } finally {
      squirrel.off('update-downloaded', accepted)
      squirrel.off('error', refused)
    }
    readyVersion = result.updateInfo.version
    new Notification({ title: NOTIFICATION.title.replace('{version}', readyVersion), body: NOTIFICATION.body }).show()
    return readyVersion
  })().finally(() => {
    macCheck = null
  })
  return macCheck
}

/**
 * macOS: electron-updater keeps the zip it downloaded (pending/) until the next update replaces
 * it, and versions up to 0.6.16 kept a second copy (update.zip) on top: twice the size of the app
 * in ~/Library/Caches for good. Squirrel.Mac works on its own copy in its own folder, so once the
 * feed says that this version is the newest, nothing here is needed any more. Only called then:
 * never while a download runs or an update waits for the quit. The folder is the
 * updaterCacheDirName of app-update.yml (electron-builder: package name + "-updater"); the path
 * is put together here, not read from a file or the feed. A failure changes nothing.
 */
async function clearMacCache(): Promise<void> {
  const dir = join(homedir(), 'Library', 'Caches', 'wolkenfunk-updater')
  for (const name of ['pending', 'update.zip', 'current.blockmap']) {
    await rm(join(dir, name), { recursive: true, force: true }).catch(() => undefined)
  }
}

/** Windows and the AppImage: one check; the download and the notification follow on their own. */
async function checkAndNotify(): Promise<UpdateCheckResult | null> {
  const result = await autoUpdater.checkForUpdatesAndNotify(NOTIFICATION)
  if (result && !result.isUpdateAvailable) await clearWindowsCache()
  return result
}

/**
 * Windows: electron-updater keeps the installer it downloaded (pending\) until the next update
 * replaces it, next to the copy the installer has left of itself (installer.exe): the size of the
 * installer twice, for good. Once the feed says that this version is the newest, the download is
 * through with its job, so it goes at the first start after an update. installer.exe and
 * current.blockmap stay: from them the next update loads only what has changed. Never in a run
 * that has found a newer version: then pending\ holds what is loading or waits for the quit.
 * The folder is the updaterCacheDirName of app-update.yml (electron-builder: package name +
 * "-updater") under electron-updater's base (LOCALAPPDATA); the path is put together here, not
 * read from a file or the feed. A failure changes nothing. The uninstaller removes the whole
 * folder (packaging/windows/installer.nsh).
 */
async function clearWindowsCache(): Promise<void> {
  if (process.platform !== 'win32' || found || readyVersion) return
  const base = process.env.LOCALAPPDATA || join(homedir(), 'AppData', 'Local')
  await rm(join(base, 'wolkenfunk-updater', 'pending'), { recursive: true, force: true }).catch(() => undefined)
}

/**
 * „Nach Updates suchen“: resolves once it is clear – no newer version, or the newer one is
 * downloaded (then the usual notification shows as well). Rejects when the check fails.
 */
export async function checkForUpdatesNow(): Promise<UpdateCheck> {
  if (!active) return { state: 'current' }
  if (readyVersion) return { state: 'ready', version: readyVersion }
  if (process.platform === 'darwin') {
    const version = await checkOnMac()
    return version ? { state: 'ready', version } : { state: 'current' }
  }
  const result = await checkAndNotify()
  if (!result?.isUpdateAvailable) return { state: 'current' }
  await result.downloadPromise
  return { state: 'ready', version: result.updateInfo.version }
}
