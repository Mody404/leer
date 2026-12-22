import { useEffect, useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { percent } from '../ui/format'
import { Icon } from '../ui/Icon'

interface Props {
  bookId: string
  title: string
  visible: boolean
  label: string
  fraction: number
  bookmarked?: boolean
  onSeek(fraction: number): void
  onToc(): void
  onSearch?(): void
  onBookmark?(): void
  onSettings(): void
  onListen?(): void
  /** Said at the foot of the page, before the percentage. */
  foot?: string
  children?: ReactNode
}

/** The bars that appear over the page when the reader taps the middle of the screen. */
export function ReaderChrome({ bookId, title, visible, label, fraction, bookmarked, onSeek, onToc, onSearch, onBookmark, onSettings, onListen, foot }: Props) {
  const [dragging, setDragging] = useState<number | null>(null)
  useEffect(() => { setDragging(null) }, [fraction])
  const commit = () => { if (dragging !== null) onSeek(dragging) }
  const shown = dragging ?? fraction
  // React 18 only passes `inert` through as a string attribute.
  const off = (visible ? {} : { inert: '' }) as object

  return (
    <>
      <div className={`r-top ${visible ? '' : 'hidden-up'}`} {...off}>
        <Link className="round plain" to={`/book/${bookId}`} replace aria-label="Cerrar el libro"><Icon name="back" /></Link>
        <span className="title">{title}</span>
        <button type="button" className="round plain" aria-label="Índice" onClick={onToc}><Icon name="list" /></button>
        {onListen && <button type="button" className="round plain" aria-label="Leer en voz alta" onClick={onListen}><Icon name="speaker" /></button>}
        {onSearch && <button type="button" className="round plain" aria-label="Buscar en el libro" onClick={onSearch}><Icon name="search" /></button>}
        {onBookmark && (
          <button type="button" className="round plain" aria-label={bookmarked ? 'Quitar marcador' : 'Añadir marcador'} aria-pressed={!!bookmarked} onClick={onBookmark}>
            <svg aria-hidden="true" width="22" height="22" viewBox="0 0 24 24" fill={bookmarked ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="1.6" strokeLinejoin="round"><path d="M7 4h10v16l-5-4-5 4z" /></svg>
          </button>
        )}
        <button type="button" className="round plain" aria-label="Ajustes de lectura" onClick={onSettings}><Icon name="type" /></button>
      </div>
      <div className={`r-bottom ${visible ? '' : 'hidden-down'}`} {...off}>
        <div className="where"><span>{label || title}</span><span>{percent(shown)}</span></div>
        <input type="range" min={0} max={1000} value={Math.round(shown * 1000)} aria-label="Posición en el libro"
          onChange={e => setDragging(Number(e.target.value) / 1000)} onPointerUp={commit} onKeyUp={commit} onTouchEnd={commit} />
      </div>
      {!visible && <div className="r-foot" aria-hidden="true">{foot && <span>{foot}</span>}<span>{percent(fraction)}</span></div>}
    </>
  )
}
