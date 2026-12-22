import { useCallback, useEffect, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import type { BookSummary, Category, Sort, Status } from '../../../shared/api'
import { getCategories, listBooks } from '../api/client'
import { Cover } from '../ui/Cover'
import { percent, plural } from '../ui/format'
import { Icon } from '../ui/Icon'
import { ProgressBar } from '../ui/ProgressBar'
import { Sheet } from '../ui/Sheet'
import { TabBar } from '../ui/TabBar'

const STATUSES: { id: Status; label: string }[] = [
  { id: 'all', label: 'Todos' }, { id: 'in-progress', label: 'En curso' },
  { id: 'not-started', label: 'Sin empezar' }, { id: 'finished', label: 'Terminados' },
]
const SORTS: { id: Sort; label: string }[] = [
  { id: 'title', label: 'Título' }, { id: 'author', label: 'Autor' }, { id: 'added', label: 'Añadidos hace poco' },
]

export default function Library() {
  const [params, setParams] = useSearchParams()
  const author = params.get('author') ?? undefined
  const series = params.get('series') ?? undefined
  const category = params.get('category') ?? undefined

  const [status, setStatus] = useState<Status>('all')
  const [sort, setSort] = useState<Sort>('title')
  const [typed, setTyped] = useState('')
  const [q, setQ] = useState('')
  const [items, setItems] = useState<BookSummary[]>([])
  const [total, setTotal] = useState<number | null>(null)
  const [page, setPage] = useState(0)
  const [loading, setLoading] = useState(true)
  const [failed, setFailed] = useState(false)
  const [sheet, setSheet] = useState(false)
  const [categories, setCategories] = useState<Category[]>([])
  const request = useRef(0)
  const sentinel = useRef<HTMLDivElement>(null)

  useEffect(() => {
    const t = setTimeout(() => setQ(typed.trim()), 300)
    return () => clearTimeout(t)
  }, [typed])

  const load = useCallback(async (nextPage: number) => {
    const mine = ++request.current
    setLoading(true)
    setFailed(false)
    try {
      const res = await listBooks({ page: nextPage, sort, status, category, author, series, q: q || undefined })
      if (mine !== request.current) return // a newer query is already on its way
      setItems(prev => {
        if (nextPage === 0) return res.items
        const have = new Set(prev.map(b => b.id))
        return [...prev, ...res.items.filter(b => !have.has(b.id))]
      })
      setTotal(res.total)
      setPage(nextPage)
    } catch {
      if (mine === request.current) setFailed(true)
    } finally {
      if (mine === request.current) setLoading(false)
    }
  }, [sort, status, category, author, series, q])

  useEffect(() => {
    setItems([])
    setTotal(null)
    void load(0)
  }, [load])

  useEffect(() => { getCategories().then(setCategories).catch(() => {}) }, [])

  const hasMore = total !== null && items.length < total
  const more = useCallback(() => { if (!loading && hasMore) void load(page + 1) }, [loading, hasMore, load, page])
  useEffect(() => {
    const el = sentinel.current
    if (!el) return
    const io = new IntersectionObserver(entries => { if (entries.some(e => e.isIntersecting)) more() }, { rootMargin: '600px' })
    io.observe(el)
    return () => io.disconnect()
  }, [more])

  const setParam = (key: string, value?: string) => {
    const next = new URLSearchParams(params)
    if (value) next.set(key, value); else next.delete(key)
    setParams(next, { replace: true })
  }
  const tag = author ? { key: 'author', text: author } : series ? { key: 'series', text: series } : category ? { key: 'category', text: category } : null

  return (
    <div className="app">
      <main className="screen">
        <div className="page">
          <div className="head">
            <h1>Biblioteca</h1>
            {total !== null && <span className="count">{plural(total, 'libro', 'libros')}</span>}
          </div>
          <div className="search-row">
            <div className="search">
              <Icon name="search" size={20} />
              <input type="search" aria-label="Buscar" placeholder="Título, autor o serie" value={typed} onChange={e => setTyped(e.target.value)} enterKeyHint="search" />
            </div>
            <button type="button" className="square" aria-label="Ordenar y filtrar" onClick={() => setSheet(true)}><Icon name="filter" /></button>
          </div>
          <div className="chips">
            {STATUSES.map(s => (
              <button key={s.id} type="button" className="chip" aria-pressed={status === s.id} onClick={() => setStatus(s.id)}>{s.label}</button>
            ))}
          </div>
          {tag && (
            <div><span className="tag">{tag.text}
              <button type="button" className="round plain" aria-label="Quitar filtro" onClick={() => setParam(tag.key)}><Icon name="close" size={18} /></button>
            </span></div>
          )}

          {failed && <p className="note">Sin conexión. Puedes leer lo que tengas en Descargas.</p>}
          {!failed && !loading && total === 0 && <p className="empty">{q ? `Nada con «${q}»` : 'No hay libros aquí'}</p>}

          <div className="grid">
            {items.map(b => (
              <Link key={b.id} className="cell" to={`/book/${b.id}`} aria-label={b.title}>
                <Cover bookId={b.id} title={b.title} author={b.authors[0]} width={106} />
                {b.finished ? <span className="state done"><Icon name="check" size={14} />Leído</span>
                  : b.progress ? <span className="state"><ProgressBar value={b.progress} className="on-bg" />{percent(b.progress)}</span>
                  : <span className="state" />}
              </Link>
            ))}
          </div>
          <div ref={sentinel} />
          {hasMore && !loading && <button type="button" className="btn secondary small more" onClick={more}>Cargar más</button>}
          {loading && <p className="small muted" style={{ textAlign: 'center', marginTop: 20 }}>Cargando…</p>}
        </div>
      </main>
      <TabBar active="library" />

      {sheet && (
        <Sheet title="Ordenar y filtrar" onClose={() => setSheet(false)}>
          <div role="radiogroup" aria-label="Orden">
            {SORTS.map(s => (
              <label key={s.id} className="radio">
                <input type="radio" name="sort" checked={sort === s.id} onChange={() => setSort(s.id)} />{s.label}
              </label>
            ))}
          </div>
          <label className="field">Categoría
            <select value={category ?? ''} onChange={e => setParam('category', e.target.value || undefined)}>
              <option value="">Todas</option>
              {categories.map(c => <option key={c.name} value={c.name}>{c.name} ({c.count})</option>)}
            </select>
          </label>
        </Sheet>
      )}
    </div>
  )
}
