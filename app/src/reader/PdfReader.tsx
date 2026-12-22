import { useCallback, useEffect, useLayoutEffect, useRef, useState, type FormEvent, type MouseEvent } from 'react'
// The legacy build: the standard one needs functions that only iOS 26 and its contemporaries have.
import * as pdfjs from 'pdfjs-dist/legacy/build/pdf.mjs'
import type { PDFDocumentProxy, RenderTask } from 'pdfjs-dist'
import workerUrl from 'pdfjs-dist/legacy/build/pdf.worker.min.mjs?url'
import type { BookDetail, Bookmark } from '../../../shared/api'
import { useStatusBar } from '../ui/statusBar'
import { Icon } from '../ui/Icon'
import { Sheet } from '../ui/Sheet'
import { toast } from '../ui/Toast'
import { addBookmark, loadBookmarks, removeBookmark } from './bookmarks'
import { BookmarkList } from './Marks'
import { bookmarkOn, fromLocation, renderScale, toLocation, toProgress } from './pdfPosition'
import { ReaderChrome } from './ReaderChrome'
import { ReaderError } from './ReaderError'
import { SettingsSheet } from './SettingsSheet'
import { resolveTheme, THEMES, type ReaderSettings } from './settings'
import { findIn, type Match } from './text'
import { useAwake, useDeviceDark } from './useDevice'
import { useReadingPosition } from './useReadingPosition'

pdfjs.GlobalWorkerOptions.workerSrc = new URL(workerUrl, document.baseURI).href
const GAP = 8
const ZOOM_MIN = 0.5, ZOOM_MAX = 4
const MAX_HITS = 200
interface Entry { label: string; depth: number; dest: any }

const flatten = (items: any[] | null | undefined, depth = 0): Entry[] =>
  (items ?? []).flatMap(i => [{ label: String(i.title ?? '').trim(), depth, dest: i.dest }, ...flatten(i.items, depth + 1)])

/** Draws one page onto a canvas while it is near the screen, and frees it when it is not. */
function PdfPage({ doc, n, width, height, root }: { doc: PDFDocumentProxy; n: number; width: number; height: number; root: HTMLElement | null }) {
  const box = useRef<HTMLDivElement>(null)
  const [near, setNear] = useState(false)

  useEffect(() => {
    const el = box.current
    if (!el) return
    const io = new IntersectionObserver(entries => setNear(entries.some(e => e.isIntersecting)), { root, rootMargin: '100% 0px' })
    io.observe(el)
    return () => io.disconnect()
  }, [root])

  useEffect(() => {
    const el = box.current
    if (!near || !el) return
    let task: RenderTask | null = null
    let live = true
    const canvas = document.createElement('canvas')
    void doc.getPage(n).then(page => {
      if (!live) return
      const base = page.getViewport({ scale: 1 })
      const dpr = Math.min(window.devicePixelRatio || 1, 2)
      const viewport = page.getViewport({ scale: renderScale(base.width, base.height, width, dpr) })
      canvas.width = Math.floor(viewport.width)
      canvas.height = Math.floor(viewport.height)
      el.replaceChildren(canvas)
      task = page.render({ canvasContext: canvas.getContext('2d')!, viewport, canvas } as any)
      task.promise.catch(() => {})
    }).catch(() => {})
    return () => {
      live = false
      task?.cancel()
      canvas.width = 0 // releases the bitmap right away on iOS
      el.replaceChildren()
    }
  }, [near, doc, n, width])

  return <div ref={box} className="pg" data-page={n} style={{ width, height }} />
}

/** A downloaded PDF as stored, or the address to read it from in pieces. */
export type PdfSource = { data: ArrayBuffer } | { url: string; headers: Record<string, string> }
interface Props { book: BookDetail; source: PdfSource; settings: ReaderSettings; onSettings(next: ReaderSettings): void }

export default function PdfReader({ book, source, settings, onSettings }: Props) {
  const scroller = useRef<HTMLDivElement>(null)
  const [root, setRoot] = useState<HTMLElement | null>(null)
  const [doc, setDoc] = useState<PDFDocumentProxy | null>(null)
  const [ratio, setRatio] = useState(1.414)
  const [failed, setFailed] = useState(false)
  const [fit, setFit] = useState(0)
  const [zoom, setZoom] = useState(1)
  const [page, setPage] = useState(1)
  const [chrome, setChrome] = useState(false)
  const [sheet, setSheet] = useState<null | 'settings' | 'pages' | 'search'>(null)
  const [tab, setTab] = useState<'toc' | 'pages' | 'marks'>('pages')
  const [toc, setToc] = useState<Entry[]>([])
  const [marks, setMarks] = useState<Bookmark[]>([])
  const [query, setQuery] = useState('')
  const [hits, setHits] = useState<(Match & { page: number })[] | null>(null)
  const [searching, setSearching] = useState(0)
  const [back, setBack] = useState<number | null>(null)
  useEffect(() => {
    if (back === null) return
    const t = setTimeout(() => setBack(null), 20_000)
    return () => clearTimeout(t)
  }, [back])
  const theme = resolveTheme(settings.theme, useDeviceDark())
  useAwake(settings.awake, page)
  useEffect(() => { void loadBookmarks(book.id).then(setMarks) }, [book.id])
  const [typed, setTyped] = useState('')
  const started = useRef(false)

  const count = doc?.numPages ?? 0
  const width = Math.max(120, Math.round(fit * zoom))
  const height = Math.round(width * ratio)

  const scrollTo = useCallback((n: number) => {
    const el = scroller.current
    if (el) el.scrollTop = (n - 1) * (height + GAP)
  }, [height])

  const { ready, initial, report } = useReadingPosition(book.id, {
    onUndo: p => scrollTo(fromLocation(p.location, count)),
  })

  useEffect(() => {
    let live = true
    // From the server, only the pages being read are fetched; a big scan never sits whole in memory.
    const task = 'data' in source
      ? pdfjs.getDocument({ data: source.data }) // handed over, not copied: it came fresh from storage
      : pdfjs.getDocument({
          url: new URL(source.url, document.baseURI).href, httpHeaders: source.headers,
          rangeChunkSize: 1 << 20, disableAutoFetch: true, disableStream: true,
        })
    void task.promise.then(async d => {
      const first = await d.getPage(1)
      const v = first.getViewport({ scale: 1 })
      if (!live) { void d.destroy(); return }
      setRatio(v.height / v.width)
      setDoc(d)
      const outline = flatten(await d.getOutline().catch(() => null))
      if (!live) return
      setToc(outline)
      if (outline.length) setTab('toc')
    }).catch(err => {
      console.error(err)
      if (live) setFailed(true)
    })
    return () => {
      live = false
      void task.destroy()
    }
  }, [source])

  useEffect(() => {
    const el = scroller.current
    if (!el) return
    setRoot(el)
    const measure = () => setFit(Math.min(el.clientWidth, 1100))
    measure()
    const ro = new ResizeObserver(measure)
    ro.observe(el)
    return () => ro.disconnect()
  }, [doc])

  // Open on the saved page once the layout is known.
  useEffect(() => {
    if (!doc || !ready || !fit || started.current) return
    const first = fromLocation(initial?.location, doc.numPages)
    setPage(first)
    requestAnimationFrame(() => {
      scrollTo(first)
      requestAnimationFrame(() => { started.current = true })
    })
  }, [doc, ready, fit, initial, scrollTo])

  const pageRef = useRef(page)
  pageRef.current = page

  // Changing the size keeps the same spot of the page under the same spot of the screen:
  // where the fingers are when pinching, the middle otherwise.
  const focus = useRef<{ x: number; y: number } | null>(null)
  const drawn = useRef({ width, height })
  useLayoutEffect(() => {
    const el = scroller.current, was = drawn.current
    drawn.current = { width, height }
    if (!el || !started.current || (was.width === width && was.height === height)) return
    const at = focus.current ?? { x: el.clientWidth / 2, y: el.clientHeight / 2 }
    focus.current = null
    const y = (el.scrollTop + at.y) / (was.height + GAP)
    const left = Math.max(0, (el.clientWidth - was.width) / 2)
    const x = (el.scrollLeft + at.x - left) / was.width
    el.scrollTop = y * (height + GAP) - at.y
    el.scrollLeft = x * width + Math.max(0, (el.clientWidth - width) / 2) - at.x
  }, [width, height])

  // Two fingers enlarge the page. While they move the page is only stretched; it is drawn anew when they lift.
  const zoomRef = useRef(zoom)
  zoomRef.current = zoom
  useEffect(() => {
    const el = scroller.current
    const sheetOfPages = el?.firstElementChild as HTMLElement | null
    if (!el || !sheetOfPages || !doc) return
    let from: { d: number; x: number; y: number; k: number } | null = null
    const measure = (t: TouchList) => ({ d: Math.hypot(t[0].clientX - t[1].clientX, t[0].clientY - t[1].clientY), x: (t[0].clientX + t[1].clientX) / 2, y: (t[0].clientY + t[1].clientY) / 2 })
    const start = (e: TouchEvent) => {
      if (e.touches.length !== 2) return
      from = { ...measure(e.touches), k: 1 }
      sheetOfPages.style.transformOrigin = `${el.scrollLeft + from.x}px ${el.scrollTop + from.y}px`
    }
    const move = (e: TouchEvent) => {
      if (!from || e.touches.length !== 2) return
      e.preventDefault()
      from.k = Math.min(ZOOM_MAX / zoomRef.current, Math.max(ZOOM_MIN / zoomRef.current, measure(e.touches).d / (from.d || 1)))
      sheetOfPages.style.transform = `scale(${from.k})`
    }
    const end = () => {
      if (!from) return
      sheetOfPages.style.transform = ''
      if (Math.abs(from.k - 1) > 0.02) {
        focus.current = { x: from.x, y: from.y }
        setZoom(Math.round(zoomRef.current * from.k * 100) / 100)
      }
      from = null
    }
    el.addEventListener('touchstart', start, { passive: true })
    el.addEventListener('touchmove', move, { passive: false })
    el.addEventListener('touchend', end)
    el.addEventListener('touchcancel', end)
    return () => {
      el.removeEventListener('touchstart', start)
      el.removeEventListener('touchmove', move)
      el.removeEventListener('touchend', end)
      el.removeEventListener('touchcancel', end)
    }
  }, [doc, fit > 0]) // eslint-disable-line react-hooks/exhaustive-deps

  // One tap shows the bars; two in a row enlarge that spot, or go back to the full width.
  const tap = useRef<ReturnType<typeof setTimeout>>()
  useEffect(() => () => clearTimeout(tap.current), [])
  function onTap(e: MouseEvent) {
    clearTimeout(tap.current)
    if (e.detail === 2) {
      focus.current = { x: e.clientX, y: e.clientY }
      setZoom(z => (z > 1.05 ? 1 : 2))
      return
    }
    tap.current = setTimeout(() => setChrome(c => !c), 260)
  }

  function jump(n: number) {
    if (n !== pageRef.current) setBack(b => b ?? pageRef.current)
    setSheet(null)
    setChrome(false)
    scrollTo(n)
  }
  async function openEntry(dest: any) {
    try {
      const d = typeof dest === 'string' ? await doc!.getDestination(dest) : dest
      const n = typeof d?.[0] === 'number' ? d[0] + 1 : (await doc!.getPageIndex(d![0])) + 1
      jump(n)
    } catch { toast('Esa entrada del índice no lleva a ninguna página') }
  }

  const here = bookmarkOn(marks, page, count)
  async function removeMark(m: Bookmark) {
    await removeBookmark(m.id)
    setMarks(list => list.filter(x => x.id !== m.id))
  }
  async function toggleBookmark() {
    if (here) { await removeMark(here); toast('Marcador quitado'); return }
    const b = await addBookmark(book.id, toLocation(page), `Página ${page}`)
    setMarks(list => [...list, b])
    toast('Marcador añadido')
  }

  const searchTurn = useRef(0)
  useEffect(() => () => { searchTurn.current++ }, [])
  async function search(e: FormEvent) {
    e.preventDefault()
    if (!doc || !query.trim()) return
    const mine = ++searchTurn.current
    const found: (Match & { page: number })[] = []
    setHits(null)
    for (let n = 1; n <= doc.numPages && found.length < MAX_HITS; n++) {
      if (mine !== searchTurn.current) return
      if (n % 5 === 1) setSearching(n)
      try {
        const content = await (await doc.getPage(n)).getTextContent()
        const text = content.items.map((i: any) => (i.str ?? '') + (i.hasEOL ? ' ' : '')).join('')
        found.push(...findIn(text, query).map(m => ({ ...m, page: n })))
      } catch { /* a page that cannot be read has nothing to find */ }
    }
    if (mine !== searchTurn.current) return
    setSearching(0)
    setHits(found.slice(0, MAX_HITS))
  }

  function onScroll() {
    const el = scroller.current
    if (!el || !started.current || !count) return
    const n = Math.min(count, Math.max(1, Math.floor((el.scrollTop + el.clientHeight * 0.4) / (height + GAP)) + 1))
    if (n !== pageRef.current) {
      setPage(n)
      void report(toLocation(n), toProgress(n, count))
    }
  }

  function goTyped(e: FormEvent) {
    e.preventDefault()
    const n = Number(typed)
    if (Number.isInteger(n) && n >= 1 && n <= count) {
      jump(n)
      setTyped('')
    }
  }

  const colors = THEMES[theme]
  useStatusBar(colors.bg)
  const tint = !settings.pdfTint || theme === 'claro' ? undefined : theme === 'sepia' ? 'sepia' : 'dark'
  if (failed) return <ReaderError bookId={book.id} message="No se puede abrir este libro" />
  return (
    <div className={`reader ${chrome ? 'with-chrome' : ''}`} style={{ ['--r-bg' as any]: colors.bg, ['--r-fg' as any]: colors.fg }}>
      <div className="content">
        <div className="pdf" ref={scroller} data-tint={tint} onScroll={onScroll} onClick={onTap}>
          <div className="pages" style={{ width: Math.max(width, fit) }}>
            {doc && fit > 0 && Array.from({ length: count }, (_, i) => (
              <PdfPage key={i} doc={doc} n={i + 1} width={width} height={height} root={root} />
            ))}
          </div>
        </div>
        {!doc && <div className="r-status"><p style={{ opacity: 0.6 }}>Abriendo…</p></div>}
      </div>
      {settings.brightness < 1 && <div className="dim" style={{ opacity: 1 - settings.brightness }} />}
      {back !== null && back !== page && (
        <div className="return">
          <button type="button" onClick={() => { scrollTo(back); setBack(null) }}>Volver a la página {back}</button>
          <button type="button" aria-label="Quedarse aquí" onClick={() => setBack(null)}><Icon name="close" size={18} /></button>
        </div>
      )}
      <ReaderChrome bookId={book.id} title={book.title} visible={chrome} label={count ? `Página ${page} de ${count}` : ''} fraction={toProgress(page, count)}
        bookmarked={!!here} onBookmark={() => void toggleBookmark()} onSearch={() => setSheet('search')}
        onSeek={f => { setBack(b => b ?? page); scrollTo(Math.max(1, Math.round(f * count))) }} onToc={() => setSheet('pages')} onSettings={() => setSheet('settings')} />

      {sheet === 'settings' && <SettingsSheet kind="pdf" settings={settings} onChange={onSettings} onClose={() => setSheet(null)} zoom={zoom} onZoom={setZoom} />}

      {sheet === 'pages' && doc && (
        <Sheet title="Índice" onClose={() => setSheet(null)}>
          <div className="mini-seg" style={{ marginTop: 4, marginBottom: 12 }}>
            <button type="button" style={{ flex: 1 }} aria-pressed={tab === 'toc'} onClick={() => setTab('toc')}>Capítulos</button>
            <button type="button" style={{ flex: 1 }} aria-pressed={tab === 'pages'} onClick={() => setTab('pages')}>Páginas</button>
            <button type="button" style={{ flex: 1 }} aria-pressed={tab === 'marks'} onClick={() => setTab('marks')}>Marcadores</button>
          </div>
          {tab === 'toc' && (toc.length ? (
            <ul className="toc">
              {toc.map((t, i) => <li key={i} className={t.depth ? 'sub' : ''}><button type="button" onClick={() => void openEntry(t.dest)}>{t.label || 'Sin título'}</button></li>)}
            </ul>
          ) : <p className="empty">Este PDF no trae índice</p>)}
          {tab === 'marks' && <BookmarkList marks={marks.filter(m => !m.color)} onGo={m => jump(fromLocation(m.location, count))} onRemove={m => void removeMark(m)} />}
          {tab === 'pages' && (
            <>
              <form onSubmit={goTyped} style={{ display: 'flex', gap: 8, alignItems: 'flex-end' }}>
                <label className="field" style={{ flex: 1, marginTop: 0 }}>{`Ir a página (1–${count})`}
                  <input inputMode="numeric" pattern="[0-9]*" value={typed} onChange={e => setTyped(e.target.value)} />
                </label>
                <button className="btn small" style={{ height: 48 }}>Ir</button>
              </form>
              <Thumbs doc={doc} count={count} current={page} ratio={ratio} onPick={jump} />
            </>
          )}
        </Sheet>
      )}

      {sheet === 'search' && (
        <Sheet title="Buscar en el libro" onClose={() => { searchTurn.current++; setSearching(0); setSheet(null) }}>
          <form onSubmit={search} className="search" style={{ marginTop: 4 }}>
            <Icon name="search" size={20} />
            <input type="search" aria-label="Texto que buscar" value={query} onChange={e => setQuery(e.target.value)} autoFocus enterKeyHint="search" />
          </form>
          {searching > 0 && <p className="small muted" style={{ marginTop: 14 }}>Buscando… página {searching} de {count}</p>}
          {hits && hits.length === 0 && <p className="empty">Nada con «{query.trim()}». Si las páginas son fotos escaneadas, no se puede buscar en ellas.</p>}
          {hits && hits.length > 0 && (
            <ul className="toc">
              {hits.map((h, i) => <li key={i}><button type="button" onClick={() => jump(h.page)}><span>…{h.pre}<mark>{h.match}</mark>{h.post}…</span><span className="muted small">{h.page}</span></button></li>)}
            </ul>
          )}
        </Sheet>
      )}
    </div>
  )
}

function Thumbs({ doc, count, current, ratio, onPick }: { doc: PDFDocumentProxy; count: number; current: number; ratio: number; onPick(n: number): void }) {
  const [root, setRoot] = useState<HTMLElement | null>(null)
  const grid = useRef<HTMLDivElement>(null)
  useEffect(() => {
    setRoot(grid.current?.closest('.sheet') as HTMLElement | null)
    grid.current?.querySelector('[aria-current="true"]')?.scrollIntoView({ block: 'center' })
  }, [])
  return (
    <div className="thumbs" ref={grid}>
      {Array.from({ length: count }, (_, i) => (
        <button key={i} type="button" aria-current={i + 1 === current} aria-label={`Página ${i + 1}`} onClick={() => onPick(i + 1)}>
          <span className="ph" style={{ aspectRatio: `1 / ${ratio}` }}>{root && <PdfPage doc={doc} n={i + 1} width={84} height={Math.round(84 * ratio)} root={root} />}</span>
          {i + 1}
        </button>
      ))}
    </div>
  )
}
