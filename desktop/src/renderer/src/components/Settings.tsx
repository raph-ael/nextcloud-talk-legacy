// „Einstellungen“ (docs/settings.md): replace the whole window in two columns – on the left
// profile and rows in the width of the chat list, on the right the chosen page. The chat
// list and an open chat stay mounted underneath (draft, scroll position); a call goes on.

import { useEffect, useRef, useState, type ReactNode } from 'react'
import type { AppInfo, MessageSound, SortOrder, UpdateCheck } from '@shared/core'
import { DndPage, dndLabel, MoonIcon } from './Dnd'
import { StatusPage, statusLabel } from './Status'
import { closeSettings, MAX_ACCOUNTS, setSettingsPage, setSortOrder, startAddAccount, useStore, type SettingsPage } from '../store'
import { toast, useCall } from '../call/store'
import { chooseCamera, chooseMicrophone, chooseSpeaker } from '../call/devices'
import { CameraPreview, deviceOptions, MicLevel, useDevices, useMedia } from '../call/DeviceControls'
import { playMessageSound, playTestTone, refreshSystemSound } from '../call/tones'
import { AccentSwatches, AppearancePreview, LayoutChoice, ThemeChoice } from './AppearanceControls'
import { Avatar } from './Avatar'
import { Folders } from './Folders'
import { ConfirmDialog } from './Modal'
import { accountRowLabel, chooseAccount, countLabel, PlusIcon, useSwitchLocked } from './AccountMenu'
import appIcon from '../../../../resources/icons/128x128.png'

const IS_MAC = navigator.platform.startsWith('Mac')
const IS_LINUX = navigator.platform.startsWith('Linux')

const TITLES: Record<Exclude<SettingsPage, 'folders'>, string> = {
  status: 'Status',
  general: 'Allgemein',
  appearance: 'Darstellung',
  media: 'Audio und Video',
  dnd: 'Nicht stören',
  notifications: 'Benachrichtigungen',
  about: 'Über Wolkenfunk',
}

/** „Sortierung“ of the chat list (docs/folders.md). */
const SORTS: { order: SortOrder; label: string }[] = [
  { order: 'activity', label: 'Letzte Aktivität' },
  { order: 'alphabetical', label: 'Name (A–Z)' },
]

export function Settings() {
  const page = useStore((s) => s.settings) ?? 'appearance'
  const account = useStore((s) => s.account)
  const dnd = useStore((s) => s.dnd)
  const status = useStore((s) => s.ownStatus)
  const [confirmLogout, setConfirmLogout] = useState(false)
  const ref = useRef<HTMLDivElement>(null)

  // The chosen row gets the focus when the settings open.
  useEffect(() => {
    ref.current?.querySelector<HTMLElement>('.settings-nav-row[aria-current="page"]')?.focus()
  }, [])

  // Esc goes back to the chats. „Chat-Ordner“ handles Esc in its own pane (a folder and
  // „Chats auswählen“ are steps); from the navigation column it goes back as everywhere.
  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      if (e.key !== 'Escape' || e.defaultPrevented) return
      const active = document.activeElement
      if (page === 'folders') {
        if (!active || !ref.current?.querySelector('.settings-nav')?.contains(active)) return
      } else if (active && active !== document.body && !ref.current?.contains(active)) return
      e.preventDefault()
      closeSettings()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [page])

  const rows: { page: SettingsPage; label: string; icon: ReactNode; value?: string }[] = [
    ...(status.supported ? [{ page: 'status' as const, label: 'Status', icon: <SmileIcon />, value: statusLabel(status) }] : []),
    ...(dnd.supported ? [{ page: 'dnd' as const, label: 'Nicht stören', icon: <MoonIcon />, value: dndLabel(dnd) }] : []),
    { page: 'general', label: 'Allgemein', icon: <GearIcon /> },
    { page: 'appearance', label: 'Darstellung', icon: <BrushIcon /> },
    { page: 'media', label: 'Audio und Video', icon: <MicIcon /> },
    { page: 'notifications', label: 'Benachrichtigungen', icon: <BellIcon /> },
    { page: 'folders', label: 'Chat-Ordner', icon: <ChatIcon /> },
    { page: 'about', label: 'Über Wolkenfunk', icon: <InfoIcon /> },
  ]
  const selected = page

  return (
    <div className="settings-shell" ref={ref}>
      <aside className="sidebar settings-nav">
        <header className="pane-header">
          <button className="icon-button" onClick={closeSettings} aria-label="Zurück zu den Chats" title="Zurück zu den Chats">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden>
              <path fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" d="M15 5l-7 7 7 7" />
            </svg>
          </button>
          <h2>Einstellungen</h2>
        </header>
        <div className="settings-nav-scroll">
          <div className="settings-profile">
            <Avatar name={account?.name ?? '?'} userId={account?.userId} size={64} />
            <span className="settings-profile-name">{account?.name}</span>
            <span className="muted">{account?.server.replace(/^https?:\/\//, '')}</span>
          </div>
          <OtherAccounts />
          <nav className="settings-nav-rows" aria-label="Einstellungen">
            {rows.map((r) => (
              <button
                key={r.page}
                className={`settings-nav-row${selected === r.page ? ' active' : ''}`}
                aria-current={selected === r.page ? 'page' : undefined}
                onClick={() => setSettingsPage(r.page)}
              >
                <span className="settings-icon">{r.icon}</span>
                <span className="settings-text">{r.label}</span>
                {r.value && <span className="settings-value">{r.value}</span>}
                <Chevron />
              </button>
            ))}
          </nav>
          <div className="settings-nav-foot">
            <button className="settings-nav-row danger" onClick={() => setConfirmLogout(true)}>
              <span className="settings-text">Abmelden</span>
            </button>
          </div>
        </div>
      </aside>
      {confirmLogout && account && <LogoutDialog name={account.name} server={account.server} onClose={() => setConfirmLogout(false)} />}
      {page === 'folders' ? (
        <Folders />
      ) : (
        <section className="chat settings-page" aria-label={TITLES[page]}>
          <header className="pane-header settings-page-header">
            <h2>{TITLES[page]}</h2>
          </header>
          <div className="settings-scroll">
            <div className="settings">
              {page === 'status' && <StatusPage key={account?.id} />}
              {page === 'general' && <GeneralPage />}
              {page === 'appearance' && <AppearancePage />}
              {page === 'media' && <MediaPage />}
              {page === 'dnd' && <DndPage />}
              {page === 'notifications' && <NotificationsPage />}
              {page === 'about' && <AboutPage />}
            </div>
          </div>
        </section>
      )}
    </div>
  )
}

const SmileIcon = () => (
  <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
    <circle cx="12" cy="12" r="8.5" />
    <path d="M8.5 14c.8 1.3 2 2 3.5 2s2.7-.7 3.5-2M9.2 9.5v.6M14.8 9.5v.6" />
  </svg>
)

/** „Konten“ (docs/accounts.md): the other accounts (a click switches, the settings stay), „Konto hinzufügen“. */
function OtherAccounts() {
  const active = useStore((s) => s.account?.id)
  const accounts = useStore((s) => s.accounts)
  const locked = useSwitchLocked()
  const others = accounts.filter((a) => a.id !== active)
  return (
    <section className="settings-accounts" aria-labelledby="settings-accounts">
      <h3 className="settings-heading" id="settings-accounts">
        Konten
      </h3>
      {others.map((a) => (
        <button
          key={a.id}
          className={`settings-nav-row account-row${locked ? ' dimmed' : ''}`}
          aria-label={accountRowLabel(a, false, locked)}
          onClick={() => chooseAccount(a, false, locked)}
        >
          <Avatar name={a.name} userId={a.userId} account={a.id} size={36} />
          <span className="settings-text">
            <span className="account-row-name">{a.name}</span>
            <span className="account-row-server">{a.server}</span>
          </span>
          {a.chats > 0 && (
            <span className="badge" aria-hidden>
              {countLabel(a.chats)}
            </span>
          )}
        </button>
      ))}
      {accounts.length < MAX_ACCOUNTS && (
        <button className="settings-nav-row" onClick={startAddAccount}>
          <span className="settings-icon">
            <PlusIcon />
          </span>
          <span className="settings-text">Konto hinzufügen</span>
        </button>
      )}
    </section>
  )
}

/** „Abmelden?“ for the shown account only; the others go on. */
function LogoutDialog({ name, server, onClose }: { name: string; server: string; onClose: () => void }) {
  const [busy, setBusy] = useState(false)
  return (
    <ConfirmDialog
      title="Abmelden?"
      text={`${name} (${server.replace(/^https?:\/\//, '')}) wird auf diesem Gerät abgemeldet. Ungesendete Nachrichten und der Offline-Speicher dieses Kontos werden gelöscht.`}
      confirm="Abmelden"
      danger
      busy={busy}
      onCancel={onClose}
      onConfirm={() => {
        setBusy(true)
        void window.talk
          .logout()
          .catch((e: Error) => toast(`Abmelden fehlgeschlagen: ${e.message}`))
          .finally(onClose)
      }}
    />
  )
}

/**
 * „Allgemein“: „Beim Schließen im Hintergrund weiterlaufen“ (Linux, Windows; the same setting
 * as the check mark in the tray menu) and „Beim Anmelden starten“ (not in a Flatpak).
 */
function GeneralPage() {
  const [on, setOn] = useState<boolean | null>(null)
  /** `undefined`: not known yet, `null`: no such switch here. */
  const [atLogin, setAtLogin] = useState<boolean | null | undefined>(undefined)
  useEffect(() => {
    let alive = true
    void window.talk.closeToTray().then((v) => alive && setOn(v))
    void window.talk.openAtLogin().then((v) => alive && setAtLogin(v))
    const off = window.talk.onEvent((e) => e.type === 'closeToTrayChanged' && setOn(e.on))
    return () => {
      alive = false
      off()
    }
  }, [])
  return (
    <section className="settings-section">
      {!IS_MAC && (
        <button
          className="settings-row"
          role="switch"
          aria-checked={!!on}
          disabled={on === null}
          onClick={() => {
            setOn(!on)
            void window.talk.setCloseToTray(!on)
          }}
        >
          <span className="settings-text">
            <span>Beim Schließen im Hintergrund weiterlaufen</span>
            <span className="person-sub wrap">Damit Anrufe und Nachrichten ankommen</span>
          </span>
          <span className={`switch${on ? ' on' : ''}`} aria-hidden />
        </button>
      )}
      {atLogin !== null && (
        <button
          className="settings-row"
          role="switch"
          aria-checked={!!atLogin}
          disabled={atLogin === undefined}
          onClick={() => {
            setAtLogin(!atLogin)
            void window.talk.setOpenAtLogin(!atLogin)
          }}
        >
          <span className="settings-text">
            <span>Beim Anmelden starten</span>
            <span className="person-sub wrap">Wolkenfunk startet im Hintergrund, damit Nachrichten und Anrufe ankommen</span>
          </span>
          <span className={`switch${atLogin ? ' on' : ''}`} aria-hidden />
        </button>
      )}
    </section>
  )
}

/** „Darstellung“: preview, design, accent, view and sorting; every change applies at once. */
function AppearancePage() {
  const sortOrder = useStore((s) => s.sortOrder)
  return (
    <>
      <AppearancePreview />
      <section className="settings-section">
        <h3 className="settings-heading" id="settings-theme">
          Design
        </h3>
        <ThemeChoice labelledBy="settings-theme" />
      </section>
      <section className="settings-section">
        <h3 className="settings-heading" id="settings-accent">
          Akzentfarbe
        </h3>
        <AccentSwatches labelledBy="settings-accent" />
      </section>
      <section className="settings-section">
        <h3 className="settings-heading" id="settings-layout">
          Ansicht
        </h3>
        <LayoutChoice labelledBy="settings-layout" />
      </section>
      <section className="settings-section">
        <h3 className="settings-heading" id="settings-sort">
          Sortierung
        </h3>
        <div className="choice-list settings-choices" role="radiogroup" aria-labelledby="settings-sort">
          {SORTS.map((o) => (
            <button
              key={o.order}
              role="radio"
              aria-checked={sortOrder === o.order}
              className="choice"
              onClick={() => void setSortOrder(o.order)}
            >
              <span className={`radio${sortOrder === o.order ? ' on' : ''}`} aria-hidden />
              {o.label}
            </button>
          ))}
        </div>
      </section>
    </>
  )
}

/** One kind of device as a radio list like „Design“: „Systemstandard“, then the devices. */
function DeviceChoice(p: { labelledBy: string; list: MediaDeviceInfo[] | undefined; current: string; choose: (id: string) => void }) {
  return (
    <div className="choice-list settings-choices" role="radiogroup" aria-labelledby={p.labelledBy}>
      {deviceOptions(p.list).map((d) => (
        <button
          key={d.id || 'default'}
          role="radio"
          aria-checked={p.current === d.id}
          className="choice"
          title={d.label}
          onClick={() => p.choose(d.id)}
        >
          <span className={`radio${p.current === d.id ? ' on' : ''}`} aria-hidden />
          <span className="ellipsis">{d.label}</span>
        </button>
      ))}
    </div>
  )
}

/**
 * „Audio und Video“: choose and test microphone, speaker and camera; the same choice as at
 * the arrows in the call. No device goes on by itself, and a test ends with the page (the
 * page goes when the settings close) and when the call view covers it.
 */
function MediaPage() {
  const media = useMedia()
  const devices = useDevices()
  const covered = useCall((s) => !!s.call && !s.minimized && s.call.state !== 'incoming')
  return (
    <>
      <section className="settings-section">
        <h3 className="settings-heading" id="settings-microphone">
          Mikrofon
        </h3>
        <p className="settings-sub">Für Anrufe und Sprachnachrichten</p>
        <DeviceChoice labelledBy="settings-microphone" list={devices?.microphones} current={media.microphoneId} choose={chooseMicrophone} />
        <MicLevel page covered={covered} />
      </section>
      <section className="settings-section">
        <h3 className="settings-heading" id="settings-speaker">
          Lautsprecher
        </h3>
        <p className="settings-sub">Für Anrufe und Klingeltöne</p>
        <DeviceChoice labelledBy="settings-speaker" list={devices?.speakers} current={media.speakerId} choose={chooseSpeaker} />
        <div className="media-test">
          <button className="pill-btn" onClick={playTestTone}>
            Testton abspielen
          </button>
        </div>
      </section>
      <section className="settings-section">
        <h3 className="settings-heading" id="settings-camera">
          Kamera
        </h3>
        <DeviceChoice labelledBy="settings-camera" list={devices?.cameras} current={media.cameraId} choose={chooseCamera} />
        <CameraPreview page covered={covered} />
      </section>
    </>
  )
}

/** „Nachrichtenton“: the choices in this order; „Systemton“ is the default. */
const SOUNDS: { sound: MessageSound; label: string }[] = [
  { sound: 'system', label: 'Systemton' },
  { sound: 'tropfen', label: 'Tropfen' },
  { sound: 'pling', label: 'Pling' },
  { sound: 'gloeckchen', label: 'Glöckchen' },
  { sound: 'klopfen', label: 'Klopfen' },
  { sound: 'none', label: 'Kein Ton' },
]

/**
 * „Benachrichtigungen“: the tone of message notifications. A choice applies at once and plays
 * the tone once; on Linux „Systemton“ is the file of the system sound theme, played by the
 * window (many notification daemons play nothing).
 */
function NotificationsPage() {
  const [sound, setSound] = useState<MessageSound | null>(null)
  /** Linux: whether the sound theme has a message tone (`undefined`: still looking). */
  const [systemFile, setSystemFile] = useState<boolean | undefined>(undefined)
  useEffect(() => {
    let alive = true
    void window.talk.messageSound().then((v) => alive && setSound(v))
    if (IS_LINUX) void refreshSystemSound().then((v) => alive && setSystemFile(v))
    return () => {
      alive = false
    }
  }, [])
  const systemSub = !IS_LINUX
    ? 'Spielt das System'
    : systemFile === undefined
      ? undefined
      : systemFile
        ? 'Aus dem Klangschema des Systems'
        : 'Spielt das System, falls eingestellt'
  function choose(next: MessageSound) {
    setSound(next)
    void window.talk.setMessageSound(next)
    if (next !== 'none' && (next !== 'system' || (IS_LINUX && systemFile))) playMessageSound(next)
  }
  return (
    <section className="settings-section">
      <h3 className="settings-heading" id="settings-message-sound">
        Nachrichtenton
      </h3>
      <div className="choice-list settings-choices" role="radiogroup" aria-labelledby="settings-message-sound">
        {SOUNDS.map((o) => (
          <button
            key={o.sound}
            role="radio"
            aria-checked={sound === o.sound}
            className="choice"
            disabled={sound === null}
            onClick={() => choose(o.sound)}
          >
            <span className={`radio${sound === o.sound ? ' on' : ''}`} aria-hidden />
            <span className="settings-text">
              <span>{o.label}</span>
              {o.sound === 'system' && systemSub && <span className="person-sub wrap">{systemSub}</span>}
            </span>
          </button>
        ))}
      </div>
      <p className="settings-note">Für einzelne Chats: Rechtsklick auf den Chat in der Liste.</p>
    </section>
  )
}

type UpdateState = { state: 'idle' } | { state: 'checking' } | UpdateCheck

/** „Über Wolkenfunk“: version, core, update check where the app updates itself, links. */
function AboutPage() {
  const [info, setInfo] = useState<AppInfo | null>(null)
  const [update, setUpdate] = useState<UpdateState>({ state: 'idle' })
  useEffect(() => {
    let alive = true
    void window.talk.appInfo().then((i) => alive && setInfo(i))
    return () => {
      alive = false
    }
  }, [])

  async function check() {
    setUpdate({ state: 'checking' })
    try {
      setUpdate(await window.talk.checkForUpdates())
    } catch {
      setUpdate({ state: 'idle' })
      toast('Keine Verbindung')
    }
  }

  return (
    <>
      <div className="about-head">
        <img src={appIcon} width={64} height={64} alt="" draggable={false} />
        <h3 className="about-name">Wolkenfunk</h3>
        {info && (
          <>
            <span className="about-version">Version {info.version}</span>
            <span className="muted">Kern {info.core}</span>
          </>
        )}
      </div>
      {info?.canUpdate && (
        <section className="settings-section" aria-live="polite">
          {update.state === 'ready' ? (
            <div className="settings-row">
              <span className="settings-text">
                <span>Wolkenfunk {update.version} ist bereit</span>
                <span className="person-sub wrap">Das Update wird beim nächsten Beenden installiert.</span>
              </span>
            </div>
          ) : (
            <button className="settings-row center-row" disabled={update.state === 'checking'} onClick={() => void check()}>
              {update.state === 'checking' ? 'Suche …' : update.state === 'current' ? 'Wolkenfunk ist aktuell' : 'Nach Updates suchen'}
            </button>
          )}
        </section>
      )}
      <section className="settings-section">
        <a className="settings-row" href="https://wolkenfunk.org" target="_blank" rel="noreferrer">
          <span className="settings-text">Webseite</span>
          <ExternalIcon />
        </a>
        <a className="settings-row" href="https://github.com/raph-ael/nextcloud-talk-legacy" target="_blank" rel="noreferrer">
          <span className="settings-text">Quellcode</span>
          <ExternalIcon />
        </a>
      </section>
      <p className="muted center about-license">Lizenz: AGPL-3.0</p>
    </>
  )
}

// --- icons (own drawings) ---------------------------------------------------------

function Icon({ children }: { children: ReactNode }) {
  return (
    <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      {children}
    </svg>
  )
}
export const GearIcon = () => (
  <Icon>
    <circle cx="12" cy="12" r="3" />
    <path d="M12 3.5v2.2M12 18.3v2.2M3.5 12h2.2M18.3 12h2.2M6 6l1.6 1.6M16.4 16.4L18 18M6 18l1.6-1.6M16.4 7.6L18 6" />
    <circle cx="12" cy="12" r="6.3" />
  </Icon>
)
const BrushIcon = () => (
  <Icon>
    <path d="M19.5 4.5l-8 8M9.5 12.5c-2 0-3.5 1.5-3.5 3.5 0 1.2-.8 2.3-2 2.5 1 1 2.4 1.5 4 1.5 2.5 0 4.5-2 4.5-4.5z" />
  </Icon>
)
const MicIcon = () => (
  <Icon>
    <rect x="9" y="3.5" width="6" height="10.5" rx="3" />
    <path d="M5.5 11.5a6.5 6.5 0 0 0 13 0M12 18v2.5" />
  </Icon>
)
const BellIcon = () => (
  <Icon>
    <path d="M6 16V11a6 6 0 0 1 12 0v5l1.5 2h-15zM10 20.5a2.2 2.2 0 0 0 4 0" />
  </Icon>
)
const ChatIcon = () => (
  <Icon>
    <path d="M4.5 5h15v11h-9l-4.5 3.5V16h-1.5z" />
  </Icon>
)
const InfoIcon = () => (
  <Icon>
    <circle cx="12" cy="12" r="8.5" />
    <path d="M12 11v5.5M12 7.6v.1" />
  </Icon>
)
const ExternalIcon = () => (
  <span className="settings-icon">
    <Icon>
      <path d="M13.5 5.5h5v5M18.5 5.5L11 13M16 14v4.5H5.5V8H10" />
    </Icon>
  </span>
)
function Chevron() {
  return (
    <svg className="settings-chevron" viewBox="0 0 16 16" width="14" height="14" aria-hidden>
      <path fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" d="M6 3.5l4.5 4.5L6 12.5" />
    </svg>
  )
}
