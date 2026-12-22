import { useState } from 'react'
import { HIGHLIGHT_COLORS, type Bookmark, type HighlightColor } from '../../../shared/api'
import { Icon } from '../ui/Icon'
import { Sheet } from '../ui/Sheet'

export const INK: Record<HighlightColor, string> = { amarillo: '#E0B03A', verde: '#7BA763', azul: '#6A9BCB', rosa: '#D77F96' }

interface BarProps {
  /** The highlight being touched, or null for text just selected. */
  mark: Bookmark | null
  canListen: boolean
  onColor(c: HighlightColor): void
  onNote(): void
  onCopy(): void
  onSearch(): void
  onListen(): void
  onRemove(): void
}
/** What can be done with the selected text. Sits at the foot so the system's own menu, over the text, stays usable. */
export function MarkBar({ mark, canListen, onColor, onNote, onCopy, onSearch, onListen, onRemove }: BarProps) {
  return (
    <div className="mark-bar" role="toolbar" aria-label="Texto seleccionado" onPointerDown={e => e.preventDefault()}>
      {mark?.note && <button type="button" className="said" onClick={onNote}>{mark.note}</button>}
      <div className="row">
        {HIGHLIGHT_COLORS.map(c => (
          <button key={c} type="button" className="ink" aria-label={`Subrayar en ${c}`} aria-pressed={mark?.color === c} onClick={() => onColor(c)}><i style={{ background: INK[c] }} /></button>
        ))}
        <span className="gap" />
        <button type="button" className="round plain" aria-label={mark?.note ? 'Editar la nota' : 'Escribir una nota'} onClick={onNote}><Icon name="note" /></button>
        <button type="button" className="round plain" aria-label="Copiar" onClick={onCopy}><Icon name="copy" /></button>
        {mark
          ? <button type="button" className="round plain" aria-label="Quitar el subrayado" onClick={onRemove}><Icon name="trash" /></button>
          : <button type="button" className="round plain" aria-label="Buscar en el libro" onClick={onSearch}><Icon name="search" /></button>}
        {canListen && !mark && <button type="button" className="round plain" aria-label="Escuchar desde aquí" onClick={onListen}><Icon name="speaker" /></button>}
      </div>
    </div>
  )
}

export function NoteSheet({ mark, onSave, onClose }: { mark: Bookmark; onSave(note: string): void; onClose(): void }) {
  const [note, setNote] = useState(mark.note ?? '')
  return (
    <Sheet title="Nota" onClose={onClose}>
      <blockquote className="quote" style={{ borderColor: mark.color && INK[mark.color] }}>{mark.text}</blockquote>
      <label className="field">Tu nota
        <textarea rows={5} maxLength={5000} value={note} onChange={e => setNote(e.target.value)} autoFocus />
      </label>
      <button type="button" className="btn block" style={{ marginTop: 14 }} onClick={() => onSave(note.trim())}>Guardar</button>
    </Sheet>
  )
}

export function BookmarkList({ marks, onGo, onRemove }: { marks: Bookmark[]; onGo(m: Bookmark): void; onRemove(m: Bookmark): void }) {
  if (!marks.length) return <p className="empty">Aún no hay marcadores. Añade uno con el botón de marcador.</p>
  return (
    <ul className="toc">
      {marks.map(m => (
        <li key={m.id} style={{ display: 'flex', alignItems: 'center' }}>
          <button type="button" onClick={() => onGo(m)}>{m.label || 'Marcador'}</button>
          <button type="button" className="round plain" style={{ width: 44, flex: 'none', borderBottom: 0 }} aria-label={`Quitar el marcador ${m.label}`} onClick={() => onRemove(m)}><Icon name="trash" size={19} /></button>
        </li>
      ))}
    </ul>
  )
}

export function HighlightList({ marks, onGo, onShare }: { marks: Bookmark[]; onGo(m: Bookmark): void; onShare(): void }) {
  if (!marks.length) return <p className="empty">Aún no hay subrayados. Mantén pulsado el texto y elige un color.</p>
  return (
    <>
      <ul className="notes">
        {marks.map((m, i) => (
          <li key={m.id}>
            {m.label !== marks[i - 1]?.label && <h3>{m.label || 'Sin capítulo'}</h3>}
            <button type="button" onClick={() => onGo(m)} style={{ borderColor: INK[m.color!] }}>
              <span className="t">{m.text}</span>
              {m.note && <span className="n">{m.note}</span>}
            </button>
          </li>
        ))}
      </ul>
      <button type="button" className="btn secondary block" style={{ marginTop: 14 }} onClick={onShare}><Icon name="share" size={20} />Compartir los subrayados</button>
    </>
  )
}
