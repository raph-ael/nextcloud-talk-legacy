// A recorded call in the chat (docs/calls.md „Anruf im Chat“) and the page with its texts.

import { useEffect, useState, type ReactNode } from 'react'
import type { CallTexts, FileAttachment } from '@shared/core'
import type { UiMessage } from '../store'
import { errorText } from '../call/store'
import { Markdown } from './Markdown'
import { Modal } from './Modal'
import { FilePlayer } from './Voice'

export function isVideo(f: FileAttachment): boolean {
  return f.mimetype.startsWith('video/')
}

/** A video opens in Nextcloud. */
export function OpenVideo({ file }: { file: FileAttachment }) {
  return (
    <button className="link-btn" onClick={() => window.open(file.link, '_blank')}>
      Video ansehen
    </button>
  )
}

export function CallCard({ msg }: { msg: UiMessage }) {
  const call = msg.call!
  const [page, setPage] = useState(false)
  const [loaded, setLoaded] = useState('')
  // Posted as a file: its first lines belong on the card as well.
  const fetchSummary = call.hasSummary && !call.summary
  useEffect(() => {
    if (!fetchSummary) return
    let alive = true
    window.talk
      .callTexts(msg.token, msg.id)
      .then((t) => alive && setLoaded(t.summary))
      .catch(() => undefined)
    return () => {
      alive = false
    }
  }, [fetchSummary, msg.token, msg.id])
  const summary = call.summary || loaded
  const texts = call.hasTranscript || call.hasSummary
  return (
    <>
      <div className="call-card-title">
        <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true">
          <path
            fill="currentColor"
            d="M6.6 10.8a15 15 0 0 0 6.6 6.6l2.2-2.2c.3-.3.7-.4 1-.2 1.1.4 2.3.6 3.6.6.6 0 1 .4 1 1V20c0 .6-.4 1-1 1A17 17 0 0 1 3 4c0-.6.4-1 1-1h3.5c.6 0 1 .4 1 1 0 1.3.2 2.5.6 3.6.1.3 0 .7-.2 1z"
          />
        </svg>
        <strong>{call.title}</strong>
      </div>
      {call.recorded && <div className="call-card-date">{call.recorded}</div>}
      {summary && (
        <div className="call-card-summary" onClick={() => setPage(true)}>
          <Markdown text={summary} />
        </div>
      )}
      {call.recording && (isVideo(call.recording) ? <OpenVideo file={call.recording} /> : <FilePlayer file={call.recording} />)}
      {texts && (
        <button className="link-btn" onClick={() => setPage(true)}>
          {call.hasTranscript ? 'Transkript' : 'Ganze Zusammenfassung'}
        </button>
      )}
      {page && (
        <CallPage
          title={call.title}
          recorded={call.recorded}
          recording={call.recording}
          load={() => window.talk.callTexts(msg.token, msg.id)}
          onClose={() => setPage(false)}
        />
      )}
    </>
  )
}

/** Player, summary and the whole transcript of a call. */
export function CallPage({
  title,
  recorded,
  recording: known,
  loadRecording,
  load,
  onClose,
  children,
}: {
  title: string
  recorded: string
  recording?: FileAttachment | null
  /** When there may be a recording that is not known yet. */
  loadRecording?: () => Promise<FileAttachment | null>
  load: () => Promise<CallTexts>
  onClose: () => void
  children?: ReactNode
}) {
  const [found, setFound] = useState<FileAttachment | null>(null)
  const recording = known ?? found
  const [texts, setTexts] = useState<CallTexts | null>(null)
  const [error, setError] = useState('')
  useEffect(() => {
    let alive = true
    load()
      .then((t) => alive && setTexts(t))
      .catch((e) => alive && setError(errorText(e)))
    loadRecording?.()
      .then((f) => alive && setFound(f))
      .catch(() => undefined)
    return () => {
      alive = false
    }
    // Loaded once, when the page opens.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return (
    <Modal label={title} className="call-page" onClose={onClose}>
      <header className="call-page-head">
        <div>
          <h2 className="dialog-title">{title}</h2>
          {recorded && <span className="muted">{recorded}</span>}
        </div>
        <button className="dialog-btn" onClick={onClose}>
          Schließen
        </button>
      </header>
      <div className="call-page-body" tabIndex={0} data-autofocus>
        {recording && (isVideo(recording) ? <OpenVideo file={recording} /> : <FilePlayer file={recording} />)}
        {children}
        {!texts && !error && <div className="spinner" />}
        {error && <p className="muted">{error}</p>}
        {texts?.summary && <Section title="Zusammenfassung" text={texts.summary} markdown />}
        {texts?.transcript && <Section title="Transkript" text={texts.transcript} />}
      </div>
    </Modal>
  )
}

function Section({ title, text, markdown }: { title: string; text: string; markdown?: boolean }) {
  const [copied, setCopied] = useState(false)
  return (
    <section>
      <div className="call-page-section">
        <h3>{title}</h3>
        <button className="link-btn" onClick={() => void navigator.clipboard.writeText(text).then(() => setCopied(true))}>
          {copied ? 'Kopiert' : 'Kopieren'}
        </button>
      </div>
      <div className="call-page-text">{markdown ? <Markdown text={text} /> : text}</div>
    </section>
  )
}
