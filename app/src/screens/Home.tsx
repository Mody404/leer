import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import type { Home as HomeData } from '../../../shared/api'
import { getHome } from '../api/client'
import { kvGet, kvSet } from '../db/db'
import { listDirty } from '../progress/store'
import { Cover } from '../ui/Cover'
import { percent } from '../ui/format'
import { Icon } from '../ui/Icon'
import { ProgressBar } from '../ui/ProgressBar'
import { TabBar } from '../ui/TabBar'

export default function Home() {
  const [data, setData] = useState<HomeData | null>(null)
  const [offline, setOffline] = useState(false)
  const [loaded, setLoaded] = useState(false)
  const [local, setLocal] = useState<Map<string, number>>(new Map())

  useEffect(() => {
    let live = true
    void listDirty().then(rows => { if (live) setLocal(new Map(rows.map(r => [r.bookId, r.position.progress]))) })
    getHome()
      .then(d => {
        if (!live) return
        setData(d)
        void kvSet('home', d)
      })
      .catch(async () => {
        const cached = await kvGet<HomeData>('home').catch(() => undefined)
        if (!live) return
        setData(cached ?? null)
        setOffline(true)
      })
      .finally(() => { if (live) setLoaded(true) })
    return () => { live = false }
  }, [])

  // What this device has not sent yet is more recent than what the server said.
  const progressOf = (id: string, server = 0) => local.get(id) ?? server
  const [current, ...others] = data?.continueReading ?? []

  return (
    <div className="app">
      <main className="screen">
        <div className="page">
          <div className="head">
            <h1>Seguir leyendo</h1>
            <Link className="round" to="/library" aria-label="Buscar"><Icon name="search" /></Link>
            <Link className="round" to="/account" aria-label="Tu cuenta"><Icon name="user" /></Link>
          </div>

          {offline && <p className="note">Sin conexión. Puedes leer lo que tengas en Descargas.</p>}

          {current && (
            <div className="hero">
              <Link to={`/book/${current.id}`} aria-label={current.title}>
                <Cover bookId={current.id} title={current.title} author={current.authors[0]} width={112} />
              </Link>
              <div className="body">
                <span className="title">{current.title}</span>
                <span className="author">{current.authors.join(', ')}</span>
                <div className="meter">
                  <ProgressBar value={progressOf(current.id, current.progress)} />
                  <span>{percent(progressOf(current.id, current.progress))}</span>
                </div>
                <Link className="btn small" to={`/read/${current.id}`}><Icon name="book" size={19} />Continuar</Link>
              </div>
            </div>
          )}

          {loaded && !current && !offline && (
            <div className="empty">
              <p>Aún no has empezado ningún libro</p>
              <Link className="btn small" to="/library">Ir a la biblioteca</Link>
            </div>
          )}

          {others.length > 0 && (
            <>
              <div className="section"><h2>También en curso</h2></div>
              <div className="minis">
                {others.map(b => (
                  <Link key={b.id} className="mini" to={`/book/${b.id}`}>
                    <Cover bookId={b.id} title={b.title} width={36} />
                    <span className="body">
                      <span className="title" aria-hidden="true">{b.title}</span>
                      <span className="small muted">{percent(progressOf(b.id, b.progress))}</span>
                      <span style={{ display: 'flex' }}><ProgressBar value={progressOf(b.id, b.progress)} /></span>
                    </span>
                  </Link>
                ))}
              </div>
            </>
          )}

          {data && data.recentlyAdded.length > 0 && (
            <>
              <div className="section"><h2>Recién llegados</h2><Link to="/library">Ver todo</Link></div>
              <div className="shelf">
                {data.recentlyAdded.map(b => (
                  <Link key={b.id} to={`/book/${b.id}`} aria-label={b.title}>
                    <Cover bookId={b.id} title={b.title} author={b.authors[0]} width={96} />
                  </Link>
                ))}
              </div>
            </>
          )}
        </div>
      </main>
      <TabBar active="home" />
    </div>
  )
}
