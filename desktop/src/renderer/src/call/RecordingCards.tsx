// Recordings of the user that nobody else sees yet (docs/calls.md „Nach dem Anruf“): one
// card per recording, at the top of its chat.

import { useState } from 'react'
import type { RecordingNotice } from '@shared/core'
import { FilePlayer } from '../components/Voice'
import { CallPage, isVideo, OpenVideo } from '../components/CallCard'
import { noticeAction, useNoticeBusy, useRecordingNotices } from './recordings'
import { errorText, toast } from './store'

export function RecordingCards({ token }: { token: string }) {
  const items = useRecordingNotices(token)
  const [all, setAll] = useState(false)
  if (items.length === 0) return null
  const more = all ? 0 : items.length - 1
  return (
    <div className="rec-cards" role="region" aria-label="Aufnahmen">
      {(all ? items : items.slice(0, 1)).map((n) => (
        <Card key={n.id} n={n} />
      ))}
      {items.length > 1 && (
        <button className="link-btn" onClick={() => setAll(!all)}>
          {all ? 'Weniger anzeigen' : more === 1 ? '1 weitere Aufnahme' : `${more} weitere Aufnahmen`}
        </button>
      )}
    </div>
  )
}

function Card({ n }: { n: RecordingNotice }) {
  const busy = useNoticeBusy(n.id)
  const [page, setPage] = useState(false)
  const run = (share: boolean) => () =>
    void noticeAction(n.id, share).then((err) => {
      if (err) toast(errorText(err))
      else if (!share && n.canShare) toast('Die Aufnahme bleibt in deinen Nextcloud-Dateien, im Talk-Ordner unter „Recording“.')
    })
  const texts = n.hasTranscript || n.hasSummary
  const what = n.recording ? 'Aufnahme' : n.hasTranscript ? 'Transkript' : 'Zusammenfassung'
  if (!n.canShare) {
    return (
      <div className="rec-card">
        <div className="rec-card-head">
          <strong>{n.failure || 'Aufnahme'}</strong>
          {n.recorded && <span className="muted">Anruf vom {n.recorded}</span>}
        </div>
        <div className="rec-card-buttons">
          <button className="dialog-btn" onClick={run(false)} disabled={busy}>
            OK
          </button>
        </div>
      </div>
    )
  }
  return (
    <div className="rec-card">
      <div className="rec-card-head">
        <strong>{n.recorded ? `${what} vom ${n.recorded}` : what}</strong>
        <span className="muted">
          {n.textsPosted ? 'Die Aufnahme siehst nur du. Der Text steht schon im Chat.' : 'Nur du siehst sie.'}
          {n.failure && ` ${n.failure}.`}
        </span>
      </div>
      {n.recording && (isVideo(n.recording) ? <OpenVideo file={n.recording} /> : <FilePlayer file={n.recording} />)}
      <div className="rec-card-buttons">
        {texts && (
          <button className="link-btn" onClick={() => setPage(true)}>
            {n.hasTranscript ? 'Transkript' : 'Zusammenfassung'}
          </button>
        )}
        <button className="dialog-btn" onClick={run(false)} disabled={busy}>
          Nur für mich behalten
        </button>
        <button className="dialog-btn primary" onClick={run(true)} disabled={busy}>
          Für alle in den Chat stellen
        </button>
      </div>
      {page && (
        <CallPage
          title="Anruf"
          recorded={n.recorded}
          recording={n.recording}
          load={() => window.talk.recordingTexts(n.id)}
          onClose={() => setPage(false)}
        />
      )}
    </div>
  )
}
