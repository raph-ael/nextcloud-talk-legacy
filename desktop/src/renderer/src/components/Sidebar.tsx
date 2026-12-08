import { memo, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent, type MouseEvent } from 'react'
import { recordingNoticeTitle, withAttachment, type FolderView, type RoomView, type SearchHit, type SectionView } from '@shared/core'
import {
  clearSearch,
  editFolder,
  getState,
  moreHits,
  moveHit,
  openCompose,
  openGroupInfo,
  openHit,
  openRoom,
  openSettings,
  searchable,
  searchKey,
  selectFolder,
  setQuery,
  setScope,
  shownConnection,
  shownRooms,
  toggleSection,
  useStore,
  markRead,
  markUnread,
} from '../store'
import { listTime } from '../format'
import { toast } from '../call/store'
import { Avatar } from './Avatar'
import { useAppearance } from '../appearance'
import { useRecordingNotices } from '../call/recordings'
import { NewMessage } from './NewMessage'
import { OwnAvatar } from './AccountMenu'
import { MenuIcons } from './MenuIcons'
import { MessageMenu, type MenuItem } from './MessageMenu'
import { GearIcon } from './Settings'
import { NameDialog } from './Folders'
import { isGroupRoom, LEVELS } from './GroupInfo'


/** So many hit rows are drawn at first and added when the end of the list is reached. */
const ROWS_STEP = 100

/** „17 Treffer“ above the hits of one chat (docs/search.md). */
function hitCount(total: number): string {
  return total === 0 ? 'Keine Treffer' : total === 1 ? '1 Treffer' : `${total.toLocaleString('de-DE')} Treffer`
}

export function Sidebar() {
  const searchRef = useRef<HTMLInputElement>(null)
  const listRef = useRef<HTMLElement>(null)
  const folders = useStore((s) => s.folders)
  const folder = useStore((s) => s.folder)
  const sections = useStore((s) => s.sections)
  const sectionsOf = useStore((s) => s.sectionsOf)
  const query = useStore((s) => s.query)
  const scope = useStore((s) => s.scope)
  const results = useStore((s) => s.hits)
  // The hits belong to what the field says (not to the search text before).
  const current = useStore((s) => s.hitsFor === searchKey(s))
  const chosen = useStore((s) => s.hit)
  const searchFocus = useStore((s) => s.searchFocus)
  const rooms = useStore((s) => s.rooms)
  const activeToken = useStore((s) => s.activeToken)
  const connection = useStore((s) => s.connection)
  const shown = useStore(shownConnection)
  const noRooms = useStore((s) => s.rooms.length === 0)
  const account = useStore((s) => s.account)
  const composing = useStore((s) => s.composing)
  const [canManage, setCanManage] = useState(false)
  // Compact view (docs/folders.md „Kompakte Ansicht am Desktop“): no row of folders, the
  // folders are sections of the list.
  const compact = useAppearance().layout === 'compact'
  const [chatMenu, setChatMenu] = useState<{ token: string; section: string; x: number; y: number } | null>(null)
  const [folderMenu, setFolderMenu] = useState<{ folder: FolderView; x: number; y: number; unread: boolean; section?: string } | null>(null)
  const now = useNow(30_000)
  // The menu at the head of a section (compact view): „Alle als gelesen markieren“ is about
  // the chats that stand in the section, not about the whole folder behind it.
  const onSectionMenu = useCallback(
    (section: SectionView, f: FolderView, x: number, y: number) => setFolderMenu({ folder: f, x, y, unread: section.hasUnread, section: section.id }),
    [],
  )

  // Known after the first room list: ask again when the chat menu opens.
  useEffect(() => {
    let alive = true
    window.talk
      .foldersSupported()
      .then((ok) => alive && setCanManage(ok))
      .catch(() => {})
    return () => {
      alive = false
    }
  }, [account, chatMenu])

  const onRoomMenu = useCallback((token: string, section: string, x: number, y: number) => setChatMenu({ token, section, x, y }), [])
  const closeFolderMenu = useCallback(() => setFolderMenu(null), [])

  // A click on a folder, also on the chosen one: the list starts at its top (docs/folders.md).
  const onFolder = useCallback((id: string) => {
    selectFolder(id)
    if (listRef.current) listRef.current.scrollTop = 0
  }, [])
  // The rows of another folder have arrived: they start at the top as well.
  useLayoutEffect(() => {
    if (listRef.current) listRef.current.scrollTop = 0
  }, [sectionsOf])

  // „Alle als gelesen markieren“ shows when a chat of the folder has something unread, also
  // one on „Aus“ (the counter leaves those out): the rows say it.
  const onFolderMenu = useCallback((f: FolderView, x: number, y: number) => {
    void window.talk
      .folderRooms(f.id, '', getState().activeToken)
      .then((parts) => parts.some((part) => part.rooms.some((r) => r.unreadMessages > 0)))
      .catch(() => f.unread > 0)
      .then((unread) => setFolderMenu({ folder: f, x, y, unread }))
  }, [])

  // Ctrl+F, Ctrl+Shift+F and the magnifier of the chat (docs/search.md).
  useEffect(() => {
    if (searchFocus === 0) return
    searchRef.current?.focus()
    searchRef.current?.select()
  }, [searchFocus])

  const avatarVersions = useMemo(() => new Map(rooms.map((r) => [r.token, r.avatarVersion])), [rooms])

  // In one chat the core hands over up to 500 hits: the rows follow in steps, so the list
  // keeps up with the typing.
  const [rowLimit, setRowLimit] = useState(ROWS_STEP)
  const listKey = useStore(searchKey)
  const [limitFor, setLimitFor] = useState(listKey)
  if (limitFor !== listKey) {
    setLimitFor(listKey)
    setRowLimit(ROWS_STEP)
  }
  const chosenAt = chosen && results ? results.hits.findIndex((h) => h.token === chosen.token && h.messageId === chosen.messageId) : -1
  // The arrow keys reach every hit, also one that is not drawn yet.
  if (chosenAt >= rowLimit) setRowLimit(chosenAt + ROWS_STEP)

  if (composing) {
    return (
      <aside className="sidebar">
        <NewMessage />
      </aside>
    )
  }

  const searching = searchable(query)
  const hits = searching ? (results?.hits ?? []) : []
  // Over all chats the list grows by 50 hits anyway (`moreHits`).
  const rows = scope && hits.length > rowLimit ? hits.slice(0, rowLimit) : hits
  const empty = sections.every((s) => s.rooms.length === 0)
  // A search goes over all chats: no row of folders then (docs/folders.md „Die Leiste“).
  const browsing = !scope && query.trim() === ''
  const chosenFolder = folders.find((f) => f.id === folder)
  // „Alle Chats“ without any chat is the empty chat list (docs/connection.md), not an empty folder.
  const emptyFolder = !compact && browsing && sectionsOf === folder && empty && !(folder === 'all' && noRooms)
  const noHits = !searching || (current && hits.length === 0)
  const stillLoading = searching && !scope && !!results && results.chatsDone < results.chatsTotal

  function onSearchKey(e: KeyboardEvent<HTMLInputElement>) {
    if (e.key === 'Escape') clearSearch()
    else if (e.key === 'Backspace' && scope && e.currentTarget.value === '') setScope(null)
    else if ((e.key === 'ArrowDown' || e.key === 'ArrowUp') && !e.altKey && hits.length > 0) {
      e.preventDefault()
      moveHit(e.key === 'ArrowDown' ? 1 : -1)
    } else if (e.key === 'Enter') {
      // Nothing of the key reaches the message field of a chat that opens.
      e.preventDefault()
      const first = scope ? undefined : sections[0]?.rooms[0]
      if (chosen) openHit(chosen)
      else if (first) {
        void openRoom(first.token)
        setQuery('')
      } else if (hits[0]) openHit(hits[0])
    }
  }
  // Nothing to list yet (docs/connection.md „Leere Chatliste“): the circle in the middle
  // stands for the one in the header. `noRooms` is ahead of the list by one answer.
  const loadingList = empty && noRooms && !query && shown === 'connecting'

  return (
    <aside className="sidebar">
      <header className="sidebar-header">
        <OwnAvatar />
        <div className={`sidebar-title${shown === 'offline' ? ' two-line' : ''}`}>
          <h2>
            Chats
            {shown === 'connecting' && !loadingList && <ConnectingSpinner />}
          </h2>
          {shown === 'offline' && (
            <span className="connection-line">
              <ConnectingSpinner />
              Keine Verbindung
            </span>
          )}
        </div>
        <button
          className="icon-button"
          aria-label="Neue Nachricht"
          title={`Neue Nachricht (${navigator.platform.startsWith('Mac') ? '⌘' : 'Strg+'}N)`}
          onClick={openCompose}
        >
          <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" strokeLinecap="round">
            <path d="M12 4.5H6A1.5 1.5 0 0 0 4.5 6v12A1.5 1.5 0 0 0 6 19.5h12a1.5 1.5 0 0 0 1.5-1.5v-6" />
            <path d="M17.5 3.8l2.7 2.7-8.4 8.4-3.3.6.6-3.3z" />
          </svg>
        </button>
        <button
          className="icon-button"
          aria-label="Einstellungen"
          title={`Einstellungen (${navigator.platform.startsWith('Mac') ? '⌘' : 'Strg+'},)`}
          onClick={() => openSettings()}
        >
          <GearIcon />
        </button>
      </header>
      <div className="search">
        <div className="search-box">
          {scope && (
            <span className="search-scope">
              <span className="ellipsis">in {rooms.find((r) => r.token === scope.token)?.name ?? scope.name}</span>
              <button
                className="search-scope-clear"
                aria-label="In allen Chats suchen"
                title="In allen Chats suchen"
                onClick={() => {
                  setScope(null)
                  searchRef.current?.focus()
                }}
              >
                <svg viewBox="0 0 12 12" width="10" height="10" aria-hidden>
                  <path d="M2.5 2.5l7 7M9.5 2.5l-7 7" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" />
                </svg>
              </button>
            </span>
          )}
          <input
            ref={searchRef}
            className="search-field"
            placeholder="Suchen"
            aria-label={scope ? `In ${scope.name} suchen` : 'Suchen'}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            onKeyDown={onSearchKey}
          />
        </div>
      </div>
      {!compact && browsing && folders.length > 1 && <FolderBar folders={folders} chosen={folder} onChoose={onFolder} onMenu={onFolderMenu} />}
      <nav
        ref={listRef}
        id="chat-list"
        className="room-list"
        aria-label={scope ? 'Treffer' : 'Chats'}
        onScroll={(e) => {
          const el = e.currentTarget
          if (el.scrollHeight - el.scrollTop - el.clientHeight > 300) return
          if (rows.length < hits.length) setRowLimit(rowLimit + ROWS_STEP)
          else moreHits()
        }}
      >
        {/* With the mark „in {Chat}“ the list shows only the hits of that chat. */}
        {!scope &&
          sections.map((section) => (
            <div key={section.id} role="group" aria-label={section.title || undefined}>
              {/* A search and „Archiviert“ keep plain titles; nothing is collapsed there. */}
              {section.title &&
                (compact && browsing && section.id !== 'archived' ? (
                  <SectionHeader section={section} folder={folders.find((f) => f.id === section.id)} onMenu={onSectionMenu} />
                ) : (
                  <h3 className="list-section">{section.title}</h3>
                ))}
              {section.rooms.map((room) => (
                <RoomItem
                  key={`${section.id}:${room.token}`}
                  room={room}
                  section={section.id}
                  active={room.token === activeToken}
                  now={now}
                  onMenu={onRoomMenu}
                />
              ))}
            </div>
          ))}
        {scope && searching && current && results && (
          <p className="list-section hit-count" role="status">
            {hitCount(results.total)}
          </p>
        )}
        {hits.length > 0 && (
          <div role="group" aria-label={scope ? undefined : 'Nachrichten'}>
            {!scope && <h3 className="list-section">Nachrichten</h3>}
            {rows.map((hit) => (
              <HitRow
                key={`${hit.token}:${hit.messageId}`}
                hit={hit}
                inChat={!!scope}
                active={chosen?.token === hit.token && chosen.messageId === hit.messageId}
                now={now}
                version={avatarVersions.get(hit.token)}
              />
            ))}
          </div>
        )}
        {stillLoading && (
          <p className="muted hits-loading" role="status">
            Ältere Nachrichten werden noch geladen ({results.chatsDone} von {results.chatsTotal} Chats)
          </p>
        )}
        {emptyFolder && (
          <div className="folder-empty">
            <p className="muted">{folder === 'unread' ? 'Keine ungelesenen Chats' : 'Keine Chats in diesem Ordner'}</p>
            {chosenFolder?.kind === 'custom' ? (
              <button className="pill-btn" onClick={() => editFolder(folder)}>
                Ordner bearbeiten
              </button>
            ) : (
              <button className="pill-btn" onClick={() => editFolder(null)}>
                Ordner-Einstellungen
              </button>
            )}
          </div>
        )}
        {!scope && empty && query && noHits && <p className="muted center pad">Keine Treffer</p>}
        {!scope && empty && !query && noRooms && connection === 'online' && <p className="muted center pad">Noch keine Chats</p>}
        {!scope && loadingList && <div className="spinner small quiet list-loading" role="status" aria-label="Verbinde …" />}
      </nav>
      {chatMenu && (
        <ChatMenu
          key={`${chatMenu.section}:${chatMenu.token}`}
          {...chatMenu}
          // The folder a chat can be taken out of: the chosen one, in the compact view the
          // one whose section the row stands in.
          folder={compact ? chatMenu.section : folder}
          foldersSupported={canManage}
          searching={!browsing}
          onClose={() => setChatMenu(null)}
        />
      )}
      {folderMenu && <FolderMenu key={folderMenu.folder.id} {...folderMenu} onClose={closeFolderMenu} />}
    </aside>
  )
}

/**
 * A message found by the search (docs/search.md „Trefferzeile“): picture and name of the
 * chat, or with the mark „in {Chat}“ of the sender; below it the excerpt with the search
 * words bold.
 */
const HitRow = memo(function HitRow({
  hit,
  inChat,
  active,
  now,
  version,
}: {
  hit: SearchHit
  inChat: boolean
  active: boolean
  now: number
  version?: string
}) {
  const row = useRef<HTMLButtonElement>(null)
  // The arrow keys of the search field move the choice: it stays in sight.
  useEffect(() => {
    if (active) row.current?.scrollIntoView({ block: 'nearest' })
  }, [active])
  const sender = hit.isOwn ? 'Du' : hit.actorName
  return (
    <button
      ref={row}
      className={`room hit${active ? ' active' : ''}`}
      onClick={() => openHit(hit)}
      aria-current={active}
      data-hit={hit.messageId}
      data-hit-token={hit.token}
    >
      {inChat ? (
        <Avatar name={hit.actorName} userId={hit.actorType === 'users' ? hit.actorId : undefined} />
      ) : (
        <Avatar name={hit.roomName} token={hit.token} version={version} />
      )}
      <div className="room-body">
        <div className="room-top">
          <span className="room-title">
            <span className="room-name">{inChat ? sender : hit.roomName}</span>
          </span>
          <span className="room-time">{listTime(hit.timestamp, now)}</span>
        </div>
        <div className="room-bottom">
          <span className="room-preview">
            {!inChat && hit.showActor && `${sender}: `}
            {hit.snippet.map((part, i) => (part.hit ? <strong key={i}>{part.text}</strong> : part.text))}
          </span>
        </div>
      </div>
    </button>
  )
})

/** „Arbeit, Ordner, 7 ungelesene Nachrichten, Erwähnung“ (docs/folders.md „Barrierefreiheit“). */
function folderLabel(f: FolderView): string {
  return [
    f.name,
    'Ordner',
    f.unread === 1 ? '1 ungelesene Nachricht' : f.unread > 0 ? `${f.unread} ungelesene Nachrichten` : '',
    f.unreadMention ? 'Erwähnung' : '',
    f.hasCall ? 'laufender Anruf' : '',
  ]
    .filter(Boolean)
    .join(', ')
}

/**
 * The row of folders between the search field and the chat list (docs/folders.md „Die
 * Leiste“): tabs in one line that scrolls sideways without a scroll bar. A click chooses,
 * ← → Pos1 Ende move the choice, a right click or the context-menu key opens the menu.
 */
function FolderBar({
  folders,
  chosen,
  onChoose,
  onMenu,
}: {
  folders: FolderView[]
  chosen: string
  onChoose: (id: string) => void
  onMenu: (folder: FolderView, x: number, y: number) => void
}) {
  const bar = useRef<HTMLDivElement>(null)
  // More folders than fit: the row fades out at the side where more follow.
  const [more, setMore] = useState({ start: false, end: false })
  const ids = folders.map((f) => f.id).join('\n')

  const measure = useCallback(() => {
    const el = bar.current
    if (!el) return
    const start = el.scrollLeft > 1
    const end = el.scrollLeft + el.clientWidth < el.scrollWidth - 1
    setMore((m) => (m.start === start && m.end === end ? m : { start, end }))
  }, [])

  useEffect(() => {
    const el = bar.current
    if (!el) return
    const observer = new ResizeObserver(measure)
    observer.observe(el)
    return () => observer.disconnect()
  }, [measure])

  // The chosen folder comes into view, in the middle where there is room on both sides.
  useLayoutEffect(() => {
    const el = bar.current
    const tab = el?.querySelector<HTMLElement>('[aria-selected="true"]')
    if (!el || !tab) return
    const left = tab.offsetLeft - (el.clientWidth - tab.offsetWidth) / 2
    const smooth = !window.matchMedia('(prefers-reduced-motion: reduce)').matches
    el.scrollTo({ left, behavior: smooth ? 'smooth' : 'auto' })
    measure()
  }, [chosen, ids, measure])

  function onKey(e: KeyboardEvent<HTMLButtonElement>, f: FolderView, i: number) {
    if (e.key === 'ContextMenu' || (e.shiftKey && e.key === 'F10')) {
      e.preventDefault()
      const r = e.currentTarget.getBoundingClientRect()
      onMenu(f, r.left, r.bottom + 4)
      return
    }
    if (e.altKey || e.ctrlKey || e.metaKey) return
    const to =
      e.key === 'ArrowRight' ? i + 1 : e.key === 'ArrowLeft' ? i - 1 : e.key === 'Home' ? 0 : e.key === 'End' ? folders.length - 1 : -1
    const next = folders[to]
    if (to < 0 || !next) return
    e.preventDefault()
    onChoose(next.id)
    bar.current?.querySelectorAll<HTMLElement>('[role="tab"]')[to]?.focus({ preventScroll: true })
  }

  return (
    <div
      ref={bar}
      className={`folder-bar${more.start ? ' more-start' : ''}${more.end ? ' more-end' : ''}`}
      role="tablist"
      aria-label="Ordner"
      onScroll={measure}
      // A mouse wheel turns up and down: here it moves the row sideways.
      onWheel={(e) => {
        if (Math.abs(e.deltaY) > Math.abs(e.deltaX)) e.currentTarget.scrollLeft += e.deltaY
      }}
    >
      {folders.map((f, i) => {
        const on = f.id === chosen
        return (
          <button
            key={f.id}
            role="tab"
            className={`folder-tab${on ? ' on' : ''}`}
            aria-selected={on}
            aria-controls="chat-list"
            aria-label={folderLabel(f)}
            aria-haspopup="menu"
            title={f.name}
            tabIndex={on ? 0 : -1}
            data-folder={f.id}
            onClick={() => onChoose(f.id)}
            onKeyDown={(e) => onKey(e, f, i)}
            onContextMenu={(e: MouseEvent<HTMLButtonElement>) => {
              e.preventDefault()
              // The context-menu key also ends up here (without a pointer position).
              if (e.clientX === 0 && e.clientY === 0) {
                const r = e.currentTarget.getBoundingClientRect()
                onMenu(f, r.left, r.bottom + 4)
              } else onMenu(f, e.clientX, e.clientY)
            }}
          >
            {/* The name in both weights: the tab keeps its width when it is chosen. */}
            <span className="folder-name" data-name={f.name}>
              <span>{f.name}</span>
            </span>
            {(f.hasCall || f.unreadMention || f.unread > 0) && (
              <span className="folder-indicators" aria-hidden>
                {f.hasCall && <span className="call-dot" />}
                {f.unreadMention && <span className="badge mention">@</span>}
                {f.unread > 0 && <span className={`badge${f.unreadQuiet ? ' quiet' : ''}`}>{f.unread > 99 ? '99+' : f.unread}</span>}
              </span>
            )}
          </button>
        )
      })}
    </div>
  )
}

/** Menu of a folder (docs/folders.md „Menü eines Ordners“); the focus goes back to its tab, in the compact view to the head of its section. */
function FolderMenu({
  folder,
  x,
  y,
  unread,
  section,
  onClose,
}: {
  folder: FolderView
  x: number
  y: number
  unread: boolean
  /** Opened at the head of this section (compact view): only its chats are marked as read. */
  section?: string
  onClose: () => void
}) {
  const [open, setOpen] = useState(true)
  const trigger = useRef(document.activeElement as HTMLElement | null)
  // Once the menu is gone the focus goes back to the tab (keyboard).
  useEffect(() => {
    if (open) return
    onClose()
    const t = trigger.current
    if (t?.isConnected && (document.activeElement === document.body || document.activeElement === null)) t.focus()
  }, [open, onClose])
  const items: MenuItem[] = []
  if (unread)
    items.push({
      label: 'Alle als gelesen markieren',
      icon: MenuIcons.read,
      onSelect: () =>
        void (section ? window.talk.markSectionRead(section) : window.talk.markFolderRead(folder.id))
          .catch(() => 'Keine Verbindung')
          .then((e) => e && toast(e)),
    })
  items.push(
    folder.kind === 'custom'
      ? { label: 'Ordner bearbeiten', icon: MenuIcons.edit, onSelect: () => editFolder(folder.id) }
      : { label: 'Ordner-Einstellungen', icon: MenuIcons.folder, onSelect: () => editFolder(null) },
  )
  return open ? <MessageMenu x={x} y={y} items={items} label={`Ordner-Menü ${folder.name}`} onClose={() => setOpen(false)} /> : null
}

/**
 * Head of a section of the compact view (docs/folders.md „Kompakte Ansicht am Desktop“): the
 * whole row opens and closes it, the arrow points down while it is open. No counter: a
 * collapsed section keeps its unread chats, chats with a call and the open chat. A right
 * click or the context-menu key opens the menu of the folder behind the section;
 * „Favoriten“ and „Chats“ have none.
 */
function SectionHeader({
  section,
  folder,
  onMenu,
}: {
  section: SectionView
  folder: FolderView | undefined
  onMenu: (section: SectionView, folder: FolderView, x: number, y: number) => void
}) {
  const label = [
    section.title,
    folder?.kind === 'custom' ? 'Ordner' : '',
    ...(section.collapsed
      ? ['eingeklappt', `${section.rooms.length} von ${section.total} ${section.total === 1 ? 'Chat' : 'Chats'} sichtbar`]
      : []),
  ]
    .filter(Boolean)
    .join(', ')
  const menuBelow = (el: HTMLElement) => {
    if (!folder) return
    const r = el.getBoundingClientRect()
    onMenu(section, folder, r.left + 14, r.bottom)
  }
  return (
    <h3 className="list-section section-head">
      <button
        className="section-toggle"
        aria-expanded={!section.collapsed}
        aria-label={label}
        data-section={section.id}
        onClick={() => toggleSection(section.id)}
        onContextMenu={(e: MouseEvent<HTMLButtonElement>) => {
          e.preventDefault()
          // The context-menu key also ends up here (without a pointer position).
          if (e.clientX === 0 && e.clientY === 0) menuBelow(e.currentTarget)
          else if (folder) onMenu(section, folder, e.clientX, e.clientY)
        }}
        onKeyDown={(e: KeyboardEvent<HTMLButtonElement>) => {
          if (e.key === 'ContextMenu' || (e.shiftKey && e.key === 'F10')) {
            e.preventDefault()
            menuBelow(e.currentTarget)
          }
        }}
      >
        <span className="ellipsis">{section.title}</span>
        <svg className={`chevron${section.collapsed ? '' : ' open'}`} viewBox="0 0 16 16" width="12" height="12" aria-hidden>
          <path fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" d="M6 3.5l4.5 4.5L6 12.5" />
        </svg>
      </button>
    </h3>
  )
}

/** docs/connection.md: small, thin and muted, next to a title. */
export function ConnectingSpinner() {
  return <span className="spinner tiny quiet" role="status" aria-label="Verbinde …" />
}

/** Current time, refreshed every `intervalMs` (relative times in the list). */
function useNow(intervalMs: number): number {
  const [now, setNow] = useState(Date.now)
  useEffect(() => {
    const id = setInterval(() => setNow(Date.now()), intervalMs)
    return () => clearInterval(id)
  }, [intervalMs])
  return now
}

const RoomItem = memo(function RoomItem({
  room,
  section,
  active,
  now,
  onMenu,
}: {
  room: RoomView
  /** The part of the list the row stands in: the chat menu takes a chat out of that folder. */
  section: string
  active: boolean
  now: number
  onMenu: (token: string, section: string, x: number, y: number) => void
}) {
  // Compact view (docs/compact-view.md): one line; time and preview stay for screen readers.
  const compact = useAppearance().layout === 'compact'
  const unread = room.unreadMessages > 0
  const muted = room.notificationLevel === 3
  // „Nur Erwähnungen“ and „Aus“: the number in grey, unless we were mentioned.
  const quiet = muted || (room.notificationLevel === 2 && !room.unreadMention)
  const last = room.lastMessage
  // docs/calls.md „Nach dem Anruf“: the card itself is in the chat.
  const recording = useRecordingNotices(room.token)[0]
  let prefix = ''
  let preview = ''
  if (last) {
    preview = withAttachment(last.text, last.attachment, last.location)
    if (!preview) preview = 'Nachricht gelöscht'
    else if (!last.isSystem && room.roomType !== 1 && room.roomType !== 6)
      prefix = `${last.isOwn ? 'Du' : last.author.split(' ')[0]}: `
  }
  return (
    <button
      className={`room${active ? ' active' : ''}${unread ? ' unread' : ''}`}
      onClick={() => void openRoom(room.token)}
      aria-current={active}
      aria-haspopup="menu"
      data-token={room.token}
      onContextMenu={(e: MouseEvent<HTMLButtonElement>) => {
        e.preventDefault()
        // The context-menu key also ends up here (without a pointer position).
        if (e.clientX === 0 && e.clientY === 0) {
          const r = e.currentTarget.getBoundingClientRect()
          onMenu(room.token, section, r.left + 24, r.top + r.height / 2)
        } else onMenu(room.token, section, e.clientX, e.clientY)
      }}
      onKeyDown={(e: KeyboardEvent<HTMLButtonElement>) => {
        if (e.key === 'ContextMenu' || (e.shiftKey && e.key === 'F10')) {
          e.preventDefault()
          const r = e.currentTarget.getBoundingClientRect()
          onMenu(room.token, section, r.left + 24, r.top + r.height / 2)
        }
      }}
    >
      <Avatar name={room.name} token={room.token} version={room.avatarVersion} size={compact ? 22 : undefined} status={room.status} />
      <div className="room-body">
        <div className="room-top">
          <span className="room-title">
            <span className="room-name">{room.name}</span>
            {muted && <BellOffIcon />}
          </span>
          <span className="room-time">{listTime(room.lastActivity, now)}</span>
        </div>
        <div className="room-bottom">
          <span className={`room-preview${last?.isSystem ? ' system' : ''}`}>
            {recording && <span className="room-recording">{recordingNoticeTitle(recording)} · </span>}
            {prefix && <span className="room-prefix">{prefix}</span>}
            {preview}
          </span>
          {(room.hasCall || unread || (compact && recording)) && (
            <span className="room-indicators">
              {room.hasCall && <span className="call-dot" title="Laufender Anruf" />}
              {compact && recording && <span className="recording-dot" title={recordingNoticeTitle(recording)} />}
              {unread && room.unreadMention && (
                <span className="badge mention" title="Erwähnt">
                  @
                </span>
              )}
              {unread && (
                <span className={`badge${quiet ? ' quiet' : ''}`} role={room.markedUnread ? 'img' : undefined} aria-label={room.markedUnread ? 'Als ungelesen markiert' : undefined}>
                  {room.markedUnread ? '' : room.unreadMessages > 99 ? '99+' : room.unreadMessages}
                </span>
              )}
            </span>
          )}
        </div>
      </div>
    </button>
  )
})

/** Alt+↑/↓ cycles through the conversations shown in the list. */
export function cycleRoom(delta: number): void {
  const { activeToken } = getState()
  const list = shownRooms()
  if (list.length === 0) return
  const i = list.findIndex((r) => r.token === activeToken)
  const next = list[(i + delta + list.length) % list.length] ?? list[0]
  void openRoom(next.token)
}

/** Small struck-through bell behind the name of a chat set to „Aus“. */
function BellOffIcon() {
  return (
    <svg className="muted-bell" viewBox="0 0 16 16" width="14" height="14" role="img" aria-label="stummgeschaltet">
      <path
        fill="none"
        stroke="currentColor"
        strokeWidth="1.4"
        strokeLinecap="round"
        strokeLinejoin="round"
        d="M4.5 10.5V7.5a3.5 3.5 0 0 1 6.2-2.2M11.5 7.5v3l1 1.5h-8M6.8 13.5a1.4 1.4 0 0 0 2.4 0M2.5 2.5l11 11"
      />
    </svg>
  )
}

/**
 * Chat menu (docs/settings.md): right click, context-menu key or Shift+F10 on a chat in the
 * list. Changes come back as `roomsChanged`, so the entries show the new state.
 */
function ChatMenu({
  token,
  folder: chosen,
  x,
  y,
  foldersSupported,
  searching,
  onClose,
}: {
  token: string
  /** The chosen folder, or in the compact view the id of the section the row stands in. */
  folder: string
  x: number
  y: number
  foldersSupported: boolean
  /** A search lists all chats and hides the row of folders: nothing to take a chat out of. */
  searching: boolean
  onClose: () => void
}) {
  const room = useStore((s) => s.rooms.find((r) => r.token === token) ?? null)
  // The own folders in the order of the row; it follows every `roomsChanged`.
  const all = useStore((s) => s.folders)
  const own = useMemo(() => all.filter((f) => f.kind === 'custom'), [all])
  const [menuOpen, setMenuOpen] = useState(true)
  const [naming, setNaming] = useState(false)
  const [busy, setBusy] = useState(false)
  const closeMenu = useCallback(() => setMenuOpen(false), [])
  const trigger = useRef(document.activeElement as HTMLElement | null)

  // The focus goes back to the chat row (keyboard).
  const close = useCallback(() => {
    onClose()
    const t = trigger.current
    if (t?.isConnected && (document.activeElement === document.body || document.activeElement === null)) t.focus()
  }, [onClose])

  useEffect(() => {
    if (!room || (!menuOpen && !naming)) close()
  }, [room, menuOpen, naming, close])

  if (!room) return null

  const report = (p: Promise<string | null>) => void p.catch(() => 'Keine Verbindung').then((e) => e && toast(e))
  const oneToOne = room.roomType === 1 || room.roomType === 5 || room.roomType === 6
  const muted = room.notificationLevel === 3
  const items: MenuItem[] = []
  // The order of Signal: read, pinned (here favourite), notifications, folders.
  items.push(
    room.unreadMessages > 0
      ? { label: 'Als gelesen markieren', icon: MenuIcons.read, onSelect: () => report(markRead(token)) }
      : { label: 'Als ungelesen markieren', icon: MenuIcons.unread, onSelect: () => report(markUnread(token)) },
  )
  items.push({
    icon: room.isFavorite ? MenuIcons.starOff : MenuIcons.star,
    label: room.isFavorite ? 'Aus Favoriten entfernen' : 'Zu Favoriten hinzufügen',
    onSelect: () => report(window.talk.setFavorite(token, !room.isFavorite)),
  })
  items.push({
    kind: 'submenu',
    label: 'Benachrichtigungen',
    icon: muted ? MenuIcons.bellOff : MenuIcons.bell,
    items: [
      ...LEVELS.filter((l) => !(oneToOne && l.level === 2)).map(
        (l): MenuItem => ({
          kind: 'radio',
          label: l.label,
          checked: room.notificationLevel === l.level,
          onSelect: () => {
            if (room.notificationLevel !== l.level) report(window.talk.setNotificationLevel(token, l.level))
          },
        }),
      ),
      // docs/do-not-disturb.md „Ausnahmen“
      ...(getState().dnd.importantSupported
        ? ([
            { kind: 'separator' },
            {
              kind: 'check',
              label: 'Auch bei „Nicht stören“',
              checked: room.isImportant,
              onSelect: () => report(window.talk.setImportant(token, !room.isImportant)),
            },
          ] satisfies MenuItem[])
        : []),
    ],
  })
  /** The own folders the chat is in right now: the menu stays open while the list follows. */
  const current = () => {
    const now = getState().rooms.find((r) => r.token === token)?.tagIds ?? room.tagIds
    return now.filter((id) => own.some((f) => f.id === id))
  }
  if (foldersSupported)
    items.push({
      kind: 'submenu',
      label: 'Zu Ordner hinzufügen',
      icon: MenuIcons.folderAdd,
      title: 'Ordner wählen',
      items: [
        ...own.map(
          (f): MenuItem => ({
            kind: 'check',
            label: f.name,
            checked: room.tagIds.includes(f.id),
            keepOpen: true,
            onSelect: () => {
              const ids = current()
              report(window.talk.setRoomFolders(token, ids.includes(f.id) ? ids.filter((id) => id !== f.id) : [...ids, f.id]))
            },
          }),
        ),
        ...(own.length > 0 ? [{ kind: 'separator' } as MenuItem] : []),
        { label: 'Ordner erstellen …', icon: MenuIcons.plus, onSelect: () => setNaming(true) },
      ],
    })
  // Only while an own folder is chosen, or the row stands in its section, and the chat is in it.
  if (!searching && own.some((f) => f.id === chosen) && room.tagIds.includes(chosen))
    items.push({
      label: 'Aus Ordner entfernen',
      icon: MenuIcons.folderRemove,
      onSelect: () => report(window.talk.setRoomFolders(token, current().filter((id) => id !== chosen))),
    })
  items.push({
    label: isGroupRoom(room) ? 'Gruppeneinstellungen' : 'Chat-Info',
    icon: isGroupRoom(room) ? MenuIcons.group : MenuIcons.info,
    onSelect: () => {
      void openRoom(token)
      openGroupInfo(token)
    },
  })

  async function create(name: string) {
    setBusy(true)
    const res = await window.talk.createFolder(name, [token]).catch(() => ({ id: null, error: 'Keine Verbindung' }))
    setBusy(false)
    if (res.error || !res.id) toast(res.error ?? 'Ordner konnte nicht erstellt werden')
    else setNaming(false)
  }

  return (
    <>
      {menuOpen && <MessageMenu x={x} y={y} items={items} label={`Chat-Menü ${room.name}`} onClose={closeMenu} />}
      {naming && (
        <NameDialog
          title="Ordner erstellen"
          initial=""
          confirm="Erstellen"
          busy={busy}
          onCancel={() => setNaming(false)}
          onConfirm={(name) => void create(name)}
        />
      )}
    </>
  )
}
