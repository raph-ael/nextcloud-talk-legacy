import { useEffect, useRef, useState } from 'react'
import type { DndSchedule, DndView } from '@shared/core'
import { accountId, useStore } from '../store'
import { toast } from '../call/store'

/** „Nicht stören“ (docs/do-not-disturb.md). */

const time = (d: Date) => d.toLocaleTimeString('de-DE', { hour: 'numeric', minute: '2-digit' })

/** Midnight `days` days after today. */
function day(days: number): Date {
  const d = new Date()
  d.setHours(0, 0, 0, 0)
  d.setDate(d.getDate() + days)
  return d
}

/** „Aus“, „Bis 18:00“, „Bis morgen, 8:00“, „Bis zur Arbeitszeit“, „An“. */
export function dndLabel(dnd: DndView): string {
  if (!dnd.on) return 'Aus'
  if (dnd.until != null) {
    const d = new Date(dnd.until * 1000)
    if (d < day(1)) return `Bis ${time(d)}`
    if (d < day(2)) return `Bis morgen, ${time(d)}`
    return `Bis ${d.toLocaleDateString('de-DE', { day: 'numeric', month: 'numeric' })}, ${time(d)}`
  }
  return dnd.bySchedule ? 'Bis zur Arbeitszeit' : 'An'
}

/** The next 8:00: after midnight that is today. */
function morning(): { label: string; at: Date } {
  const today = new Date().getHours() < 8
  const at = day(today ? 0 : 1)
  at.setHours(8)
  return { label: today ? 'Bis 8:00' : 'Bis morgen, 8:00', at }
}

export function DndPage() {
  const dnd = useStore((s) => s.dnd)
  const account = useStore((s) => s.account?.id)
  const invisible = useStore((s) => s.ownStatus.kind === 'invisible')
  const [busy, setBusy] = useState(false)

  async function run(action: () => Promise<string | null>) {
    setBusy(true)
    const error = await action().catch(() => 'Keine Verbindung')
    setBusy(false)
    if (error) toast(error)
  }
  const until = (at: Date | null) => void run(() => window.talk.setDnd(at && Math.floor(at.getTime() / 1000)))
  const hours = (n: number) => new Date(Date.now() + n * 3_600_000)

  if (!dnd.supported) return <p className="settings-note">Dieser Server kennt keinen Status „Nicht stören“.</p>
  const next = morning()
  return (
    <>
      <section className="settings-section">
        <div className="settings-row" role="status">
          <span className="settings-text">
            <span>{dnd.on ? 'Nicht stören ist an' : 'Nicht stören ist aus'}</span>
            {dnd.on && (dnd.until != null || dnd.bySchedule) && <span className="person-sub wrap">{dndLabel(dnd)}</span>}
          </span>
          {dnd.on && (
            <button className="dialog-btn primary" disabled={busy} onClick={() => void run(() => window.talk.clearDnd())}>
              Ausschalten
            </button>
          )}
        </div>
        <h3 className="settings-heading">{dnd.on ? 'Dauer ändern' : 'Einschalten'}</h3>
        <button className="settings-row" disabled={busy} onClick={() => until(hours(1))}>
          1 Stunde
        </button>
        <button className="settings-row" disabled={busy} onClick={() => until(hours(4))}>
          4 Stunden
        </button>
        <button className="settings-row" disabled={busy} onClick={() => until(morning().at)}>
          {next.label}
        </button>
        <button className="settings-row" disabled={busy} onClick={() => until(null)}>
          Bis ich es ausschalte
        </button>
        <p className="settings-note">
          Keine Benachrichtigungen und keine Anrufe, auf allen Geräten. Andere sehen den Status „Nicht stören“.
          {dnd.importantSupported && ' Ausnahmen: Rechtsklick auf den Chat in der Liste, „Benachrichtigungen“.'}
          {invisible && ' „Als offline anzeigen“ endet damit.'}
        </p>
      </section>
      <Schedule key={account} />
    </>
  )
}

const DAYS = [
  ['MO', 'Mo', 'Montag'],
  ['TU', 'Di', 'Dienstag'],
  ['WE', 'Mi', 'Mittwoch'],
  ['TH', 'Do', 'Donnerstag'],
  ['FR', 'Fr', 'Freitag'],
  ['SA', 'Sa', 'Samstag'],
  ['SU', 'So', 'Sonntag'],
] as const

const clock = (m: number) => `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`

/** Minutes of „08:30“; null while the field is incomplete. */
function minutes(value: string): number | null {
  const m = /^(\d\d):(\d\d)/.exec(value)
  return m ? Number(m[1]) * 60 + Number(m[2]) : null
}

/** A time is typed digit by digit: saved when it rests, or when the field is left. */
const SAVE_DELAY = 900

/** „Nur in der Arbeitszeit benachrichtigen“: the working hours Nextcloud keeps. */
function Schedule() {
  const [plan, setPlan] = useState<DndSchedule | null>(null)
  const [failed, setFailed] = useState(false)
  const [from, setFrom] = useState('')
  const [to, setTo] = useState('')
  const owner = useRef(accountId())
  /** What the server has; a failed change goes back to it. */
  const saved = useRef<DndSchedule | null>(null)
  const queue = useRef<Promise<void>>(Promise.resolve())
  const seq = useRef(0)
  const pending = useRef<{ timer: number; plan: DndSchedule } | null>(null)

  function show(p: DndSchedule) {
    setPlan(p)
    setFrom(clock(p.hours.from))
    setTo(clock(p.hours.to))
  }

  function load() {
    setFailed(false)
    void window.talk.dndSchedule().then(
      (p) => {
        if (owner.current !== accountId()) return
        saved.current = p
        show(p)
      },
      () => setFailed(true),
    )
  }

  function save(p: DndSchedule) {
    const mine = ++seq.current
    queue.current = queue.current.then(async () => {
      // Only the newest one counts, and only for the account it was made for.
      if (mine !== seq.current || owner.current !== accountId()) return
      const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
      const error = await window.talk.setDndSchedule(p.on === true, p.hours, zone).catch(() => 'Keine Verbindung')
      if (!error) saved.current = p
      else {
        toast(error)
        if (mine === seq.current && saved.current) show(saved.current)
      }
    })
  }

  function flush() {
    if (!pending.current) return
    window.clearTimeout(pending.current.timer)
    const p = pending.current.plan
    pending.current = null
    save(p)
  }

  useEffect(() => {
    load()
    return flush
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  function change(p: DndSchedule) {
    if (pending.current) window.clearTimeout(pending.current.timer)
    pending.current = null
    setPlan(p)
    save(p)
  }

  function setTimes(nextFrom: string, nextTo: string) {
    setFrom(nextFrom)
    setTo(nextTo)
    if (pending.current) window.clearTimeout(pending.current.timer)
    pending.current = null
    const [a, b] = [minutes(nextFrom), minutes(nextTo)]
    if (!plan || a === null || b === null || a >= b) return
    const p = { ...plan, hours: { ...plan.hours, from: a, to: b } }
    setPlan(p)
    pending.current = { plan: p, timer: window.setTimeout(flush, SAVE_DELAY) }
  }

  if (failed)
    return (
      <section className="settings-section">
        <button className="settings-row center-row" onClick={load}>
          Arbeitszeit laden
        </button>
      </section>
    )

  const link = plan && (
    <a className="settings-row" href={plan.url} target="_blank" rel="noreferrer">
      <span className="settings-text">
        <span>Arbeitszeit in Nextcloud einstellen</span>
        {plan.custom && <span className="person-sub wrap">In Nextcloud eingestellt, mit genaueren Zeiten als hier möglich</span>}
      </span>
    </a>
  )
  if (plan && plan.on === null) return <section className="settings-section">{link}</section>

  const on = plan?.on === true
  const [a, b] = [minutes(from), minutes(to)]
  return (
    <section className="settings-section">
      <button className="settings-row" role="switch" aria-checked={on} disabled={!plan} onClick={() => plan && change({ ...plan, on: !on })}>
        <span className="settings-text">
          <span>Nur in der Arbeitszeit benachrichtigen</span>
          <span className="person-sub wrap">Außerhalb davon schaltet der Server „Nicht stören“ ein, mit ein paar Minuten Verzug</span>
        </span>
        <span className={`switch${on ? ' on' : ''}`} aria-hidden />
      </button>
      {plan && on && plan.custom && link}
      {plan && on && !plan.custom && (
        <>
          <div className="dnd-days" role="group" aria-label="Arbeitstage">
            {DAYS.map(([id, short, name]) => {
              const chosen = plan.hours.days.includes(id)
              return (
                <button
                  key={id}
                  className={`dnd-day${chosen ? ' on' : ''}`}
                  aria-label={name}
                  aria-pressed={chosen}
                  disabled={chosen && plan.hours.days.length === 1}
                  onClick={() => {
                    const days = DAYS.map((d) => d[0] as string).filter((d) => (d === id ? !chosen : plan.hours.days.includes(d)))
                    change({ ...plan, hours: { ...plan.hours, days } })
                  }}
                >
                  {short}
                </button>
              )
            })}
          </div>
          <div className="dnd-times" onBlur={flush}>
            <label>
              Von
              <input className="input" type="time" value={from} onChange={(e) => setTimes(e.target.value, to)} />
            </label>
            <label>
              Bis
              <input className="input" type="time" value={to} onChange={(e) => setTimes(from, e.target.value)} />
            </label>
          </div>
          {a !== null && b !== null && a >= b && (
            <p className="settings-note dnd-error" role="alert">
              „Von“ muss vor „Bis“ liegen.
            </p>
          )}
          <p className="settings-note">Diese Zeiten nutzt auch der Nextcloud-Kalender, wenn andere Termine mit dir planen.</p>
        </>
      )}
    </section>
  )
}

export const MoonIcon = ({ size = 20 }: { size?: number }) => (
  <svg viewBox="0 0 24 24" width={size} height={size} aria-hidden fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round">
    <path d="M19.5 14.5A8 8 0 0 1 9.5 4.5a8 8 0 1 0 10 10z" />
  </svg>
)

/** On the own avatar while „Nicht stören“ is on. */
export function DndMark() {
  const on = useStore((s) => s.dnd.on)
  if (!on) return null
  return (
    <span className="avatar-moon" aria-hidden>
      <svg viewBox="0 0 24 24" width="10" height="10">
        <path fill="currentColor" d="M20.5 15A9 9 0 0 1 9 3.5a9 9 0 1 0 11.5 11.5z" />
      </svg>
    </span>
  )
}
