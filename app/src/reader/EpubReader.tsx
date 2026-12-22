import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent } from 'react'
import dyslexic from '@fontsource/opendyslexic/files/opendyslexic-latin-400-normal.woff2?url'
import dyslexicItalic from '@fontsource/opendyslexic/files/opendyslexic-latin-400-italic.woff2?url'
import dyslexicBold from '@fontsource/opendyslexic/files/opendyslexic-latin-700-normal.woff2?url'
import sans from '@fontsource-variable/instrument-sans/files/instrument-sans-latin-wght-normal.woff2?url'
import sansExt from '@fontsource-variable/instrument-sans/files/instrument-sans-latin-ext-wght-normal.woff2?url'
import sansItalic from '@fontsource-variable/instrument-sans/files/instrument-sans-latin-wght-italic.woff2?url'
import literata from '@fontsource-variable/literata/files/literata-latin-wght-normal.woff2?url'
import literataExt from '@fontsource-variable/literata/files/literata-latin-ext-wght-normal.woff2?url'
import literataItalic from '@fontsource-variable/literata/files/literata-latin-wght-italic.woff2?url'
import literataItalicExt from '@fontsource-variable/literata/files/literata-latin-ext-wght-italic.woff2?url'
import type { BookDetail, Bookmark, HighlightColor } from '../../../shared/api'
import { useStatusBar } from '../ui/statusBar'
import { percent } from '../ui/format'
import { Icon } from '../ui/Icon'
import { Sheet } from '../ui/Sheet'
import { toast } from '../ui/Toast'
import '../vendor/foliate-js/view.js'
import { compare } from '../vendor/foliate-js/epubcfi.js'
import { place } from './place'
import { Overlayer } from '../vendor/foliate-js/overlayer.js'
import { createAloud, type AloudState, type Sleep } from './aloud'
import { addBookmark, addHighlight, loadBookmarks, removeBookmark, updateHighlight } from './bookmarks'
import { ImageViewer } from './ImageViewer'
import { ListenBar } from './ListenBar'
import { BookmarkList, HighlightList, INK, MarkBar, NoteSheet } from './Marks'
import { copyText, shareText } from './share'
import { footLine, isNoteRef, noteText, notesAsText } from './text'
import { useAwake, useDeviceDark } from './useDevice'
import { ReaderChrome } from './ReaderChrome'
import { ReaderError } from './ReaderError'
import { SettingsSheet } from './SettingsSheet'
import { resolveTheme, THEMES, type ReaderSettings, type ReaderTheme } from './settings'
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
  addAnnotation(a: { value: string; mark?: Bookmark }): Promise<unknown>
  deleteAnnotation(a: { value: string }): Promise<unknown>
  getCFI(index: number, range: Range): string
  deselect(): void
  language?: { canonical?: string }
  lastLocation?: { range?: Range }
  renderer: HTMLElement & {
    setStyles?(css: string): void
    getContents(): { index: number; doc: Document; overlayer?: any }[]
    goTo(t: { index: number }): Promise<void>
    scrollToAnchor(a: Range): Promise<void>
    page: number; pages: number; scrolled: boolean
  }
  book: { toc?: TocItem[]; sections: { linear?: string; createDocument(): Promise<Document> }[]; resolveHref(href: string): { index: number; anchor(d: Document): Element | null } | null }
}

const abs = (url: string) => new URL(url, document.baseURI).href

const VOICE = 'leer:voz' // the overlay's name for the sentence being read aloud

const STACK: Record<ReaderSettings['font'], string> = {
  literata: "'Leer Literata', 'Leer Literata Ext', Georgia, serif",
  sans: "'Leer Sans', 'Leer Sans Ext', system-ui, sans-serif",
  dislexia: "'Leer Dislexia', system-ui, sans-serif",
  sistema: '',
}

function bookCss(s: ReaderSettings, theme: ReaderTheme): string {
  const t = THEMES[theme]
  const face = (family: string, url: string, style: string, weight = '200 900') =>
    `@font-face { font-family: '${family}'; src: url('${abs(url)}') format('woff2'); font-weight: ${weight}; font-style: ${style}; font-display: swap; }`
  return `
    ${s.font === 'literata' ? face('Leer Literata', literata, 'normal') + face('Leer Literata Ext', literataExt, 'normal')
      + face('Leer Literata', literataItalic, 'italic') + face('Leer Literata Ext', literataItalicExt, 'italic') : ''}
    ${s.font === 'sans' ? face('Leer Sans', sans, 'normal', '400 700') + face('Leer Sans Ext', sansExt, 'normal', '400 700') + face('Leer Sans', sansItalic, 'italic', '400 700') : ''}
    ${s.font === 'dislexia' ? face('Leer Dislexia', dyslexic, 'normal', '400') + face('Leer Dislexia', dyslexicItalic, 'italic', '400') + face('Leer Dislexia', dyslexicBold, 'normal', '700') : ''}
    html { font-size: ${s.fontSize}px !important;
      line-height: ${s.lineHeight} !important; -webkit-hyphens: auto; hyphens: auto; -webkit-text-size-adjust: none; text-size-adjust: none; }
    html { touch-action: manipulation; }
    html, body { color: ${t.fg} !important; background: transparent !important; }
    body * { color: inherit !important; background-color: transparent !important; }
    a:any-link, a:any-link * { color: ${t.link} !important; }
    p, li, blockquote, dd, div { line-height: inherit !important; }
    ${STACK[s.font] ? `html, body, p, li, blockquote, dd, div, span, td${s.font === 'literata' ? '' : ', h1, h2, h3, h4, h5, h6, em, i, b, strong, a'} { font-family: ${STACK[s.font]} !important; }` : ''}
    ${s.weight === 'fuerte' ? `html, body, p, li, blockquote, dd { font-weight: ${s.font === 'dislexia' ? 700 : 560} !important; } b, strong { font-weight: 800 !important; }` : ''}
    ${s.justify ? 'p, li, blockquote, dd { text-align: justify !important; }' : ''}
    img, svg, video { max-width: 100% !important; }
    ::selection { background: rgba(92, 105, 85, .3); }
  `
}

const calm = () => !!globalThis.matchMedia?.('(prefers-reduced-motion: reduce)').matches

function apply(view: FoliateView, s: ReaderSettings, theme: ReaderTheme) {
  const r = view.renderer
  if (!r) return
  r.setAttribute('flow', s.flow === 'desplazar' ? 'scrolled' : 'paginated')
  r.setAttribute('gap', `${Math.max(2, Math.round(s.margin / 4))}%`)
  r.setAttribute('margin', '36px')
  r.setAttribute('max-inline-size', '720px')
  r.setAttribute('max-column-count', '2')
  r.toggleAttribute('animated', s.animated && !calm())
  r.setStyles?.(bookCss(s, theme))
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
  const [where, setWhere] = useState({ fraction: 0, label: '', cfi: '', href: '', foot: '' })
  const [failed, setFailed] = useState(false)
  const [loading, setLoading] = useState(true)
  const [sheet, setSheet] = useState<null | 'settings' | 'toc' | 'search'>(null)
  const [tab, setTab] = useState<'toc' | 'marks' | 'notes'>('toc')
  const [toc, setToc] = useState<{ label: string; href: string; depth: number }[]>([])
  const [marks, setMarks] = useState<Bookmark[]>([])
  const [query, setQuery] = useState('')
  const [hits, setHits] = useState<Hit[] | null>(null)
  const [searching, setSearching] = useState(false)
  const [selected, setSelectedState] = useState<{ cfi: string; text: string; range: Range } | null>(null)
  const [touched, setTouchedState] = useState<Bookmark | null>(null) // a highlight that has been tapped
  const [noting, setNoting] = useState<Bookmark | null>(null)
  const [footnote, setFootnote] = useState<{ text: string; href: string } | null>(null)
  const [picture, setPicture] = useState('')
  const [viewing, setViewing] = useState(false)
  const [back, setBack] = useState<{ cfi: string; fraction: number; turns: number } | null>(null)
  const [voice, setVoice] = useState<AloudState>('off')
  const [sleep, setSleep] = useState<Sleep>(null)
  const aloud = useRef<ReturnType<typeof createAloud> | null>(null)
  const theme = resolveTheme(settings.theme, useDeviceDark())
  const themeRef = useRef(theme)
  themeRef.current = theme
  const marksRef = useRef(marks)
  marksRef.current = marks
  const busy = useRef(false) // the bar for a selection or a highlight is open
  busy.current = !!(selected || touched)
  const setSelected = useCallback((v: { cfi: string; text: string; range: Range } | null) => { busy.current = !!v; setSelectedState(v); if (v) setTouchedState(null) }, [])
  const setTouched = useCallback((v: Bookmark | null) => { busy.current = !!v; setTouchedState(v) }, [])
  const bookmarks = useMemo(() => marks.filter(m => !m.color), [marks])
  const highlights = useMemo(() => marks.filter(m => m.color).sort((a, b) => { try { return compare(a.location, b.location) } catch { return 0 } }), [marks])

  const setChrome = useCallback((v: boolean | ((c: boolean) => boolean)) => {
    const next = typeof v === 'function' ? v(chromeRef.current) : v
    chromeRef.current = next
    setChromeState(next)
  }, [])

  const go = useCallback((p: { location: string; progress: number }) => {
    const view = viewRef.current
    if (!view) return
    const to = place(p.location, p.progress)!
    void Promise.resolve('cfi' in to ? view.goTo(to.cfi) : view.goToFraction(to.fraction)).catch(() => view.goToFraction(p.progress))
  }, [])
  const whereRef = useRef(where)
  whereRef.current = where
  /** Before jumping elsewhere in the book, note where the reader was. */
  const remember = useCallback(() => {
    const { cfi, fraction } = whereRef.current
    if (cfi) setBack(b => b ?? { cfi, fraction, turns: 0 })
  }, [])
  const pos = useReadingPosition(book.id, { onUndo: go })
  const { ready, initial, report } = pos

  const paint = useCallback((m: Bookmark) => {
    if (!viewRef.current?.book) return // still opening: they are painted as each chapter appears
    void Promise.resolve(viewRef.current.addAnnotation({ value: m.location, mark: m })).catch(() => {}) }, [])
  useEffect(() => {
    let live = true
    void loadBookmarks(book.id).then(list => {
      if (!live) return
      setMarks(list)
      for (const m of list) if (m.color) paint(m)
    })
    return () => { live = false }
  }, [book.id, paint])

  useEffect(() => {
    if (!ready || !host.current) return
    let live = true
    let started = false
    const view = document.createElement('foliate-view') as FoliateView
    host.current.append(view)
    viewRef.current = view

    const turn = (dir: 'left' | 'right') => (dir === 'left' ? view.goLeft() : view.goRight())
    let lastCfi = ''
    let lastTap: { at: number; x: number; y: number; cfi: string; moved: Promise<unknown> | null } | null = null
    const speaker = createAloud({
      contents: () => view.renderer?.getContents()[0] ?? null,
      next: () => {
        const at = view.renderer.getContents()[0]?.index ?? 0
        const i = view.book.sections.findIndex((x, n) => n > at && x.linear !== 'no')
        return i < 0 ? null : i
      },
      open: index => view.renderer.goTo({ index }),
      show: range => {
        const c = view.renderer.getContents()[0]
        c?.overlayer?.add(VOICE, range, Overlayer.highlight, { color: '#8A9A80' })
        const frame = c?.doc.defaultView?.frameElement?.getBoundingClientRect()
        const seen = [...range.getClientRects()].some(q => {
          const x = (frame?.left ?? 0) + q.left, y = (frame?.top ?? 0) + q.top
          return x >= 0 && x < window.innerWidth && y >= 0 && y + q.height <= window.innerHeight
        })
        if (!seen) void view.renderer.scrollToAnchor(range)
      },
      clear: () => { for (const c of view.renderer?.getContents() ?? []) c.overlayer?.remove(VOICE) },
    }, {
      lang: book.language || '', rate: () => settingsRef.current.voiceRate,
      onState: s => {
        if (!live) return
        setVoice(s)
        if (s === 'failed') { setVoice('off'); toast('Este dispositivo no tiene voz para leer este libro') }
        if (s === 'off') setSleep(null)
      },
    })
    aloud.current = speaker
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
      const r = view.renderer
      const foot = r?.scrolled === false ? footLine({ page: r.page, pages: r.pages - 2, minutes: d.time?.section ?? 0 }) : ''
      setWhere({ fraction, label: d.tocItem?.label?.trim() ?? '', cfi: d.cfi ?? '', href: d.tocItem?.href ?? '', foot })
      // The move that opens the book is not reading; everything after it is.
      if (started && d.cfi) void report(d.cfi, fraction)
      // Every tap makes the engine report its place again; only a real move counts.
      if (d.cfi === lastCfi) return
      lastCfi = d.cfi
      setPicture('')
      // The way back from a jump is offered for a few pages, then it is clear the reader is staying.
      setBack(b => (b && b.turns < 6 ? { ...b, turns: b.turns + 1 } : null))
    })
    view.addEventListener('create-overlay', () => { for (const m of marksRef.current) if (m.color) paint(m) })
    view.addEventListener('draw-annotation', e => {
      const { draw, annotation } = (e as CustomEvent).detail
      const m = annotation.mark as Bookmark | undefined
      if (!m?.color) return
      draw((rects: DOMRectList, o: any) => {
        const g = Overlayer.highlight(rects, o)
        if (!m.note) return g
        const both = document.createElementNS('http://www.w3.org/2000/svg', 'g')
        both.append(g, Overlayer.underline(rects, o))
        return both
      }, { color: INK[m.color] })
    })
    let onMark = false // this very tap landed on a highlight
    view.addEventListener('show-annotation', e => {
      const m = marksRef.current.find(x => x.color && x.location === (e as CustomEvent).detail.value)
      if (!m || busy.current) return
      onMark = true
      setChrome(false)
      setTouched(m)
    })
    view.addEventListener('link', e => {
      const { a, href } = (e as CustomEvent).detail as { a: Element; href: string }
      e.preventDefault()
      const go = () => { remember(); void view.goTo(href) }
      if (!isNoteRef(a)) return go()
      void (async () => {
        const to = view.book.resolveHref(href)
        const doc = to && await view.book.sections[to.index]?.createDocument()
        const text = doc ? noteText(to!.anchor(doc)) : null
        if (!live) return
        if (text) setFootnote({ text, href })
        else go()
      })().catch(go)
    })
    view.addEventListener('load', e => {
      const doc = (e as CustomEvent).detail?.doc as Document | undefined
      if (!doc) return
      doc.addEventListener('keydown', onKey)
      setSelected(null)
      setTouched(null)
      let settle: ReturnType<typeof setTimeout>
      doc.addEventListener('selectionchange', () => {
        clearTimeout(settle)
        settle = setTimeout(() => {
          const sel = doc.getSelection()
          const text = sel?.toString().trim() ?? ''
          const at = view.renderer?.getContents()[0]
          if (!live || at?.doc !== doc) return
          if (!sel?.rangeCount || !text) { setSelectedState(null); return }
          const range = sel.getRangeAt(0).cloneRange()
          setChrome(false)
          setSelected({ cfi: view.getCFI(at.index, range), text, range })
        }, 250)
      })
      doc.addEventListener('click', (ev: MouseEvent) => {
        const target = ev.target as Element | null
        if (target?.closest?.('a[href]')) return
        // Two taps in a row on the same spot always bring up the bars. The first one may have turned
        // the page: turning never waits to see whether a second tap comes, it is undone instead.
        const near = lastTap && ev.timeStamp - lastTap.at < 320 && Math.hypot(ev.screenX - lastTap.x, ev.screenY - lastTap.y) < 40
        if (near && !busy.current) {
          const { cfi, moved } = lastTap!
          lastTap = null
          doc.getSelection()?.removeAllRanges()
          if (moved) void moved.then(() => { if (live && cfi) return view.goTo(cfi) }).catch(() => {})
          setChrome(true)
          return
        }
        const mine = lastTap = { at: ev.timeStamp, x: ev.screenX, y: ev.screenY, cfi: lastCfi, moved: null as Promise<unknown> | null }
        if (doc.getSelection()?.toString()) return
        if (busy.current) { setSelected(null); setTouched(null); return }
        if (chromeRef.current) { setChrome(false); return }
        const frame = doc.defaultView?.frameElement?.getBoundingClientRect()
        const x = (frame?.left ?? 0) + ev.clientX
        const image = target?.closest?.('img, image, svg')
        const src = image?.nodeName.toLowerCase() === 'svg' ? '' : (image as HTMLImageElement | null)?.src || image?.getAttribute('href') || image?.getAttribute('xlink:href') || ''
        const w = window.innerWidth
        const paged = settingsRef.current.flow === 'paginas'
        // The first 20 px are left to the system's back gesture.
        const act = () => {
          if (onMark) { onMark = false; return }
          const from = speaker.state === 'playing' ? () => setTimeout(() => { if (live && speaker.state === 'playing') void speaker.start(view.lastLocation?.range) }, 450) : () => {}
          if (paged && x > 20 && x < w * 0.3) { mine.moved = Promise.resolve(turn('left')); from() }
          else if (paged && x > w * 0.7) { mine.moved = Promise.resolve(turn('right')); from() }
          else { setChrome(true); setPicture(typeof src === 'string' ? src : '') }
        }
        // The highlight under the finger, if any, is found by the listener that runs right after this one.
        setTimeout(act)
      })
    })

    void (async () => {
      try {
        await view.open(new File([file], 'libro.epub', { type: 'application/epub+zip' }))
        if (!live) return
        setToc(flatten(view.book?.toc))
        apply(view, settingsRef.current, themeRef.current)
        try {
          const to = initial && (initial.location || initial.progress) ? place(initial.location, initial.progress) : null
          if (to && 'fraction' in to) await view.goToFraction(to.fraction)
          else await view.init(to ? { lastLocation: to.cfi } : { showTextStart: true })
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
      speaker.stop()
      aloud.current = null
      try { view.close?.() } catch { /* already gone */ }
      view.remove()
      viewRef.current = null
    }
  }, [ready, file, initial, report, setChrome, paint, remember, setSelected, setTouched, book.language])

  useEffect(() => {
    settingsRef.current = settings
    if (viewRef.current) apply(viewRef.current, settings, theme)
  }, [settings, theme])
  useAwake(settings.awake || voice === 'playing', voice === 'playing' ? 'voice' : where.cfi)

  const current = bookmarks.find(m => m.location === where.cfi)
  async function remove(m: Bookmark) {
    await removeBookmark(m.id)
    setMarks(list => list.filter(x => x.id !== m.id))
    if (m.color) void Promise.resolve(viewRef.current?.deleteAnnotation({ value: m.location })).catch(() => {})
  }
  async function change(m: Bookmark, what: { color?: HighlightColor; note?: string }) {
    const next = await updateHighlight(m, what)
    setMarks(list => list.map(x => (x.id === m.id ? next : x)))
    paint(next)
    return next
  }
  async function highlight(color: HighlightColor): Promise<Bookmark | null> {
    if (touched) { const next = await change(touched, { color }); setTouched(null); return next }
    if (!selected) return null
    const { cfi, text } = selected
    viewRef.current?.deselect()
    setSelected(null)
    const same = highlights.find(h => h.location === cfi)
    if (same) return change(same, { color })
    const h = await addHighlight(book.id, { location: cfi, label: where.label, text, color })
    setMarks(list => [...list, h])
    paint(h)
    return h
  }
  function searchFor(text: string) {
    viewRef.current?.deselect()
    setSelected(null)
    setQuery(text.slice(0, 80))
    setHits(null)
    setSheet('search')
  }
  function listen(from?: Range) {
    viewRef.current?.deselect()
    setSelected(null)
    setChrome(false)
    void aloud.current?.start(from ?? viewRef.current?.lastLocation?.range)
  }
  async function toggleBookmark() {
    if (current) {
      await remove(current)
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
    remember()
    setSheet(null)
    setChrome(false)
    const to = place(target)
    if (to && 'fraction' in to) void viewRef.current?.goToFraction(to.fraction)
    else void viewRef.current?.goTo(target)
  }

  const colors = THEMES[theme]
  useStatusBar(colors.bg)
  if (failed) return <ReaderError bookId={book.id} message="No se puede abrir este libro" />
  return (
    <div className={`reader ${chrome ? 'with-chrome' : ''}`} style={{ ['--r-bg' as any]: colors.bg, ['--r-fg' as any]: colors.fg }}>
      <div className="content" ref={host}>
        {loading && <div className="r-status"><p style={{ opacity: 0.6 }}>Abriendo…</p></div>}
      </div>
      <ReaderChrome bookId={book.id} title={book.title} visible={chrome} label={where.label} fraction={where.fraction} bookmarked={!!current}
        foot={where.foot} onListen={voice === 'off' ? () => listen() : undefined}
        onSeek={f => { remember(); void viewRef.current?.goToFraction(f) }} onToc={() => setSheet('toc')} onSearch={() => setSheet('search')}
        onBookmark={toggleBookmark} onSettings={() => setSheet('settings')} />

      {settings.brightness < 1 && <div className="dim" style={{ opacity: 1 - settings.brightness }} />}

      {back && back.turns > 0 && voice === 'off' && !selected && !touched && (
        <div className="return">
          <button type="button" onClick={() => { const to = back.cfi; setBack(null); void viewRef.current?.goTo(to) }}>Volver al {percent(back.fraction)}</button>
          <button type="button" aria-label="Quedarse aquí" onClick={() => setBack(null)}><Icon name="close" size={18} /></button>
        </div>
      )}
      {picture && chrome && <button type="button" className="btn small enlarge" onClick={() => setViewing(true)}><Icon name="zoom" size={18} />Ampliar la imagen</button>}
      {voice !== 'off' && !selected && !touched && (
        <ListenBar state={voice} rate={settings.voiceRate} sleep={sleep} onStop={() => aloud.current?.stop()}
          onToggle={() => { if (voice === 'playing') aloud.current?.pause(); else void aloud.current?.resume() }}
          onRate={voiceRate => onSettings({ ...settings, voiceRate })} onSleep={s => { setSleep(s); aloud.current?.sleep(s) }} />
      )}
      {(selected || touched) && !noting && !sheet && (
        <MarkBar mark={touched} canListen={voice === 'off'} onColor={c => void highlight(c)}
          onNote={() => { if (touched) { setNoting(touched); setTouched(null) } else void highlight('amarillo').then(h => h && setNoting(h)) }}
          onCopy={() => { void copyText(touched?.text ?? selected?.text ?? ''); viewRef.current?.deselect(); setSelected(null); setTouched(null) }}
          onSearch={() => selected && searchFor(selected.text)} onListen={() => listen(selected?.range)}
          onRemove={() => { if (touched) { void remove(touched); setTouched(null) } }} />
      )}

      {sheet === 'settings' && <SettingsSheet kind="epub" settings={settings} onChange={onSettings} onClose={closeSheet} />}

      {sheet === 'toc' && (
        <Sheet title="Índice" onClose={closeSheet}>
          <div className="mini-seg" style={{ marginTop: 4 }}>
            <button type="button" style={{ flex: 1 }} aria-pressed={tab === 'toc'} onClick={() => setTab('toc')}>Capítulos</button>
            <button type="button" style={{ flex: 1 }} aria-pressed={tab === 'marks'} onClick={() => setTab('marks')}>Marcadores</button>
            <button type="button" style={{ flex: 1 }} aria-pressed={tab === 'notes'} onClick={() => setTab('notes')}>Subrayados</button>
          </div>
          {tab === 'toc' && (toc.length ? (
            <ul className="toc" ref={ul => ul?.querySelector('[aria-current="true"]')?.scrollIntoView({ block: 'center' })}>
              {toc.map((t, i) => (
                <li key={i} className={t.depth ? 'sub' : ''}><button type="button" aria-current={t.href === where.href} onClick={() => jump(t.href)}>{t.label || 'Sin título'}</button></li>
              ))}
            </ul>
          ) : <p className="empty">Este libro no tiene índice</p>)}
          {tab === 'marks' && <BookmarkList marks={bookmarks} onGo={m => jump(m.location)} onRemove={m => void remove(m)} />}
          {tab === 'notes' && <HighlightList marks={highlights} onGo={m => jump(m.location)} onShare={() => void shareText(book.title, notesAsText(book, highlights))} />}
        </Sheet>
      )}

      {noting && <NoteSheet mark={noting} onClose={() => setNoting(null)} onSave={note => { void change(noting, { note }); setNoting(null) }} />}

      {footnote && (
        <Sheet title="Nota" onClose={() => setFootnote(null)}>
          <p className="footnote">{footnote.text}</p>
          <button type="button" className="btn secondary block" onClick={() => { setFootnote(null); jump(footnote.href) }}>Ir a la nota en el libro</button>
        </Sheet>
      )}

      {picture && viewing && <ImageViewer src={picture} onClose={() => setViewing(false)} />}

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
