import { powerMonitor } from 'electron'

// Online or away (docs/status.md): whether somebody uses the computer, also while the window
// is hidden. The core tells the server.

/** Seconds without mouse and keyboard until „Abwesend“. */
const IDLE_AFTER = 10 * 60
const CHECK_EVERY = 15_000

export type Presence = 'active' | 'idle'

let locked = false

/**
 * Some Linux desktops (COSMIC) tell no idle time and it stays 0: there it is „online“ as
 * long as the computer is awake and not locked.
 */
export function presence(inCall: boolean): Presence {
  if (inCall) return 'active'
  if (locked) return 'idle'
  const state = powerMonitor.getSystemIdleState(IDLE_AFTER)
  return state === 'idle' || state === 'locked' ? 'idle' : 'active'
}

/** Once after `app.whenReady()`; `check` runs regularly and when the screen is locked or unlocked. */
export function watchPresence(check: () => void): void {
  const lock = (on: boolean) => () => {
    locked = on
    check()
  }
  powerMonitor.on('lock-screen', lock(true))
  powerMonitor.on('unlock-screen', lock(false))
  powerMonitor.on('resume', check)
  setInterval(check, CHECK_EVERY).unref()
  check()
}
