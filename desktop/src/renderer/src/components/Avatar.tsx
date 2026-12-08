import { useState } from 'react'
import type { RoomView, StatusView } from '@shared/core'
import { colorFor, initials } from '../format'
import { useStore } from '../store'

interface Props {
  name: string
  size?: number
  /** Room token: loads the server-rendered conversation avatar. */
  token?: string
  version?: string
  /** Nextcloud user id: loads the user's avatar (call participants). */
  userId?: string
  /** Another account than the one shown (a call, the account menu). */
  account?: string
  /** The sign at the lower right (docs/status.md). */
  status?: StatusView | null
}

/**
 * Tokens of „Notizen an mich“, for the newest list of chats. `hasCustomAvatar` says nothing
 * here: the server sets an emoji picture when it creates the chat and reports it as custom.
 */
let notesOf: RoomView[] | null = null
let notesTokens = new Set<string>()

function isNotes(rooms: RoomView[], token: string): boolean {
  if (rooms !== notesOf) {
    notesOf = rooms
    notesTokens = new Set(rooms.filter((r) => r.roomType === 6).map((r) => r.token))
  }
  return notesTokens.has(token)
}

/** Diameter of the sign for an avatar of this size. */
const dotSize = (size: number) => (size >= 64 ? 16 : size >= 40 ? 12 : size >= 30 ? 10 : 8)

/** Online, away, busy or „Nicht stören“; cut out of the picture, so it fits every background. */
export function Avatar({ status, ...props }: Props) {
  if (!status || status.kind === 'offline') return <Picture {...props} />
  const size = props.size ?? 48
  const d = dotSize(size) + (status.kind === 'dnd' ? 3 : 0)
  const inset = size >= 64 ? 3 : size >= 40 ? 0 : -1
  const at = `calc(100% - ${inset + d / 2}px)`
  const cut = `radial-gradient(circle at ${at} ${at}, transparent ${d / 2 + 1.5}px, #000 ${d / 2 + 2}px)`
  return (
    <span className="avatar-with-status" style={{ width: size, height: size }}>
      <span className="avatar-cut" style={{ maskImage: cut }}>
        <Picture {...props} />
      </span>
      <svg className={`status-dot ${status.kind}`} style={{ right: inset, bottom: inset }} viewBox="0 0 12 12" width={d} height={d} role="img" aria-label={status.label}>
        <title>{status.label}</title>
        {status.kind === 'away' ? <circle cx="6" cy="6" r="4.6" fill="none" stroke="currentColor" strokeWidth="2.8" /> : <circle cx="6" cy="6" r="6" fill="currentColor" />}
        {status.kind === 'busy' && <path d="M3.4 6h5.2" stroke="#fff" strokeWidth="1.8" strokeLinecap="round" />}
        {status.kind === 'dnd' && <path className="status-moon" transform="translate(1.6 0.6) scale(0.82)" d="M9.4 7.4A3.9 3.9 0 0 1 4.6 2.6a3.9 3.9 0 1 0 4.8 4.8z" />}
      </svg>
    </span>
  )
}

function Picture({ name, size = 48, token, version = '', userId, account }: Omit<Props, 'status'>) {
  const [failed, setFailed] = useState(false)
  // „Notizen an mich“ gets its own picture instead of the server's (docs/chat.md). The list
  // of chats is the one of the account shown: a token of another account is left alone.
  const notes = useStore(
    (s) => !!token && (!account || account === s.account?.id) && isNotes(s.rooms, token),
  )
  const style = { width: size, height: size, fontSize: size * 0.4 }
  const src = token
    ? window.talk.avatarUrl(token, version, account)
    : userId
      ? window.talk.userAvatarUrl(userId, account)
      : null
  // Another picture (another account): try it, even if the one before failed.
  const [shownSrc, setShownSrc] = useState(src)
  if (shownSrc !== src) {
    setShownSrc(src)
    setFailed(false)
  }
  if (notes) {
    return (
      <div className="avatar avatar-notes" style={style} aria-hidden>
        <svg
          viewBox="0 0 24 24"
          width={size / 2}
          height={size / 2}
          fill="none"
          stroke="currentColor"
          strokeWidth={1.8}
          strokeLinecap="round"
          strokeLinejoin="round"
        >
          <rect x="5" y="3.5" width="14" height="17" rx="2.5" />
          <path d="M8.5 8.5h7M8.5 12h7M8.5 15.5h4" />
        </svg>
      </div>
    )
  }
  if (src && !failed) {
    return (
      <img
        className="avatar"
        style={style}
        src={src}
        alt=""
        draggable={false}
        onError={() => setFailed(true)}
      />
    )
  }
  return (
    <div className="avatar avatar-initials" style={{ ...style, background: colorFor(name) }} aria-hidden>
      {initials(name)}
    </div>
  )
}
