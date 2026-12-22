import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
// The legacy build: the standard one needs functions that only iOS 26 and its contemporaries have.
import * as pdfjs from 'pdfjs-dist/legacy/build/pdf.mjs'
import type { PDFDocumentProxy, RenderTask } from 'pdfjs-dist'
import workerUrl from 'pdfjs-dist/legacy/build/pdf.worker.min.mjs?url'
import type { BookDetail } from '../../../shared/api'
import { useStatusBar } from '../ui/statusBar'
import { Sheet } from '../ui/Sheet'
import { fromLocation, renderScale, toLocation, toProgress } from './pdfPosition'
import { ReaderChrome } from './ReaderChrome'
import { ReaderError } from './ReaderError'
import { SettingsSheet } from './SettingsSheet'
import { THEMES, type ReaderSettings } from './settings'
import { useReadingPosition } from './useReadingPosition'

pdfjs.GlobalWorkerOptions.workerSrc = new URL(workerUrl, document.baseURI).href
const GAP = 8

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
  const [sheet, setSheet] = useState<null | 'settings' | 'pages'>(null)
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

  // Changing the size keeps the reader on the same page.
  const pageRef = useRef(page)
  pageRef.current = page
  useEffect(() => { if (started.current) scrollTo(pageRef.current) }, [zoom, fit]) // eslint-disable-line react-hooks/exhaustive-deps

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
      scrollTo(n)
      setSheet(null)
      setTyped('')
    }
  }

  const theme = THEMES[settings.theme]
  useStatusBar(theme.bg)
  if (failed) return <ReaderError bookId={book.id} message="No se puede abrir este libro" />
  return (
    <div className="reader" style={{ ['--r-bg' as any]: theme.bg, ['--r-fg' as any]: theme.fg }}>
      <div className="content">
        <div className="pdf" ref={scroller} onScroll={onScroll} onClick={() => setChrome(c => !c)}>
          {!doc && <div className="r-status"><p style={{ opacity: 0.6 }}>Abriendo…</p></div>}
          {doc && fit > 0 && Array.from({ length: count }, (_, i) => (
            <PdfPage key={i} doc={doc} n={i + 1} width={width} height={height} root={root} />
          ))}
        </div>
      </div>
      <ReaderChrome bookId={book.id} title={book.title} visible={chrome} label={count ? `Página ${page} de ${count}` : ''} fraction={toProgress(page, count)}
        onSeek={f => scrollTo(Math.max(1, Math.round(f * count)))} onToc={() => setSheet('pages')} onSettings={() => setSheet('settings')} />

      {sheet === 'settings' && <SettingsSheet kind="pdf" settings={settings} onChange={onSettings} onClose={() => setSheet(null)} zoom={zoom} onZoom={setZoom} />}

      {sheet === 'pages' && doc && (
        <Sheet title="Páginas" onClose={() => setSheet(null)}>
          <form onSubmit={goTyped} style={{ display: 'flex', gap: 8, alignItems: 'flex-end' }}>
            <label className="field" style={{ flex: 1, marginTop: 0 }}>{`Ir a página (1–${count})`}
              <input inputMode="numeric" pattern="[0-9]*" value={typed} onChange={e => setTyped(e.target.value)} />
            </label>
            <button className="btn small" style={{ height: 48 }}>Ir</button>
          </form>
          <Thumbs doc={doc} count={count} current={page} ratio={ratio} onPick={n => { scrollTo(n); setSheet(null) }} />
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
