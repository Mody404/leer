const PATHS = {
  home: <path d="M4 10.5l8-6.5 8 6.5V20h-5.5v-5.5h-5V20H4z" />,
  library: <><rect x="4" y="4" width="4" height="16" rx="1" /><rect x="10" y="4" width="4" height="16" rx="1" /><path d="M16.5 6.5l3.5 13" /></>,
  download: <path d="M12 4v11M7.5 11l4.5 4.5 4.5-4.5M5 20h14" />,
  chart: <path d="M5 20V11M12 20V5M19 20v-6" />,
  user: <><circle cx="12" cy="8.5" r="3.5" /><path d="M5 20c.8-3.5 3.5-5.5 7-5.5s6.2 2 7 5.5" /></>,
  back: <path d="M15 5l-7 7 7 7" />,
  forward: <path d="M9 5l7 7-7 7" />,
  search: <><circle cx="11" cy="11" r="6.5" /><path d="M16 16l4.5 4.5" /></>,
  list: <path d="M5 7h14M5 12h14M5 17h9" />,
  bookmark: <path d="M7 4h10v16l-5-4-5 4z" />,
  book: <path d="M12 6.5C10.5 5 8 4.5 4 4.5v13c4 0 6.5.5 8 2 1.5-1.5 4-2 8-2v-13c-4 0-6.5.5-8 2zM12 6.5v13" />,
  filter: <><path d="M4 7h10M18 7h2M4 17h2M10 17h10" /><circle cx="16" cy="7" r="2" /><circle cx="8" cy="17" r="2" /></>,
  file: <><path d="M7 3.5h7l4 4V20.5H7z" /><path d="M14 3.5v4h4" /></>,
  disk: <><ellipse cx="12" cy="6.5" rx="7" ry="3" /><path d="M5 6.5v11c0 1.7 3.1 3 7 3s7-1.3 7-3v-11M5 12c0 1.7 3.1 3 7 3s7-1.3 7-3" /></>,
  check: <><circle cx="12" cy="12" r="8.5" /><path d="M8.5 12.3l2.5 2.5 4.5-5" /></>,
  type: <path d="M4 18l4.5-12 4.5 12M5.5 14h6M15 18l3-8 3 8M16 15.5h4" />,
  sun: <><circle cx="12" cy="12" r="4" /><path d="M12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6l1.4 1.4M17 17l1.4 1.4M5.6 18.4L7 17M17 7l1.4-1.4" /></>,
  page: <><rect x="5" y="4" width="14" height="16" rx="2" /><path d="M12 4v16" /></>,
  plus: <path d="M12 5v14M5 12h14" />,
  trash: <path d="M5 7h14M10 7V4.5h4V7M7 7l1 13h8l1-13" />,
  close: <path d="M6 6l12 12M18 6L6 18" />,
  lines: <path d="M5 8h14M5 12h14M5 16h14" />,
  margin: <><rect x="4" y="4" width="16" height="16" rx="2" /><path d="M9 4v16M15 4v16" /></>,
  pen: <path d="M5 19l1-4L16.5 4.500l3 3L9 18zM5 19l4-1" />,
  note: <><path d="M5 4.500h14v10l-5 5H5z" /><path d="M19 14.500h-5v5M8.500 9h7M8.500 12.500h4" /></>,
  copy: <><rect x="8.500" y="8.500" width="11" height="11.500" rx="2" /><path d="M15.500 8.500V6a2 2 0 0 0-2-2H6.500a2 2 0 0 0-2 2v7.500a2 2 0 0 0 2 2h2" /></>,
  speaker: <path d="M4.500 9.500v5h3.500l4.500 4v-13L8 9.500zM15.500 9a4 4 0 0 1 0 6M18 6.500a7.500 7.500 0 0 1 0 11" />,
  play: <path d="M8 5.500v13l10.500-6.500z" />,
  pause: <path d="M8.500 5.500v13M15.500 5.500v13" />,
  timer: <><circle cx="12" cy="13" r="7.500" /><path d="M12 9v4l2.500 2M9.500 3h5" /></>,
  zoom: <path d="M9 4H4v5M15 4h5v5M9 20H4v-5M15 20h5v-5" />,
  share: <path d="M12 15V4M8 7.500L12 3.500l4 4M6 11.500H5v8.500h14v-8.500h-1" />,
  moon: <path d="M19.500 14.500A8 8 0 0 1 9.500 4.500a8 8 0 1 0 10 10z" />,
  settings: <path d="M5 8h6M15 8h4M5 16h3M12 16h7M13 5.5v5M10 13.5v5" />,
} as const

export type IconName = keyof typeof PATHS

export function Icon({ name, size = 22 }: { name: IconName; size?: number }) {
  return (
    <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor"
      strokeWidth={1.6} strokeLinecap="round" strokeLinejoin="round" style={{ flexShrink: 0 }}>
      {PATHS[name]}
    </svg>
  )
}
