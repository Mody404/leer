import { Component, lazy, Suspense, useEffect, useState, type ReactNode } from 'react'
import { useParams } from 'react-router-dom'
import type { BookDetail } from '../../../shared/api'
import { ApiError, fetchBookData, getBook } from '../api/client'
import { apiBase, authHeader } from '../api/session'
import { db } from '../db/db'
import type { PdfSource } from '../reader/PdfReader'
import { ReaderError } from '../reader/ReaderError'
import { DEFAULTS, loadSettings, saveSettings, type ReaderSettings } from '../reader/settings'

const EpubReader = lazy(() => import('../reader/EpubReader'))
const PdfReader = lazy(() => import('../reader/PdfReader'))

class Boundary extends Component<{ fallback: ReactNode; children: ReactNode }, { broken: boolean }> {
  state = { broken: false }
  static getDerivedStateFromError() { return { broken: true } }
  componentDidCatch(error: unknown) { console.error(error) }
  render() { return this.state.broken ? this.props.fallback : this.props.children }
}

export default function Read() {
  const { id = '' } = useParams()
  const [book, setBook] = useState<BookDetail | null>(null)
  const [content, setContent] = useState<{ file: Blob } | { source: PdfSource } | null>(null)
  const [settings, setSettings] = useState<ReaderSettings>(DEFAULTS)
  const [problem, setProblem] = useState('')

  useEffect(() => {
    let live = true
    setBook(null)
    setContent(null)
    setProblem('')
    void (async () => {
      try {
        const s = await loadSettings()
        const saved = await db.files.get(id)
        let b: BookDetail | undefined
        let c: { file: Blob } | { source: PdfSource }
        if (saved) {
          // Downloaded: everything needed is on the device; the server is not asked.
          b = (await db.books.get(id)) ?? (await getBook(id))
          c = saved.format === 'pdf' ? { source: { data: saved.data } } : { file: new Blob([saved.data]) }
        } else {
          b = await getBook(id)
          c = b.format === 'pdf'
            ? { source: { url: `${apiBase()}/books/${encodeURIComponent(id)}/file`, headers: authHeader() } }
            : { file: new Blob([await fetchBookData(id)]) }
        }
        if (!live) return
        setSettings(s)
        setBook(b)
        setContent(c)
      } catch (e) {
        if (!live) return
        setProblem(e instanceof ApiError ? (e.status === 404 ? 'Ese libro no existe' : 'No se puede abrir este libro') : 'Este libro no está descargado y no hay conexión')
      }
    })()
    return () => { live = false }
  }, [id])

  const change = (next: ReaderSettings) => {
    setSettings(next)
    void saveSettings(next)
  }

  const error = <ReaderError bookId={id} message="No se puede abrir este libro" />
  if (problem) return <ReaderError bookId={id} message={problem} />
  if (!book || !content) return <div className="r-status"><p className="muted">Abriendo…</p></div>
  return (
    <Boundary fallback={error}>
      <Suspense fallback={<div className="r-status"><p className="muted">Abriendo…</p></div>}>
        {'source' in content
          ? <PdfReader book={book} source={content.source} settings={settings} onSettings={change} />
          : <EpubReader book={book} file={content.file} settings={settings} onSettings={change} />}
      </Suspense>
    </Boundary>
  )
}
