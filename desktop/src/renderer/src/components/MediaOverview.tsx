// What was shared in a chat (docs/media.md): the strip on the info page and the overview
// with its tabs.

import { useCallback, useEffect, useRef, useState, type MouseEvent, type ReactNode } from 'react'
import type { MediaItem, MediaPage, MediaSummary, MediaTab, RoomView } from '@shared/core'
import { fileSize, listTime, mediaSection, summaryLine } from '../format'
import { openRoom } from '../store'
import { errorText, toast } from '../call/store'
import { Avatar } from './Avatar'
import { CallPage } from './CallCard'
import { ImageViewer } from './ImageViewer'
import { MenuIcons } from './MenuIcons'
import { MessageMenu, type MenuItem } from './MessageMenu'
import { ConfirmDialog } from './Modal'
import { LoadError, PaneHeader, useEscape } from './People'
import { FilePlayer } from './Voice'

const TABS: { tab: MediaTab; label: string; empty: string }[] = [
  { tab: 'media', label: 'Medien', empty: 'Keine Bilder oder Videos' },
  { tab: 'files', label: 'Dateien', empty: 'Keine Dateien' },
  { tab: 'audio', label: 'Audio', empty: 'Keine Sprachnachrichten oder Audiodateien' },
  { tab: 'links', label: 'Links', empty: 'Keine Links' },
  { tab: 'recordings', label: 'Aufnahmen', empty: 'Keine Aufnahmen' },
]

const isImage = (i: MediaItem) => !!i.attachment?.mimetype.startsWith('image/') && i.attachment.previewAvailable

function openLink(url: string) {
  if (url) window.open(url, '_blank')
}

/** A square preview; a video or a picture without one shows its name. */
function Tile({ item, onOpen, onMenu }: { item: MediaItem; onOpen: () => void; onMenu?: (e: MouseEvent) => void }) {
  const a = item.attachment!
  const [failed, setFailed] = useState(false)
  const video = a.mimetype.startsWith('video/')
  return (
    <button className="media-tile" onClick={onOpen} onContextMenu={onMenu} aria-label={`${video ? 'Video' : 'Bild'} ${a.name}`} title={a.name}>
      {a.previewAvailable && !failed ? (
        <img src={window.talk.previewUrl(a.id, 300, 300)} alt="" loading="lazy" draggable={false} onError={() => setFailed(true)} />
      ) : (
        <span className="media-tile-name">{a.name}</span>
      )}
      {video && (
        <span className="media-tile-play" aria-hidden>
          <svg viewBox="0 0 24 24" width="18" height="18">
            <path fill="currentColor" d="M8 5.5v13c0 .8.9 1.3 1.6.8l10-6.5c.6-.4.6-1.2 0-1.6l-10-6.5c-.7-.5-1.6 0-1.6.8z" />
          </svg>
        </span>
      )}
    </button>
  )
}

/** On the info page: the newest pictures and „Alle anzeigen“. */
export function MediaStrip({ token, onAll }: { token: string; onAll: () => void }) {
  const [summary, setSummary] = useState<MediaSummary | null>(null)
  const [viewing, setViewing] = useState<number | null>(null)
  useEffect(() => {
    let alive = true
    window.talk
      .mediaSummary(token)
      .then((s) => alive && setSummary(s))
      .catch(() => undefined)
    return () => {
      alive = false
    }
  }, [token])
  const recent = (summary?.recent ?? []).slice(0, 5)
  const images = recent.filter(isImage)
  return (
    <section className="settings-section">
      <h3 className="settings-heading">Medien, Dateien und Links</h3>
      {recent.length > 0 && (
        <div className="media-strip">
          {recent.map((i) => (
            <Tile key={i.key} item={i} onOpen={() => (isImage(i) ? setViewing(images.indexOf(i)) : openLink(i.attachment!.link))} />
          ))}
        </div>
      )}
      <button className="settings-row center-row" onClick={onAll}>
        Alle anzeigen
      </button>
      {viewing !== null && <Viewer images={images} index={viewing} onIndex={setViewing} />}
    </section>
  )
}

function Viewer({ images, index, onIndex }: { images: MediaItem[]; index: number; onIndex: (i: number | null) => void }) {
  const item = images[index]
  const close = useCallback(() => onIndex(null), [onIndex])
  if (!item) return null
  return (
    <ImageViewer
      key={item.key}
      msg={item}
      onClose={close}
      onPrevious={index > 0 ? () => onIndex(index - 1) : undefined}
      onNext={index < images.length - 1 ? () => onIndex(index + 1) : undefined}
    />
  )
}

export function MediaOverview({ room, onBack }: { room: RoomView; onBack: () => void }) {
  const token = room.token
  const [tab, setTab] = useState<MediaTab>('media')
  const [recordings, setRecordings] = useState(false)
  const pane = useRef<HTMLElement>(null)
  useEscape(pane, onBack)
  useEffect(() => {
    let alive = true
    window.talk
      .mediaSummary(token)
      .then((s) => alive && setRecordings(s.hasRecordings))
      .catch(() => undefined)
    return () => {
      alive = false
    }
  }, [token])
  const tabs = TABS.filter((t) => t.tab !== 'recordings' || recordings)
  return (
    <section className="chat group-info media-overview" ref={pane}>
      <PaneHeader title={room.name} onBack={onBack} />
      <div
        className="who-tabs"
        role="tablist"
        aria-label="Medien"
        onKeyDown={(e) => {
          const step = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0
          const next = tabs[tabs.findIndex((t) => t.tab === tab) + step]
          if (!step || !next) return
          setTab(next.tab)
          e.currentTarget.querySelectorAll<HTMLElement>('[role="tab"]')[tabs.indexOf(next)]?.focus()
        }}
      >
        {tabs.map((t) => (
          <button
            key={t.tab}
            role="tab"
            aria-selected={tab === t.tab}
            tabIndex={tab === t.tab ? 0 : -1}
            className={`who-tab${tab === t.tab ? ' on' : ''}`}
            onClick={() => setTab(t.tab)}
          >
            {t.label}
          </button>
        ))}
      </div>
      <MediaList key={tab} room={room} tab={tab} empty={TABS.find((t) => t.tab === tab)!.empty} />
    </section>
  )
}

function MediaList({ room, tab, empty }: { room: RoomView; tab: MediaTab; empty: string }) {
  const token = room.token
  const [page, setPage] = useState<MediaPage | null>(null)
  const [failed, setFailed] = useState(false)
  const [menu, setMenu] = useState<{ x: number; y: number; item: MediaItem } | null>(null)
  const [viewing, setViewing] = useState<number | null>(null)
  const [call, setCall] = useState<MediaItem | null>(null)
  const [deleting, setDeleting] = useState<MediaItem | null>(null)
  const [busy, setBusy] = useState(false)
  const loading = useRef(false)
  const alive = useRef(true)
  const end = useRef<HTMLDivElement>(null)

  const load = useCallback(
    (cursor: number | null) => {
      if (loading.current) return
      loading.current = true
      setFailed(false)
      window.talk
        .mediaPage(token, tab, cursor)
        .then((p) => {
          if (alive.current) setPage((old) => (cursor === null || !old ? p : { ...p, items: [...old.items, ...p.items] }))
        })
        .catch(() => alive.current && setFailed(true))
        .finally(() => (loading.current = false))
    },
    [token, tab],
  )
  useEffect(() => {
    alive.current = true
    loading.current = false
    load(null)
    return () => {
      alive.current = false
    }
  }, [load])

  // The next page when the end comes near.
  const cursor = page?.cursor ?? null
  useEffect(() => {
    if (cursor === null || failed || !end.current) return
    const seen = new IntersectionObserver((e) => e.some((x) => x.isIntersecting) && load(cursor), { rootMargin: '600px' })
    seen.observe(end.current)
    return () => seen.disconnect()
  }, [cursor, failed, load])

  async function remove(item: MediaItem) {
    setBusy(true)
    let error: string | null = null
    for (const id of item.ownIds) {
      error = await window.talk.deleteMessage(token, id).catch(() => 'Nachricht nicht gelöscht')
      if (error) break
    }
    setBusy(false)
    setDeleting(null)
    if (error) toast(error)
    // A recording stays with the user: only the server knows what is left of the entry.
    if (item.call) load(null)
    else if (!error) setPage((p) => p && { ...p, items: p.items.filter((i) => i.key !== item.key) })
  }

  async function share(item: MediaItem) {
    setBusy(true)
    try {
      await window.talk.shareOwnRecording(token, item.key)
      toast('Die Aufnahme steht jetzt im Chat')
      setCall(null)
      load(null)
    } catch (e) {
      toast(errorText(e))
    }
    setBusy(false)
  }

  function save(item: MediaItem) {
    const a = item.attachment!
    window.talk.saveFile(a.path, a.size, a.name).then(
      (saved) => saved && toast('Gespeichert'),
      () => toast('Speichern nicht möglich'),
    )
  }

  function entries(item: MediaItem): MenuItem[] {
    const list: MenuItem[] = []
    if (item.messageId > 0) list.push({ label: 'Im Chat anzeigen', icon: MenuIcons.chat, onSelect: () => void openRoom(token, item.messageId) })
    if (item.url) {
      const copied = () => toast('Link kopiert')
      list.push({ label: 'Link kopieren', icon: MenuIcons.link, onSelect: () => void navigator.clipboard.writeText(item.url).then(copied) })
    }
    if (item.attachment?.path) list.push({ label: 'Speichern …', icon: MenuIcons.save, onSelect: () => save(item) })
    if (item.call?.private && room.canChat)
      list.push({ label: 'Für alle in den Chat stellen', icon: MenuIcons.share, onSelect: () => !busy && void share(item) })
    if (item.ownIds.length > 0 && room.canChat) list.push({ label: 'Löschen', icon: MenuIcons.trash, danger: true, onSelect: () => setDeleting(item) })
    return list
  }

  const onMenu = (item: MediaItem) => (e: MouseEvent) => {
    e.preventDefault()
    // From the keyboard there is no pointer: at the entry itself.
    const at = e.currentTarget.getBoundingClientRect()
    if (entries(item).length > 0) setMenu({ x: e.clientX || at.left + 20, y: e.clientY || at.top + 20, item })
  }

  const items = page?.items ?? []
  const images = items.filter(isImage)
  const groups: { label: string; items: MediaItem[] }[] = []
  for (const item of items) {
    const started = item.call?.started ? Date.parse(item.call.started) / 1000 : 0
    const label = mediaSection(started || item.timestamp)
    if (groups.at(-1)?.label === label) groups.at(-1)!.items.push(item)
    else groups.push({ label, items: [item] })
  }

  return (
    <div className="settings-scroll" role="tabpanel">
      <div className="media-list">
        {groups.map((g) => (
          <section key={g.label}>
            <h3 className="settings-heading">{g.label}</h3>
            <div className={tab === 'media' ? 'media-grid' : undefined}>
              {g.items.map((i) =>
                tab === 'media' ? (
                  <Tile
                    key={i.key}
                    item={i}
                    onMenu={onMenu(i)}
                    onOpen={() => (isImage(i) ? setViewing(images.indexOf(i)) : openLink(i.attachment!.link))}
                  />
                ) : (
                  <Row key={i.key} token={token} item={i} onMenu={onMenu(i)} onCall={() => setCall(i)} />
                ),
              )}
            </div>
          </section>
        ))}
        {page && items.length === 0 && cursor === null && !failed && <p className="muted center pad">{empty}</p>}
        {page?.incomplete && cursor === null && <p className="muted center pad">Ältere Links fehlen vielleicht noch.</p>}
        {failed && <LoadError text="Konnte nicht geladen werden" retry={() => load(cursor)} />}
        {!failed && (!page || cursor !== null) && <div className="spinner" />}
        <div ref={end} />
      </div>
      {menu && <MessageMenu x={menu.x} y={menu.y} items={entries(menu.item)} label="Eintrag" onClose={() => setMenu(null)} />}
      {viewing !== null && <Viewer images={images} index={viewing} onIndex={setViewing} />}
      {call?.call && (
        <CallPage
          title={call.call.title}
          recorded={call.call.recorded}
          recording={call.attachment}
          loadRecording={call.attachment ? undefined : () => window.talk.mediaCallRecording(token, call.key)}
          load={() => window.talk.mediaCallTexts(token, call.key)}
          onClose={() => setCall(null)}
        >
          {call.call.private && (
            <div className="media-private">
              <span className="muted">Die Aufnahme hast nur du.</span>
              {room.canChat && (
                <button className="dialog-btn primary" disabled={busy} onClick={() => void share(call)}>
                  Für alle in den Chat stellen
                </button>
              )}
            </div>
          )}
        </CallPage>
      )}
      {deleting && (
        <ConfirmDialog
          title={deleting.call ? 'Aus dem Chat löschen?' : 'Nachricht löschen?'}
          text={
            deleting.call
              ? 'Was du von diesem Anruf in den Chat gestellt hast, wird für alle gelöscht. Die Dateien bleiben in deiner Nextcloud.'
              : 'Die Nachricht wird für alle gelöscht.'
          }
          confirm="Löschen"
          danger
          busy={busy}
          onCancel={() => !busy && setDeleting(null)}
          onConfirm={() => void remove(deleting)}
        />
      )}
    </div>
  )
}

function Row({ token, item, onMenu, onCall }: { token: string; item: MediaItem; onMenu: (e: MouseEvent) => void; onCall: () => void }) {
  const who = `${item.isOwn ? 'Du' : item.author} · ${listTime(item.timestamp)}`
  if (item.call) return <CallRow token={token} item={item} onMenu={onMenu} onOpen={onCall} />
  if (item.url) {
    const bare = item.url.replace(/^https?:\/\/(www\.)?/, '').replace(/\/$/, '')
    return (
      <Entry icon={<LinkIcon />} title={bare} sub={item.text} who={who} onMenu={onMenu} onOpen={() => openLink(item.url)} />
    )
  }
  const a = item.attachment!
  if (a.voiceMessage || a.mimetype.startsWith('audio/')) {
    return (
      <div className="media-audio" onContextMenu={onMenu}>
        <FilePlayer file={a} />
        <div className="media-row-text">
          <span className="media-row-title">{a.voiceMessage ? 'Sprachnachricht' : a.name}</span>
          {item.text && <span className="media-row-sub">{item.text}</span>}
          <span className="media-row-sub">{who}</span>
        </div>
      </div>
    )
  }
  const dot = a.name.lastIndexOf('.')
  const ext = dot > 0 && a.name.length - dot <= 5 ? a.name.slice(dot + 1) : ''
  return (
    <Entry
      icon={
        a.contactName ? (
          <Avatar name={a.contactName} size={40} />
        ) : (
          <span className="file-icon">
            <span className={ext.length > 3 ? 'small' : ''}>{ext}</span>
          </span>
        )
      }
      title={a.contactName || a.name}
      sub={item.text}
      who={`${a.contactName ? 'Kontakt' : fileSize(a.size)} · ${who}`}
      onMenu={onMenu}
      onOpen={() => openLink(a.link)}
    />
  )
}

/** One entry per call: when, how long, and the first line of its summary. */
function CallRow({ token, item, onMenu, onOpen }: { token: string; item: MediaItem; onMenu: (e: MouseEvent) => void; onOpen: () => void }) {
  const call = item.call!
  const [loaded, setLoaded] = useState('')
  const row = useRef<HTMLDivElement>(null)
  const missing = call.hasSummary && !call.summary
  useEffect(() => {
    if (!missing || !row.current) return
    let alive = true
    // Only what is looked at: every summary is a file of its own.
    const seen = new IntersectionObserver((e) => {
      if (!e.some((x) => x.isIntersecting)) return
      seen.disconnect()
      window.talk
        .mediaCallTexts(token, item.key)
        .then((t) => alive && setLoaded(t.summary))
        .catch(() => undefined)
    })
    seen.observe(row.current)
    return () => {
      alive = false
      seen.disconnect()
    }
  }, [missing, token, item.key])
  const what = call.private ? (item.messageId > 0 ? 'Aufnahme nur bei dir' : 'Nur du') : item.isOwn ? 'Von dir geteilt' : ''
  return (
    <div ref={row}>
      <Entry
        icon={<CallIcon />}
        title={call.recorded || call.title}
        sub={summaryLine(call.summary || loaded)}
        who={[call.recorded ? call.title : '', what].filter(Boolean).join(' · ')}
        onMenu={onMenu}
        onOpen={onOpen}
      />
    </div>
  )
}

function Entry({ icon, title, sub, who, onOpen, onMenu }: {
  icon: ReactNode
  title: string
  sub?: string
  who: string
  onOpen: () => void
  onMenu: (e: MouseEvent) => void
}) {
  return (
    <button className="media-row" onClick={onOpen} onContextMenu={onMenu}>
      <span className="media-row-icon" aria-hidden>
        {icon}
      </span>
      <span className="media-row-text">
        <span className="media-row-title">{title}</span>
        {sub && <span className="media-row-sub">{sub}</span>}
        {who && <span className="media-row-sub">{who}</span>}
      </span>
    </button>
  )
}

const LinkIcon = () => (
  <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
    <path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1" />
  </svg>
)
const CallIcon = () => (
  <svg viewBox="0 0 24 24" width="20" height="20">
    <path
      fill="currentColor"
      d="M6.6 10.8a15 15 0 0 0 6.6 6.6l2.2-2.2c.3-.3.7-.4 1-.2 1.1.4 2.3.6 3.6.6.6 0 1 .4 1 1V20c0 .6-.4 1-1 1A17 17 0 0 1 3 4c0-.6.4-1 1-1h3.5c.6 0 1 .4 1 1 0 1.3.2 2.5.6 3.6.1.3 0 .7-.2 1z"
    />
  </svg>
)
