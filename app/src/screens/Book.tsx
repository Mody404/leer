import { useEffect, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import type { BookDetail } from '../../../shared/api'
import { ApiError, getBook } from '../api/client'
import { db } from '../db/db'
import { download, DownloadError, isDownloaded, removeDownload } from '../files/downloads'
import { savePosition } from '../progress/store'
import { scheduleFlush } from '../progress/sync'
import { Cover } from '../ui/Cover'
import { formatSize, percent } from '../ui/format'
import { Icon } from '../ui/Icon'

type DownloadState = { kind: 'none' } | { kind: 'busy'; fraction: number } | { kind: 'done' }

export default function Book() {
  const { id = '' } = useParams()
  const navigate = useNavigate()
  const [book, setBook] = useState<BookDetail | null>(null)
  const [problem, setProblem] = useState('')
  const [progress, setProgress] = useState(0)
  const [finished, setFinished] = useState(false)
  const [location, setLocation] = useState('')
  const [dl, setDl] = useState<DownloadState>({ kind: 'none' })
  const [dlError, setDlError] = useState('')

  useEffect(() => {
    let live = true
    setBook(null)
    setProblem('')
    void (async () => {
      let b: BookDetail | null = null
      try {
        b = await getBook(id)
      } catch (e) {
        if (e instanceof ApiError) { if (live) setProblem(e.message); return }
        const saved = await db.books.get(id).catch(() => undefined)
        if (!saved) { if (live) setProblem('Sin conexión. Este libro no está descargado.'); return }
        b = saved
      }
      const local = await db.positions.get(id).catch(() => undefined)
      const downloaded = await isDownloaded(id).catch(() => false)
      if (!live) return
      // An unsent position on this device is newer than anything the server knows.
      const useLocal = local && (local.dirty === 1 || b.progress === undefined)
      setBook(b)
      setProgress(useLocal ? local.progress : b.progress ?? 0)
      setFinished(useLocal ? local.finished : b.finished ?? false)
      setLocation(local?.location ?? '')
      setDl(downloaded ? { kind: 'done' } : { kind: 'none' })
    })()
    return () => { live = false }
  }, [id])

  async function mark(done: boolean) {
    const saved = await savePosition(id, { location: done ? location : '', progress: done ? 1 : 0, finished: done })
    scheduleFlush()
    setProgress(saved.progress)
    setFinished(saved.finished)
    if (!done) setLocation('')
  }

  async function startDownload() {
    setDlError('')
    setDl({ kind: 'busy', fraction: 0 })
    try {
      await download(id, fraction => setDl({ kind: 'busy', fraction }))
      setDl({ kind: 'done' })
    } catch (e) {
      setDl({ kind: 'none' })
      setDlError(e instanceof DownloadError && e.code === 'no-space' ? 'No queda espacio en el dispositivo' : 'No se ha podido descargar. Inténtalo de nuevo')
    }
  }

  async function undoDownload() {
    await removeDownload(id)
    setDl({ kind: 'none' })
  }

  const back = (
    <button type="button" className="round" aria-label="Volver" onClick={() => (window.history.length > 1 ? navigate(-1) : navigate('/library'))}>
      <Icon name="back" />
    </button>
  )

  if (!book) {
    return (
      <main className="screen">
        <div className="page narrow">
          <div className="head">{back}</div>
          {problem ? <p className="empty">{problem}</p> : <p className="small muted" style={{ marginTop: 40, textAlign: 'center' }}>Cargando…</p>}
        </div>
      </main>
    )
  }

  const reading = progress > 0 && progress < 1 && !finished
  return (
    <main className="screen">
      <div className="stage">
        <div className="row">{back}</div>
        <div className="center"><Cover bookId={book.id} title={book.title} author={book.authors[0]} width={136} /></div>
      </div>
      <div className="book">
        <h1>{book.title}</h1>
        <p className="by">
          {book.authors.map((a, i) => (
            <span key={a}>{i > 0 && ', '}<Link to={`/library?author=${encodeURIComponent(a)}`}>{a}</Link></span>
          ))}
          {book.authors.length > 0 && ' · '}
          <Link to={`/library?category=${encodeURIComponent(book.category)}`}>{book.category}</Link>
          {book.series && <> · <Link to={`/library?series=${encodeURIComponent(book.series)}`}>{book.series}</Link></>}
        </p>
        <div className="stats">
          <div><Icon name="file" size={20} /><span className="v">{book.format.toUpperCase()}</span><span className="l">Formato</span></div>
          <div><Icon name="disk" size={20} /><span className="v">{formatSize(book.sizeBytes)}</span><span className="l">Tamaño</span></div>
          <div><Icon name="book" size={20} /><span className="v">{percent(finished ? 1 : progress)}</span><span className="l">Leído</span></div>
        </div>
        <div className="actions">
          <Link className="btn" to={`/read/${book.id}`}><Icon name="book" size={20} />{reading ? 'Continuar' : 'Leer'}</Link>
          {dl.kind === 'none' && <button type="button" className="btn secondary" onClick={startDownload}><Icon name="download" size={20} />Descargar</button>}
          {dl.kind === 'busy' && <button type="button" className="btn secondary" disabled>Descargando… {Math.round(dl.fraction * 100)} %</button>}
          {dl.kind === 'done' && <button type="button" className="btn secondary" onClick={undoDownload}><Icon name="check" size={20} />Quitar descarga</button>}
        </div>
        {dl.kind === 'done' && <p className="small muted" style={{ marginTop: 8, textAlign: 'center' }}>Descargado: se puede leer sin conexión</p>}
        {dlError && <p className="error" role="alert">{dlError}</p>}
        {book.description && <p className="desc">{book.description}</p>}
        <div>
          <button type="button" className="link-btn" style={{ marginTop: 6 }} onClick={() => mark(!finished)}>
            <Icon name="check" size={19} />{finished ? 'Marcar como no leído' : 'Marcar como terminado'}
          </button>
        </div>
      </div>
    </main>
  )
}
