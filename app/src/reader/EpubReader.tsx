import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import literata from '@fontsource-variable/literata/files/literata-latin-wght-normal.woff2?url'
import literataExt from '@fontsource-variable/literata/files/literata-latin-ext-wght-normal.woff2?url'
import literataItalic from '@fontsource-variable/literata/files/literata-latin-wght-italic.woff2?url'
import literataItalicExt from '@fontsource-variable/literata/files/literata-latin-ext-wght-italic.woff2?url'
import type { BookDetail, Bookmark } from '../../../shared/api'
import { useStatusBar } from '../ui/statusBar'
import { percent } from '../ui/format'
import { Icon } from '../ui/Icon'
import { Sheet } from '../ui/Sheet'
import { toast } from '../ui/Toast'
import '../vendor/foliate-js/view.js'
import { addBookmark, loadBookmarks, removeBookmark } from './bookmarks'
import { ReaderChrome } from './ReaderChrome'
import { ReaderError } from './ReaderError'
import { SettingsSheet } from './SettingsSheet'
import { THEMES, type ReaderSettings } from './settings'
import { useReadingPosition } from './useReadingPosition'

interface TocItem { label: string; href: string; subitems?: TocItem[] }
interface Hit { cfi: string; pre: string; match: string; post: string; label?: string }
interface FoliateView extends HTMLElement {
  open(file: File): Promise<void>
  init(o: { lastLocation?: string; showTextStart?: boolean }): Promise<void>
  goTo(target: string): Promise<unknown>
  goToFraction(fraction: number): Promise<void>
  goLeft(): void
  goRight(): void
  search(o: { query: string }): AsyncGenerator<any>
  clearSearch(): void
  close?(): void
  renderer: HTMLElement & { setStyles?(css: string): void }
  book: { toc?: TocItem[] }
}

const abs = (url: string) => new URL(url, document.baseURI).href

function bookCss(s: ReaderSettings): string {
  const t = THEMES[s.theme]
  const face = (family: string, url: string, style: string) =>
    `@font-face { font-family: '${family}'; src: url('${abs(url)}') format('woff2'); font-weight: 200 900; font-style: ${style}; font-display: swap; }`
  return `
    ${face('Leer Literata', literata, 'normal')} ${face('Leer Literata Ext', literataExt, 'normal')}
    ${face('Leer Literata', literataItalic, 'italic')} ${face('Leer Literata Ext', literataItalicExt, 'italic')}
    html { font-size: ${s.fontSize}px !important;
      line-height: ${s.lineHeight} !important; -webkit-hyphens: auto; hyphens: auto; -webkit-text-size-adjust: none; text-size-adjust: none; }
    html, body { color: ${t.fg} !important; background: transparent !important; }
    body * { color: inherit !important; background-color: transparent !important; }
    a:any-link, a:any-link * { color: ${t.link} !important; }
    p, li, blockquote, dd, div { line-height: inherit !important; }
    ${s.font === 'literata' ? `html, body, p, li, blockquote, dd, div, span, td { font-family: 'Leer Literata', 'Leer Literata Ext', Georgia, serif !important; }` : ''}
    img, svg, video { max-width: 100% !important; }
    ::selection { background: rgba(92, 105, 85, .3); }
  `
}

function apply(view: FoliateView, s: ReaderSettings) {
  const r = view.renderer
  if (!r) return
  r.setAttribute('flow', s.flow === 'desplazar' ? 'scrolled' : 'paginated')
  r.setAttribute('gap', `${Math.max(2, Math.round(s.margin / 4))}%`)
  r.setAttribute('margin', '36px')
  r.setAttribute('max-inline-size', '720px')
  r.setAttribute('max-column-count', '2')
  r.setStyles?.(bookCss(s))
}

function flatten(items: TocItem[] | undefined, depth = 0): { label: string; href: string; depth: number }[] {
  return (items ?? []).flatMap(i => [{ label: (i.label ?? '').trim(), href: i.href, depth }, ...flatten(i.subitems, depth + 1)])
}

interface Props { book: BookDetail; file: Blob; settings: ReaderSettings; onSettings(next: ReaderSettings): void }

export default function EpubReader({ book, file, settings, onSettings }: Props) {
  const host = useRef<HTMLDivElement>(null)
  const viewRef = useRef<FoliateView | null>(null)
  const settingsRef = useRef(settings)
  const chromeRef = useRef(false)
  const [chrome, setChromeState] = useState(false)
  const [where, setWhere] = useState({ fraction: 0, label: '', cfi: '' })
  const [failed, setFailed] = useState(false)
  const [loading, setLoading] = useState(true)
  const [sheet, setSheet] = useState<null | 'settings' | 'toc' | 'search'>(null)
  const [tab, setTab] = useState<'toc' | 'marks'>('toc')
  const [toc, setToc] = useState<{ label: string; href: string; depth: number }[]>([])
  const [marks, setMarks] = useState<Bookmark[]>([])
  const [query, setQuery] = useState('')
  const [hits, setHits] = useState<Hit[] | null>(null)
  const [searching, setSearching] = useState(false)

  const setChrome = useCallback((v: boolean | ((c: boolean) => boolean)) => {
    const next = typeof v === 'function' ? v(chromeRef.current) : v
    chromeRef.current = next
    setChromeState(next)
  }, [])

  const go = useCallback((p: { location: string; progress: number }) => {
    const view = viewRef.current
    if (!view) return
    void Promise.resolve(p.location ? view.goTo(p.location) : view.goToFraction(p.progress)).catch(() => view.goToFraction(p.progress))
  }, [])
  const pos = useReadingPosition(book.id, { onUndo: go })
  const { ready, initial, report } = pos

  useEffect(() => { void loadBookmarks(book.id).then(setMarks) }, [book.id])

  useEffect(() => {
    if (!ready || !host.current) return
    let live = true
    let started = false
    const view = document.createElement('foliate-view') as FoliateView
    host.current.append(view)
    viewRef.current = view

    const turn = (dir: 'left' | 'right') => (dir === 'left' ? view.goLeft() : view.goRight())
    const onKey = (e: KeyboardEvent) => {
      if (e.target instanceof HTMLInputElement || e.metaKey || e.ctrlKey || e.altKey) return
      if (e.key === 'ArrowLeft' || e.key === 'PageUp') turn('left')
      else if (e.key === 'ArrowRight' || e.key === 'PageDown' || e.key === ' ') turn('right')
      else return
      e.preventDefault()
    }
    window.addEventListener('keydown', onKey)

    view.addEventListener('relocate', e => {
      const d = (e as CustomEvent).detail ?? {}
      const fraction = typeof d.fraction === 'number' ? d.fraction : 0
      setWhere({ fraction, label: d.tocItem?.label?.trim() ?? '', cfi: d.cfi ?? '' })
      // The move that opens the book is not reading; everything after it is.
      if (started && d.cfi) void report(d.cfi, fraction)
    })
    view.addEventListener('load', e => {
      const doc = (e as CustomEvent).detail?.doc as Document | undefined
      if (!doc) return
      doc.addEventListener('keydown', onKey)
      doc.addEventListener('click', (ev: MouseEvent) => {
        const target = ev.target as Element | null
        if (target?.closest?.('a[href]')) return
        if (doc.getSelection()?.toString()) return
        if (chromeRef.current) { setChrome(false); return }
        const frame = doc.defaultView?.frameElement?.getBoundingClientRect()
        const x = (frame?.left ?? 0) + ev.clientX
        const w = window.innerWidth
        const paged = settingsRef.current.flow === 'paginas'
        // The first 20 px are left to the system's back gesture.
        if (paged && x > 20 && x < w * 0.3) turn('left')
        else if (paged && x > w * 0.7) turn('right')
        else setChrome(true)
      })
    })

    void (async () => {
      try {
        await view.open(new File([file], 'libro.epub', { type: 'application/epub+zip' }))
        if (!live) return
        setToc(flatten(view.book?.toc))
        apply(view, settingsRef.current)
        try {
          await view.init(initial?.location ? { lastLocation: initial.location } : { showTextStart: true })
        } catch {
          await view.goToFraction(initial?.progress ?? 0)
        }
        started = true
        if (live) setLoading(false)
      } catch (err) {
        console.error(err)
        if (live) setFailed(true)
      }
    })()

    return () => {
      live = false
      window.removeEventListener('keydown', onKey)
      try { view.close?.() } catch { /* already gone */ }
      view.remove()
      viewRef.current = null
    }
  }, [ready, file, initial, report, setChrome])

  useEffect(() => {
    settingsRef.current = settings
    if (viewRef.current) apply(viewRef.current, settings)
  }, [settings])

  const current = marks.find(m => m.location === where.cfi)
  async function toggleBookmark() {
    if (current) {
      await removeBookmark(current.id)
      setMarks(list => list.filter(m => m.id !== current.id))
      toast('Marcador quitado')
    } else if (where.cfi) {
      const label = [where.label, percent(where.fraction)].filter(Boolean).join(' · ')
      const b = await addBookmark(book.id, where.cfi, label)
      setMarks(list => [...list, b])
      toast('Marcador añadido')
    }
  }

  async function search(e: FormEvent) {
    e.preventDefault()
    const view = viewRef.current
    const text = query.trim()
    if (!view || !text) return
    setSearching(true)
    setHits(null)
    const found: Hit[] = []
    try {
      for await (const r of view.search({ query: text })) {
        if (r === 'done') break
        const items = r?.subitems ? r.subitems.map((s: any) => ({ ...s, label: r.label })) : r?.cfi ? [r] : []
        for (const i of items) found.push({ cfi: i.cfi, pre: i.excerpt?.pre ?? '', match: i.excerpt?.match ?? '', post: i.excerpt?.post ?? '', label: i.label })
        if (found.length >= 200) break
      }
    } catch (err) {
      console.error(err)
    }
    setHits(found)
    setSearching(false)
  }
  const closeSheet = () => {
    if (sheet === 'search') viewRef.current?.clearSearch()
    setSheet(null)
  }
  const jump = (target: string) => {
    setSheet(null)
    setChrome(false)
    void viewRef.current?.goTo(target)
  }

  const theme = THEMES[settings.theme]
  useStatusBar(theme.bg)
  if (failed) return <ReaderError bookId={book.id} message="No se puede abrir este libro" />
  return (
    <div className="reader" style={{ ['--r-bg' as any]: theme.bg, ['--r-fg' as any]: theme.fg }}>
      <div className="content" ref={host}>
        {loading && <div className="r-status"><p style={{ opacity: 0.6 }}>Abriendo…</p></div>}
      </div>
      <ReaderChrome bookId={book.id} title={book.title} visible={chrome} label={where.label} fraction={where.fraction} bookmarked={!!current}
        onSeek={f => void viewRef.current?.goToFraction(f)} onToc={() => setSheet('toc')} onSearch={() => setSheet('search')}
        onBookmark={toggleBookmark} onSettings={() => setSheet('settings')} />

      {sheet === 'settings' && <SettingsSheet kind="epub" settings={settings} onChange={onSettings} onClose={closeSheet} />}

      {sheet === 'toc' && (
        <Sheet title="Índice" onClose={closeSheet}>
          <div className="mini-seg" style={{ marginTop: 4 }}>
            <button type="button" style={{ flex: 1 }} aria-pressed={tab === 'toc'} onClick={() => setTab('toc')}>Capítulos</button>
            <button type="button" style={{ flex: 1 }} aria-pressed={tab === 'marks'} onClick={() => setTab('marks')}>Marcadores</button>
          </div>
          {tab === 'toc' && (toc.length ? (
            <ul className="toc">
              {toc.map((t, i) => (
                <li key={i} className={t.depth ? 'sub' : ''}><button type="button" onClick={() => jump(t.href)}>{t.label || 'Sin título'}</button></li>
              ))}
            </ul>
          ) : <p className="empty">Este libro no tiene índice</p>)}
          {tab === 'marks' && (marks.length ? (
            <ul className="toc">
              {marks.map(m => (
                <li key={m.id} style={{ display: 'flex', alignItems: 'center' }}>
                  <button type="button" onClick={() => jump(m.location)}>{m.label || 'Marcador'}</button>
                  <button type="button" className="round plain" style={{ width: 44, flex: 'none', borderBottom: 0 }} aria-label={`Quitar el marcador ${m.label}`}
                    onClick={async () => { await removeBookmark(m.id); setMarks(list => list.filter(x => x.id !== m.id)) }}><Icon name="trash" size={19} /></button>
                </li>
              ))}
            </ul>
          ) : <p className="empty">Aún no hay marcadores. Añade uno con el botón de marcador.</p>)}
        </Sheet>
      )}

      {sheet === 'search' && (
        <Sheet title="Buscar en el libro" onClose={closeSheet}>
          <form onSubmit={search} className="search" style={{ marginTop: 4 }}>
            <Icon name="search" size={20} />
            <input type="search" aria-label="Texto que buscar" value={query} onChange={e => setQuery(e.target.value)} autoFocus enterKeyHint="search" />
          </form>
          {searching && <p className="small muted" style={{ marginTop: 14 }}>Buscando…</p>}
          {hits && hits.length === 0 && <p className="empty">Nada con «{query.trim()}»</p>}
          {hits && hits.length > 0 && (
            <ul className="toc">
              {hits.map((h, i) => (
                <li key={i}><button type="button" onClick={() => jump(h.cfi)}><span>…{h.pre}<mark>{h.match}</mark>{h.post}…</span></button></li>
              ))}
            </ul>
          )}
        </Sheet>
      )}
    </div>
  )
}
