// Icons of the menus (docs/settings.md „Menüs am Desktop“): 16 px, drawn for a 24 grid.

import type { ReactNode } from 'react'

const icon = (body: ReactNode) => (
  <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
    {body}
  </svg>
)

const BUBBLE = 'M12 4c-5 0-8.5 3.2-8.5 7.5 0 2 .8 3.8 2.2 5.1L5 20.5l4.3-1.6c.9.2 1.8.3 2.7.3 5 0 8.5-3.3 8.5-7.7'
const BELL = 'M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 2h-15zM10 21.3h4'
const FOLDER = 'M3.5 18V6.5h6l2 2.5h9v9a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 18z'
const STAR = 'M12 3.8l2.5 5.2 5.7.8-4.1 4 1 5.7-5.1-2.7-5.1 2.7 1-5.7-4.1-4 5.7-.8z'

export const MenuIcons = {
  read: icon(
    <>
      <path d="M12 4C7 4 3.5 7.2 3.5 11.5c0 2 .8 3.8 2.2 5.1L5 20.5l4.3-1.6c.9.2 1.8.3 2.7.3 5 0 8.5-3.3 8.5-7.7S17 4 12 4z" />
      <path d="M8.5 11.7l2.5 2.5 4.5-5" />
    </>,
  ),
  unread: icon(
    <>
      <path d={BUBBLE} />
      <circle cx="18.5" cy="5.5" r="3.5" fill="currentColor" stroke="none" />
    </>,
  ),
  star: icon(<path d={STAR} />),
  starOff: icon(
    <>
      <path d={STAR} />
      <path d="M4 3.5l16.5 17" />
    </>,
  ),
  bell: icon(<path d={BELL} />),
  bellOff: icon(
    <>
      <path d={BELL} />
      <path d="M4 3.5l16.5 17" />
    </>,
  ),
  folder: icon(<path d={FOLDER} />),
  folderAdd: icon(<path d={`${FOLDER}M12 11.5v5M9.5 14h5`} />),
  folderRemove: icon(<path d={`${FOLDER}M9.5 14h5`} />),
  info: icon(
    <>
      <circle cx="12" cy="12" r="8.5" />
      <path d="M12 11.2v5M12 7.8v.1" />
    </>,
  ),
  group: icon(
    <>
      <circle cx="9" cy="8.5" r="3.5" />
      <path d="M2.8 19.5c.4-3.6 2.8-5.5 6.2-5.5s5.8 1.9 6.2 5.5zM15.5 5.3a3.4 3.4 0 0 1 0 6.4M18 14.6c1.9.8 3 2.5 3.2 4.9" />
    </>,
  ),
  plus: icon(<path d="M12 5v14M5 12h14" />),
  reply: icon(<path d="M9.5 5.5L4 11l5.5 5.5M4.5 11H14c3.6 0 6 2.4 6 6v1.5" />),
  edit: icon(<path d="M4.5 19.5l1-4.2L16.3 4.5a1.8 1.8 0 0 1 2.5 0l.7.7a1.8 1.8 0 0 1 0 2.5L8.7 18.5zM14 7l3 3" />),
  copy: icon(
    <>
      <rect x="8.5" y="8.5" width="11.5" height="11.5" rx="2.5" />
      <path d="M15.5 5.5A2 2 0 0 0 13.5 4H6.5A2.5 2.5 0 0 0 4 6.5v7a2 2 0 0 0 1.5 2" />
    </>,
  ),
  link: icon(<path d="M10 14a4 4 0 0 0 5.7 0l3.1-3.1a4 4 0 0 0-5.7-5.7L11.8 6.5M14 10a4 4 0 0 0-5.7 0l-3.1 3.1a4 4 0 0 0 5.7 5.7l1.3-1.3" />),
  browser: icon(<path d="M13.5 4.5h6v6M19 5l-8.5 8.5M17.5 14v4a1.5 1.5 0 0 1-1.5 1.5H6A1.5 1.5 0 0 1 4.5 18V8A1.5 1.5 0 0 1 6 6.5h4" />),
  image: icon(
    <>
      <rect x="3.5" y="4.5" width="17" height="15" rx="2.5" />
      <path d="M4 16.5l4.5-4.5 4 4 2.5-2.5 5 5" />
      <circle cx="15.5" cy="9" r="1" />
    </>,
  ),
  text: icon(<path d="M4.5 6.5h15M4.5 12h15M4.5 17.5h9" />),
  chat: icon(<path d="M12 4C7 4 3.5 7.2 3.5 11.5c0 2 .8 3.8 2.2 5.1L5 20.5l4.3-1.6c.9.2 1.8.3 2.7.3 5 0 8.5-3.3 8.5-7.7S17 4 12 4z" />),
  save: icon(<path d="M12 4v11M7 10.5l5 5 5-5M4.5 19.5h15" />),
  share: icon(<path d="M12 15V4M7 8.5l5-5 5 5M5 13v5a1.5 1.5 0 0 0 1.5 1.5h11A1.5 1.5 0 0 0 19 18v-5" />),
  send: icon(<path d="M4.5 4.5l16 7.5-16 7.5 2.5-7.5zM7 12h6" />),
  trash: icon(<path d="M4 6.5h16M9 6V4h6v2M6 6.5l1 13.5h10l1-13.5M10 10.5v5.5M14 10.5v5.5" />),
}
