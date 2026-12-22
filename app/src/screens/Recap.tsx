import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import type { Period, Recap as RecapData } from '../../../shared/api'
import { getRecap } from '../api/client'
import { Cover } from '../ui/Cover'
import { daysBetween, formatDuration, periodLabel, shiftPeriod, todayLocal } from '../ui/format'
import { Icon } from '../ui/Icon'
import { ProgressBar } from '../ui/ProgressBar'
import { TabBar } from '../ui/TabBar'

const PERIODS: { id: Period; label: string }[] = [{ id: 'week', label: 'Semana' }, { id: 'month', label: 'Mes' }, { id: 'year', label: 'Año' }]
const MONTHS = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic']

function Rank({ title, rows }: { title: string; rows: { name: string; seconds: number }[] }) {
  if (!rows.length) return null
  const max = rows[0].seconds || 1
  return (
    <div className="card">
      <h2 style={{ fontSize: 16, fontWeight: 600 }}>{title}</h2>
      <div className="rank">
        {rows.map(r => (
          <div key={r.name}>
            <div className="line"><span>{r.name}</span><span className="muted">{formatDuration(r.seconds)}</span></div>
            <ProgressBar value={r.seconds / max} />
          </div>
        ))}
      </div>
    </div>
  )
}

export default function Recap() {
  const [period, setPeriod] = useState<Period>('week')
  const [date, setDate] = useState(todayLocal)
  const [data, setData] = useState<RecapData | null>(null)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    let live = true
    setFailed(false)
    getRecap(period, date).then(d => { if (live) setData(d) }).catch(() => { if (live) { setData(null); setFailed(true) } })
    return () => { live = false }
  }, [period, date])

  const today = todayLocal()
  const atPresent = shiftPeriod(period, date, 1) > today
  const read = new Set(data?.daysRead)
  const shown = data && data.period === period ? data : null

  return (
    <div className="app">
      <main className="screen">
        <div className="page narrow">
          <div className="head"><h1>Recap</h1></div>
          <div className="seg">
            {PERIODS.map(p => <button key={p.id} type="button" aria-pressed={period === p.id} onClick={() => setPeriod(p.id)}>{p.label}</button>)}
          </div>
          <div className="period">
            <button type="button" className="round" aria-label="Periodo anterior" onClick={() => setDate(shiftPeriod(period, date, -1))}><Icon name="back" /></button>
            <span>{shown ? periodLabel(period, shown.from, shown.to) : ' '}</span>
            <button type="button" className="round" aria-label="Periodo siguiente" disabled={atPresent}
              onClick={() => { const next = shiftPeriod(period, date, 1); setDate(next > today ? today : next) }}><Icon name="forward" /></button>
          </div>

          {failed && <p className="empty">El recap necesita conexión</p>}

          {shown && shown.seconds === 0 && shown.booksFinished.length === 0 && <p className="empty">Aún no has leído en este periodo</p>}

          {shown && (shown.seconds > 0 || shown.booksFinished.length > 0) && (
            <>
              <div className="card">
                <p className="small muted">Tiempo leído</p>
                <p className="big">{formatDuration(shown.seconds)}</p>
                {shown.streakDays > 0 && <p style={{ marginTop: 6, fontWeight: 500 }}>{shown.streakDays === 1 ? '1 día seguido' : `${shown.streakDays} días seguidos`}</p>}
                {period === 'year' ? (
                  <div className="months">
                    {MONTHS.map((m, i) => {
                      const prefix = `${shown.from.slice(0, 4)}-${String(i + 1).padStart(2, '0')}`
                      return <div key={m}><b>{shown.daysRead.filter(d => d.startsWith(prefix)).length}</b>{m}</div>
                    })}
                  </div>
                ) : (
                  <div className="days">
                    {daysBetween(shown.from, shown.to).map(d => (
                      <span key={d} data-testid={read.has(d) ? 'day-read' : 'day'} title={d}>{Number(d.slice(8))}</span>
                    ))}
                  </div>
                )}
                <p className="small muted" style={{ marginTop: 10 }}>{period === 'year' ? 'Días leídos por mes' : 'Días en los que has leído'}</p>
              </div>

              {shown.topBook && (
                <div className="card">
                  <p className="small muted">Lo que más has leído</p>
                  <Link to={`/book/${shown.topBook.id}`} style={{ display: 'block', marginTop: 4, fontFamily: 'var(--serif)', fontSize: 19, fontWeight: 500 }}>{shown.topBook.title}</Link>
                  <p className="small muted" style={{ marginTop: 2 }}>{formatDuration(shown.topBook.seconds)}</p>
                </div>
              )}

              {shown.booksFinished.length > 0 && (
                <div className="card">
                  <h2 style={{ fontSize: 16, fontWeight: 600 }}>{shown.booksFinished.length === 1 ? '1 libro terminado' : `${shown.booksFinished.length} libros terminados`}</h2>
                  <div className="shelf" style={{ margin: '10px -16px 0', padding: '4px 16px 14px' }}>
                    {shown.booksFinished.map(b => (
                      <Link key={b.id} to={`/book/${b.id}`} aria-label={b.title}><Cover bookId={b.id} title={b.title} author={b.authors[0]} width={84} /></Link>
                    ))}
                  </div>
                </div>
              )}
              <Rank title="Autores" rows={shown.topAuthors} />
              <Rank title="Categorías" rows={shown.topCategories} />
            </>
          )}
        </div>
      </main>
      <TabBar active="recap" />
    </div>
  )
}
