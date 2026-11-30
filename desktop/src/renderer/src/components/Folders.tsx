// Page „Chat-Ordner“ of the settings (docs/folders.md). Esc goes back to the chats like on
// every settings page; inside a folder or „Chats auswählen“ it goes one step back.

import { useCallback, useEffect, useRef, useState } from 'react'
import type { FolderView } from '@shared/core'
import { closeSettings, editFolder, useStore } from '../store'
import { toast } from '../call/store'
import { ConfirmDialog, Modal } from './Modal'
import { Check, Chips, LoadError, PaneHeader, PersonRow, PlaceholderRows, PlusIcon, RoundIcon, useEscape } from './People'

/** A failed call (rejected promise) as the German text of the contract. */
const offline = () => 'Keine Verbindung'

/** „Chats auswählen“ for a new folder (`id` null) or an own one. */
interface Pick {
  id: string | null
  name: string
  initial: string[]
}

type Dialog = { kind: 'new'; name: string } | { kind: 'rename'; folder: FolderView } | { kind: 'delete'; folder: FolderView }

function chatCount(n: number): string {
  return n === 1 ? '1 Chat' : `${n} Chats`
}

export function Folders() {
  const rooms = useStore((s) => s.rooms)
  const composing = useStore((s) => s.composing)
  const account = useStore((s) => s.account?.id)
  // The own folder open for editing; the row above the chat list opens one too.
  const editing = useStore((s) => s.folderEdit)
  const [list, setList] = useState<FolderView[] | null>(null)
  const [supported, setSupported] = useState(false)
  const [failed, setFailed] = useState(false)
  const [pick, setPick] = useState<Pick | null>(null)
  const [dialog, setDialog] = useState<Dialog | null>(null)
  const [busy, setBusy] = useState(false)
  const pane = useRef<HTMLElement>(null)

  const load = useCallback(async () => {
    await Promise.all([window.talk.folderSettings(), window.talk.foldersSupported()]).then(
      ([l, ok]) => {
        setList(l)
        setSupported(ok)
        setFailed(false)
      },
      () => setFailed(true),
    )
  }, [])
  // Every change comes back as `roomsChanged`, so a new room list reloads the page.
  useEffect(() => void load(), [load, rooms])

  // Another account: its folders, nothing of the one before.
  const shownFor = useRef(account)
  useEffect(() => {
    if (shownFor.current === account) return
    shownFor.current = account
    setList(null)
    setPick(null)
    setDialog(null)
  }, [account])

  const folder = editing ? (list?.find((f) => f.id === editing && f.kind === 'custom') ?? null) : null
  // The folder is gone (deleted here or on another device): back to the page.
  useEffect(() => {
    if (!editing || list === null || folder) return
    editFolder(null)
    setPick((p) => (p?.id === editing ? null : p))
    setDialog((d) => (d && d.kind !== 'new' ? null : d))
  }, [editing, list, folder])

  useEscape(
    pane,
    () => {
      if (busy) return
      if (pick) back()
      else if (editing) editFolder(null)
      else closeSettings()
    },
    !composing,
  )

  const closeDialog = useCallback(() => {
    if (!busy) setDialog(null)
  }, [busy])

  /** Runs a change; on an error the toast shows it. Resolves to success. */
  async function run(action: () => Promise<string | null>): Promise<boolean> {
    setBusy(true)
    const error = await action().catch(offline)
    setBusy(false)
    if (error) toast(error)
    await load()
    return !error
  }

  function choose(f: FolderView) {
    const initial = rooms.filter((r) => !r.isArchived && r.tagIds.includes(f.id)).map((r) => r.token)
    setPick({ id: f.id, name: f.name, initial })
  }

  /** From „Chats auswählen“ back: a new folder returns to its name, an own one to its page. */
  function back() {
    if (pick?.id === null) setDialog({ kind: 'new', name: pick.name })
    setPick(null)
  }

  async function save(tokens: string[]) {
    if (!pick) return
    if (pick.id === null) {
      setBusy(true)
      const res = await window.talk.createFolder(pick.name, tokens).catch(() => ({ id: null, error: offline() }))
      setBusy(false)
      if (res.error || !res.id) {
        toast(res.error ?? 'Ordner konnte nicht erstellt werden')
        return
      }
      void load()
      setPick(null)
    } else {
      const id = pick.id
      if (await run(() => window.talk.setFolderRooms(id, tokens))) setPick(null)
    }
  }

  if (pick) {
    return (
      <section className="chat group-info" ref={pane}>
        <ChatPicker
          key={pick.id ?? 'new'}
          initial={pick.initial}
          action={pick.id === null ? 'Erstellen' : 'Speichern'}
          busy={busy}
          onBack={() => !busy && back()}
          onAction={(tokens) => void save(tokens)}
        />
      </section>
    )
  }

  const dialogs = (
    <>
      {dialog?.kind === 'new' && (
        <NameDialog
          title="Ordner erstellen"
          initial={dialog.name}
          confirm="Weiter"
          busy={false}
          onCancel={() => setDialog(null)}
          onConfirm={(name) => {
            setDialog(null)
            setPick({ id: null, name, initial: [] })
          }}
        />
      )}
      {dialog?.kind === 'rename' && (
        <NameDialog
          title="Ordner umbenennen"
          initial={dialog.folder.name}
          confirm="Speichern"
          busy={busy}
          onCancel={closeDialog}
          onConfirm={async (name) => {
            const f = dialog.folder
            if (name === f.name || (await run(() => window.talk.renameFolder(f.id, name)))) setDialog(null)
          }}
        />
      )}
      {dialog?.kind === 'delete' && (
        <ConfirmDialog
          title="Diesen Chat-Ordner löschen?"
          text="Die Chats bleiben erhalten."
          confirm="Löschen"
          danger
          busy={busy}
          onCancel={closeDialog}
          onConfirm={async () => {
            const f = dialog.folder
            if (await run(() => window.talk.deleteFolder(f.id))) setDialog(null)
          }}
        />
      )}
    </>
  )

  // Opened from the row above the chat list: the folder shows as soon as the list is there.
  if (editing && list === null && !failed) {
    return (
      <section className="chat group-info" ref={pane} aria-label="Ordner bearbeiten">
        <PaneHeader title="Ordner bearbeiten" onBack={() => editFolder(null)} />
        <div className="settings-scroll">
          <div className="settings">
            <section className="settings-section">
              <PlaceholderRows count={2} />
            </section>
          </div>
        </div>
      </section>
    )
  }

  // An own folder open for editing: its name, its chats, „Ordner löschen“.
  if (folder) {
    return (
      <section className="chat group-info" ref={pane} aria-label="Ordner bearbeiten">
        <PaneHeader title="Ordner bearbeiten" onBack={() => !busy && editFolder(null)} />
        <div className="settings-scroll">
          <div className="settings">
            <section className="settings-section">
              <button className="settings-row" disabled={busy} data-folder-row="name" onClick={() => setDialog({ kind: 'rename', folder })}>
                <span className="settings-text">
                  <span className="ellipsis">{folder.name}</span>
                  <span className="person-sub">Name ändern</span>
                </span>
              </button>
              <button className="settings-row" disabled={busy} data-folder-row="chats" onClick={() => choose(folder)}>
                <span className="settings-text">
                  <span>Chats auswählen</span>
                  <span className="person-sub">{chatCount(folder.chats)}</span>
                </span>
              </button>
            </section>
            <section className="settings-section">
              <button className="settings-row danger" disabled={busy} onClick={() => setDialog({ kind: 'delete', folder })}>
                <span className="settings-text">Ordner löschen</span>
              </button>
            </section>
          </div>
        </div>
        {dialogs}
      </section>
    )
  }

  const inRow = list?.filter((f) => f.enabled) ?? []
  const suggested = list?.filter((f) => !f.enabled) ?? []
  const own = inRow.filter((f) => f.kind === 'custom')

  return (
    <section className="chat group-info settings-page" ref={pane} aria-label="Chat-Ordner">
      <header className="pane-header settings-page-header">
        <h2>Chat-Ordner</h2>
      </header>
      <div className="settings-scroll">
        <div className="settings">
          <p className="settings-intro">Ordne deine Chats in Ordner und wechsle über der Chatliste zwischen ihnen.</p>
          <section className="settings-section" aria-labelledby="folders-in-row">
            <h3 className="settings-heading" id="folders-in-row">
              Ordner
            </h3>
            {supported && (
              <button className="person-row" onClick={() => setDialog({ kind: 'new', name: '' })}>
                <RoundIcon>
                  <PlusIcon />
                </RoundIcon>
                <span className="person-text">
                  <span className="person-name">Ordner erstellen</span>
                </span>
              </button>
            )}
            {failed && list === null ? (
              <LoadError text="Konnte nicht geladen werden" retry={() => void load()} />
            ) : list === null ? (
              <PlaceholderRows count={3} />
            ) : (
              inRow.map((f) =>
                f.kind === 'custom' ? (
                  <OwnRow
                    key={f.id}
                    folder={f}
                    first={f.id === own[0]?.id}
                    last={f.id === own[own.length - 1]?.id}
                    onOpen={() => editFolder(f.id)}
                    onMove={(offset) => (busy ? Promise.resolve(false) : run(() => window.talk.moveFolder(f.id, offset)))}
                  />
                ) : (
                  <BuiltInRow
                    key={f.id}
                    folder={f}
                    // „Alle Chats“ is always there.
                    action={f.kind === 'all' ? null : 'Entfernen'}
                    busy={busy}
                    onAction={() => void run(() => window.talk.setFolderEnabled(f.id, false))}
                  />
                ),
              )
            )}
          </section>
          {suggested.length > 0 && (
            <section className="settings-section" aria-labelledby="folders-suggested">
              <h3 className="settings-heading" id="folders-suggested">
                Vorgeschlagene Ordner
              </h3>
              {suggested.map((f) => (
                <BuiltInRow
                  key={f.id}
                  folder={f}
                  action="Hinzufügen"
                  busy={busy}
                  onAction={() => void run(() => window.talk.setFolderEnabled(f.id, true))}
                />
              ))}
            </section>
          )}
          {list !== null && !supported && <p className="settings-note">Eigene Ordner gibt es ab Nextcloud Talk 24.</p>}
        </div>
      </div>
      {dialogs}
    </section>
  )
}

/** „Alle Chats“ or a folder that fills itself: name, the hint below it, „Entfernen“ or „Hinzufügen“. */
function BuiltInRow({
  folder,
  action,
  busy,
  onAction,
}: {
  folder: FolderView
  action: 'Entfernen' | 'Hinzufügen' | null
  busy: boolean
  onAction: () => void
}) {
  return (
    <div className="settings-row static folder-row" data-folder={folder.id}>
      <span className="settings-text">
        <span className="ellipsis">{folder.name}</span>
        {folder.hint && <span className="person-sub wrap">{folder.hint}</span>}
      </span>
      {action && (
        <button className="pill-btn" disabled={busy} aria-label={`${folder.name} ${action === 'Entfernen' ? 'entfernen' : 'hinzufügen'}`} onClick={onAction}>
          {action}
        </button>
      )}
    </div>
  )
}

/** An own folder: name and „N Chats“, a click opens it for editing; ↑ ↓ move it among the own ones. */
function OwnRow({
  folder,
  first,
  last,
  onOpen,
  onMove,
}: {
  folder: FolderView
  first: boolean
  last: boolean
  onOpen: () => void
  onMove: (offset: number) => Promise<boolean>
}) {
  const up = useRef<HTMLButtonElement>(null)
  const down = useRef<HTMLButtonElement>(null)

  /** The focus stays on the arrow (or the other one at an end) while the row moves. */
  async function move(offset: number) {
    await onMove(offset)
    requestAnimationFrame(() => {
      const [same, other] = offset < 0 ? [up.current, down.current] : [down.current, up.current]
      ;(same && !same.disabled ? same : other)?.focus()
    })
  }

  return (
    <div className="folder-own-row" data-folder={folder.id}>
      <button className="settings-row" onClick={onOpen} title="Ordner bearbeiten">
        <span className="settings-text">
          <span className="ellipsis">{folder.name}</span>
          <span className="person-sub">{chatCount(folder.chats)}</span>
        </span>
      </button>
      <button
        ref={up}
        className="icon-button"
        aria-label={`${folder.name} nach oben`}
        title="Nach oben"
        disabled={first}
        onClick={() => void move(-1)}
      >
        <ArrowIcon up />
      </button>
      <button
        ref={down}
        className="icon-button"
        aria-label={`${folder.name} nach unten`}
        title="Nach unten"
        disabled={last}
        onClick={() => void move(1)}
      >
        <ArrowIcon />
      </button>
    </div>
  )
}

/** Name field for „Ordner erstellen“ and „Ordner umbenennen“ (also the chat menu); the action needs a name. */
export function NameDialog({
  title,
  initial,
  confirm,
  busy,
  onCancel,
  onConfirm,
}: {
  title: string
  initial: string
  confirm: string
  busy: boolean
  onCancel: () => void
  onConfirm: (name: string) => void
}) {
  const [name, setName] = useState(initial)
  const trimmed = name.trim()
  const submit = () => trimmed && !busy && onConfirm(trimmed)
  return (
    <Modal label={title} className="sheet" onClose={() => !busy && onCancel()}>
      <h2 className="dialog-title">{title}</h2>
      <label className="field">
        <span className="field-label">Name des Ordners</span>
        <input
          className="input"
          maxLength={250}
          value={name}
          disabled={busy}
          data-autofocus
          onChange={(e) => setName(e.target.value)}
          onKeyDown={(e) => e.key === 'Enter' && submit()}
        />
      </label>
      <div className="dialog-buttons">
        <button className="dialog-btn" onClick={onCancel} disabled={busy}>
          Abbrechen
        </button>
        <button className="dialog-btn primary" onClick={submit} disabled={busy || !trimmed}>
          {busy ? <span className="spinner tiny light" aria-label="Wird gespeichert" /> : confirm}
        </button>
      </div>
    </Modal>
  )
}

/**
 * „Chats auswählen“: search, chips of the chosen chats, all chats that are not archived with
 * a round check mark (like „Mitglieder hinzufügen“). Picking clears the search.
 */
function ChatPicker({
  initial,
  action,
  busy,
  onBack,
  onAction,
}: {
  initial: string[]
  action: string
  busy: boolean
  onBack: () => void
  onAction: (tokens: string[]) => void
}) {
  const rooms = useStore((s) => s.rooms)
  const [selected, setSelected] = useState<string[]>(initial)
  const [query, setQuery] = useState('')
  const field = useRef<HTMLInputElement>(null)
  const chosen = new Set(selected)
  const all = rooms.filter((r) => !r.isArchived)
  const q = query.trim().toLocaleLowerCase('de')
  const shown = q ? all.filter((r) => r.name.toLocaleLowerCase('de').includes(q)) : all
  const chips = selected
    .map((t) => all.find((r) => r.token === t))
    .filter((r) => r !== undefined)
    .map((r) => ({ id: r.token, name: r.name, token: r.token, avatarVersion: r.avatarVersion }))

  function toggle(token: string) {
    setSelected((s) => (s.includes(token) ? s.filter((t) => t !== token) : [...s, token]))
    setQuery('')
    field.current?.focus()
  }

  return (
    <>
      <PaneHeader title="Chats auswählen" onBack={onBack} />
      <div className="picker-pane">
        <div className="search">
          <input
            ref={field}
            className="input search-input"
            placeholder="Chat suchen"
            aria-label="Chat suchen"
            value={query}
            autoFocus
            disabled={busy}
            onChange={(e) => setQuery(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && shown[0]) toggle(shown[0].token)
              if (e.key === 'Backspace' && query === '' && selected.length > 0) setSelected((s) => s.slice(0, -1))
            }}
          />
        </div>
        <Chips items={chips} onRemove={toggle} />
        <div className="people-list">
          {shown.length === 0 ? (
            <p className="muted center pad">{q ? 'Keine Treffer' : 'Noch keine Chats'}</p>
          ) : (
            shown.map((r) => (
              <PersonRow
                key={r.token}
                name={r.name}
                token={r.token}
                avatarVersion={r.avatarVersion}
                label={`${r.name}, ${chosen.has(r.token) ? 'ausgewählt' : 'nicht ausgewählt'}`}
                onClick={() => toggle(r.token)}
                disabled={busy}
                trailing={<Check on={chosen.has(r.token)} />}
              />
            ))
          )}
        </div>
        <footer className="pane-footer">
          <button className="button-primary" onClick={() => onAction(selected)} disabled={busy}>
            {busy ? <span className="spinner tiny light" aria-label="Bitte warten" /> : action}
          </button>
        </footer>
      </div>
    </>
  )
}

function ArrowIcon({ up = false }: { up?: boolean }) {
  return (
    <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d={up ? 'M12 19V5M6 11l6-6 6 6' : 'M12 5v14M6 13l6 6 6-6'} />
    </svg>
  )
}
