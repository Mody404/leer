export const toLocation = (page: number) => String(page)

/** The page a saved location points to; page 1 when it is missing or makes no sense for this document. */
export function fromLocation(location: string | undefined, pageCount: number): number {
  const page = location ? pageIn(location) : 1
  return Number.isInteger(page) && page >= 1 && page <= pageCount ? page : 1
}

/** A highlight made in the iPhone app is JSON: its page, and which characters of it. */
function pageIn(location: string): number {
  if (/^\d+$/.test(location)) return Number(location)
  if (!location.startsWith('{')) return 1
  try {
    const page = JSON.parse(location).page
    return typeof page === 'number' ? page : 1
  } catch { return 1 }
}

/** The bookmark of a page. Highlights have a colour and are not bookmarks: the button must not remove them. */
export const bookmarkOn = <M extends { location: string; color?: unknown }>(marks: M[], page: number, pageCount: number): M | undefined =>
  marks.find(m => !m.color && fromLocation(m.location, pageCount) === page)

export const toProgress = (page: number, pageCount: number) => (pageCount > 0 ? page / pageCount : 0)

const MAX_CANVAS_PIXELS = 12_000_000 // phones refuse to draw canvases much bigger than this

/** The scale to draw a page at: the screen's density, but never a canvas too big to draw. */
export function renderScale(pageWidth: number, pageHeight: number, cssWidth: number, dpr: number): number {
  const wanted = (cssWidth * dpr) / pageWidth
  const most = Math.sqrt(MAX_CANVAS_PIXELS / (pageWidth * pageHeight))
  return Math.min(wanted, most)
}
