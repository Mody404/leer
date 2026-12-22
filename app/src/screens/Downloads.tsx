import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import type { BookDetail } from '../../../shared/api'
import { listDownloads, removeDownload } from '../files/downloads'
import { Cover } from '../ui/Cover'
import { formatSize } from '../ui/format'
import { Icon } from '../ui/Icon'
import { TabBar } from '../ui/TabBar'

export default function Downloads() {
  const [rows, setRows] = useState<{ book: BookDetail; sizeBytes: number }[] | null>(null)
  const refresh = useCallback(() => listDownloads().then(setRows).catch(() => setRows([])), [])
  useEffect(() => { void refresh() }, [refresh])

  async function remove(id: string) {
    await removeDownload(id)
    await refresh()
  }
  const totalBytes = rows?.reduce((n, r) => n + r.sizeBytes, 0) ?? 0

  return (
    <div className="app">
      <main className="screen">
        <div className="page">
          <div className="head">
            <h1>Descargas</h1>
            {rows && rows.length > 0 && <span className="count">{formatSize(totalBytes)} en total</span>}
          </div>
          {rows && rows.length === 0 && (
            <div className="empty">
              <p>Aún no has descargado ningún libro</p>
              <p className="small">Descarga un libro desde su ficha para leerlo sin conexión.</p>
            </div>
          )}
          <ul className="list">
            {rows?.map(({ book, sizeBytes }) => (
              <li key={book.id} className="item">
                <Link to={`/book/${book.id}`} aria-label={book.title} style={{ display: 'flex', alignItems: 'center', gap: 12, flex: 1, minWidth: 0 }}>
                  <Cover bookId={book.id} title={book.title} width={40} />
                  <span className="body">
                    <span className="title" aria-hidden="true">{book.title}</span>
                    <span className="small muted">{book.authors.join(', ')}{book.authors.length ? ' · ' : ''}{formatSize(sizeBytes)}</span>
                  </span>
                </Link>
                <button type="button" className="round plain" aria-label={`Quitar la descarga de ${book.title}`} onClick={() => remove(book.id)}><Icon name="trash" /></button>
              </li>
            ))}
          </ul>
        </div>
      </main>
      <TabBar active="downloads" />
    </div>
  )
}
