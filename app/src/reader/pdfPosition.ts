export const toLocation = (page: number) => String(page)

/** The page a saved location points to; page 1 when it is missing or makes no sense for this document. */
export function fromLocation(location: string | undefined, pageCount: number): number {
  if (!location || !/^\d+$/.test(location)) return 1
  const page = Number(location)
  return page >= 1 && page <= pageCount ? page : 1
}

export const toProgress = (page: number, pageCount: number) => (pageCount > 0 ? page / pageCount : 0)

const MAX_CANVAS_PIXELS = 12_000_000 // phones refuse to draw canvases much bigger than this

/** The scale to draw a page at: the screen's density, but never a canvas too big to draw. */
export function renderScale(pageWidth: number, pageHeight: number, cssWidth: number, dpr: number): number {
  const wanted = (cssWidth * dpr) / pageWidth
  const most = Math.sqrt(MAX_CANVAS_PIXELS / (pageWidth * pageHeight))
  return Math.min(wanted, most)
}
