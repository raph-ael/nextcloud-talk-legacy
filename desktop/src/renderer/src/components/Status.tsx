import { lazy, Suspense, useEffect, useRef, useState } from 'react'
import type { OwnStatusView, StatusPreset } from '@shared/core'
import { useStore } from '../store'
import { toast } from '../call/store'

/** „Status“ (docs/status.md): the own message, laid out like Signal's „Info“. */

const EmojiPicker = lazy(() => import('./EmojiPicker').then((m) => ({ default: m.EmojiPicker })))

/** The server takes no more. */
const MAX = 80

const ENDS = [
  ['never', 'Nie'],
  ['m15', 'Nach 15 Minuten'],
  ['m30', 'Nach 30 Minuten'],
  ['h1', 'Nach 1 Stunde'],
  ['h4', 'Nach 4 Stunden'],
  ['day', 'Heute um Mitternacht'],
  ['week', 'Am Ende der Woche'],
] as const

/** Unix seconds; `day` and `week` end at midnight here, the week with Sunday. */
function endOf(key: string): number | null {
  const minutes = { m15: 15, m30: 30, h1: 60, h4: 240 }[key]
  if (minutes) return Math.floor(Date.now() / 1000) + minutes * 60
  if (key !== 'day' && key !== 'week') return null
  const d = new Date()
  const days = key === 'day' ? 1 : 8 - (d.getDay() || 7)
  d.setHours(0, 0, 0, 0)
  d.setDate(d.getDate() + days)
  return Math.floor(d.getTime() / 1000)
}

function endLabel(at: number): string {
  const d = new Date(at * 1000)
  const time = d.toLocaleTimeString('de-DE', { hour: 'numeric', minute: '2-digit' })
  const midnight = new Date()
  midnight.setHours(24, 0, 0, 0)
  if (d < midnight) return `Um ${time}`
  if (d.getTime() === midnight.getTime()) return 'Um Mitternacht'
  return `Am ${d.toLocaleDateString('de-DE', { day: 'numeric', month: 'numeric' })} um ${time}`
}

/** The value of the row „Status“ in the settings. */
export function statusLabel(s: OwnStatusView): string {
  return s.text || (s.kind === 'invisible' ? 'Offline angezeigt' : '')
}

export function StatusPage() {
  const status = useStore((s) => s.ownStatus)
  if (!status.supported) return <p className="settings-note">Dieser Server kennt keinen Status.</p>
  // A message of the server („In einem Anruf“) is not the user's to edit: the fields stay empty.
  const own = status.byServer ? { icon: '', message: '' } : { icon: status.icon, message: status.message }
  return (
    <>
      <MessageEditor key={`${own.icon}|${own.message}`} status={status} saved={own} />
      <Visibility status={status} />
    </>
  )
}

function MessageEditor({ status, saved }: { status: OwnStatusView; saved: { icon: string; message: string } }) {
  const [icon, setIcon] = useState(saved.icon)
  const [text, setText] = useState(saved.message)
  const [end, setEnd] = useState<string | null>(null)
  const [presets, setPresets] = useState<StatusPreset[]>([])
  const [picking, setPicking] = useState(false)
  const [busy, setBusy] = useState(false)
  const emoji = useRef<HTMLButtonElement>(null)
  const input = useRef<HTMLInputElement>(null)

  useEffect(() => {
    let alive = true
    void window.talk.statusPresets().then(
      (p) => alive && setPresets(p),
      () => {},
    )
    return () => {
      alive = false
    }
  }, [])

  const empty = !icon && !text.trim()
  const changed = icon !== saved.icon || text.trim() !== saved.message || (end !== null && !empty)
  const free = status.end === 'free'

  async function save() {
    if (!changed || busy) return
    setBusy(true)
    // Untouched „Löschen“: an edited message keeps its end.
    const at = end === null ? (status.byServer ? null : status.clearAt) : endOf(end)
    const error = await window.talk.setStatus(icon, text.trim(), at).catch(() => 'Keine Verbindung')
    setBusy(false)
    if (error) toast(error)
    else {
      setEnd(null)
      toast(empty ? 'Status gelöscht' : 'Status gespeichert')
    }
  }

  return (
    <section className="settings-section">
      <form
        className="status-edit"
        onSubmit={(e) => {
          e.preventDefault()
          void save()
        }}
      >
        <button
          ref={emoji}
          type="button"
          className="icon-button status-emoji"
          aria-label={icon ? `Emoji ${icon} ändern` : 'Emoji wählen'}
          title="Emoji wählen"
          aria-expanded={picking}
          onClick={() => setPicking(!picking)}
        >
          {icon || (
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
              <circle cx="12" cy="12" r="8.5" />
              <path d="M8.5 14c.8 1.3 2 2 3.5 2s2.7-.7 3.5-2M9.2 9.5v.6M14.8 9.5v.6" />
            </svg>
          )}
        </button>
        <input
          ref={input}
          className="status-input"
          value={text}
          maxLength={MAX}
          placeholder="Was machst du gerade?"
          aria-label="Statusmeldung"
          onChange={(e) => setText(e.target.value)}
        />
        {text.length > MAX / 2 && <span className="status-count">{MAX - text.length}</span>}
        {!empty && (
          <button
            type="button"
            className="icon-button"
            aria-label="Eingabe löschen"
            title="Eingabe löschen"
            onClick={() => {
              setIcon('')
              setText('')
              setEnd(null)
              input.current?.focus()
            }}
          >
            <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden stroke="currentColor" strokeWidth="2" strokeLinecap="round">
              <path d="M7 7l10 10M17 7L7 17" />
            </svg>
          </button>
        )}
        {picking && (
          <Suspense fallback={null}>
            <EmojiPicker
              anchor={emoji}
              onPick={(e) => {
                setIcon(e)
                setPicking(false)
                input.current?.focus()
              }}
              onClose={() => {
                setPicking(false)
                emoji.current?.focus()
              }}
            />
          </Suspense>
        )}
      </form>
      <div className="status-presets" role="group" aria-label="Vorschläge">
        {presets.map((p) => (
          <button
            key={p.icon + p.message}
            className="settings-row"
            onClick={() => {
              setIcon(p.icon)
              setText(p.message.slice(0, MAX))
              setEnd(p.end)
            }}
          >
            <span className="status-preset-icon" aria-hidden>
              {p.icon}
            </span>
            <span className="settings-text">{p.message}</span>
          </button>
        ))}
      </div>
      {free && !empty && (
        <label className="status-end">
          <span className="settings-text">Löschen</span>
          <select className="input" value={end ?? (status.clearAt && !status.byServer ? 'keep' : 'never')} onChange={(e) => setEnd(e.target.value)}>
            {status.clearAt && !status.byServer && end === null && (
              <option value="keep" disabled>
                {endLabel(status.clearAt)}
              </option>
            )}
            {ENDS.map(([key, label]) => (
              <option key={key} value={key}>
                {label}
              </option>
            ))}
          </select>
        </label>
      )}
      {!empty && status.end === 'dnd' && <p className="settings-note">Die Meldung wird gelöscht, wenn „Nicht stören“ endet.</p>}
      {changed && status.kind === 'dnd' && status.byServer === 'hours' && (
        <p className="settings-note">Speichern beendet „Nicht stören“ bis zum nächsten Feierabend.</p>
      )}
      {changed && status.byServer === 'absence' && (
        <p className="settings-note">Speichern beendet „Nicht stören“ und die Abwesenheit, die andere als deinen Status sehen.</p>
      )}
      <div className="status-actions">
        <button className="dialog-btn primary" disabled={!changed || busy} onClick={() => void save()}>
          Speichern
        </button>
      </div>
    </section>
  )
}

/** „Als offline anzeigen“, and a way out of a status that is stuck. */
function Visibility({ status }: { status: OwnStatusView }) {
  const [busy, setBusy] = useState(false)
  const on = status.kind === 'invisible'
  async function set(invisible: boolean) {
    setBusy(true)
    const error = await window.talk.setInvisible(invisible).catch(() => 'Keine Verbindung')
    setBusy(false)
    if (error) toast(error)
  }
  return (
    <section className="settings-section">
      {status.stuck && (
        <div className="settings-row">
          <span className="settings-text">
            <span>Du stehst fest auf „{status.kind === 'busy' ? 'Beschäftigt' : 'Abwesend'}“</span>
            <span className="person-sub wrap">In Nextcloud eingestellt oder nach einem Anruf stehen geblieben</span>
          </span>
          <button className="dialog-btn primary" disabled={busy} onClick={() => void set(false)}>
            Zurücksetzen
          </button>
        </div>
      )}
      <button className="settings-row" role="switch" aria-checked={on} disabled={busy} onClick={() => void set(!on)}>
        <span className="settings-text">
          <span>Als offline anzeigen</span>
          <span className="person-sub wrap">
            {status.kind === 'dnd'
              ? 'Beendet „Nicht stören“. Andere sehen nicht, dass du online bist'
              : 'Andere sehen nicht, dass du online bist. Benachrichtigungen kommen weiter'}
          </span>
        </span>
        <span className={`switch${on ? ' on' : ''}`} aria-hidden />
      </button>
      <p className="settings-note">
        Sonst sehen andere einen grünen Punkt, solange du am Rechner bist oder die App am Handy offen ist. Deine Statusmeldung sehen sie immer.
      </p>
    </section>
  )
}
