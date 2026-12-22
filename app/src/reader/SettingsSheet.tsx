import { Icon } from '../ui/Icon'
import { Sheet } from '../ui/Sheet'
import { FONT_MAX, FONT_MIN, THEMES, type ReaderSettings, type ReaderTheme } from './settings'

const THEME_NAMES: Record<ReaderTheme, string> = { claro: 'claro', sepia: 'sepia', oscuro: 'oscuro', negro: 'negro' }
const round1 = (n: number) => Math.round(n * 10) / 10

interface Props {
  settings: ReaderSettings
  onChange(next: ReaderSettings): void
  onClose(): void
  kind: 'epub' | 'pdf'
  zoom?: number
  onZoom?(zoom: number): void
}

export function SettingsSheet({ settings: s, onChange, onClose, kind, zoom = 1, onZoom }: Props) {
  const set = (patch: Partial<ReaderSettings>) => onChange({ ...s, ...patch })
  return (
    <Sheet title="Ajustes de lectura" onClose={onClose}>
      {kind === 'epub' && (
        <div className="setting">
          <Icon name="type" size={20} /><span className="name">Letra</span>
          <div className="ctl">
            <button type="button" className="step" style={{ fontSize: 14 }} aria-label="Letra más pequeña" disabled={s.fontSize <= FONT_MIN} onClick={() => set({ fontSize: s.fontSize - 1 })}>A</button>
            <span className="small muted" style={{ minWidth: 26, textAlign: 'center' }}>{s.fontSize}</span>
            <button type="button" className="step" style={{ fontSize: 21 }} aria-label="Letra más grande" disabled={s.fontSize >= FONT_MAX} onClick={() => set({ fontSize: s.fontSize + 1 })}>A</button>
          </div>
        </div>
      )}
      {kind === 'pdf' && onZoom && (
        <div className="setting">
          <Icon name="search" size={20} /><span className="name">Tamaño</span>
          <div className="ctl">
            <button type="button" className="step" aria-label="Más pequeño" disabled={zoom <= 0.5} onClick={() => onZoom(round1(zoom - 0.25))}>−</button>
            <span className="small muted" style={{ minWidth: 44, textAlign: 'center' }}>{Math.round(zoom * 100)} %</span>
            <button type="button" className="step" aria-label="Más grande" disabled={zoom >= 3} onClick={() => onZoom(round1(zoom + 0.25))}>+</button>
          </div>
        </div>
      )}
      <div className="setting">
        <Icon name="sun" size={20} /><span className="name">Tema</span>
        <div className="ctl">
          {(Object.keys(THEMES) as ReaderTheme[]).map(t => (
            <button key={t} type="button" className="swatch" aria-label={`Tema ${THEME_NAMES[t]}`} aria-pressed={s.theme === t} onClick={() => set({ theme: t })}>
              <i style={{ background: THEMES[t].bg }} />
            </button>
          ))}
        </div>
      </div>
      {kind === 'epub' && (
        <>
          <div className="setting">
            <Icon name="page" size={20} /><span className="name">Paso</span>
            <div className="mini-seg">
              <button type="button" aria-pressed={s.flow === 'paginas'} onClick={() => set({ flow: 'paginas' })}>Páginas</button>
              <button type="button" aria-pressed={s.flow === 'desplazar'} onClick={() => set({ flow: 'desplazar' })}>Desplazar</button>
            </div>
          </div>
          <div className="setting">
            <Icon name="book" size={20} /><span className="name">Tipografía</span>
            <div className="mini-seg">
              <button type="button" aria-pressed={s.font === 'literata'} onClick={() => set({ font: 'literata' })}>Literata</button>
              <button type="button" aria-pressed={s.font === 'sistema'} onClick={() => set({ font: 'sistema' })}>Del libro</button>
            </div>
          </div>
          <div className="setting">
            <Icon name="lines" size={20} /><span className="name">Interlineado</span>
            <div className="ctl">
              <button type="button" className="step" aria-label="Menos interlineado" disabled={s.lineHeight <= 1.2} onClick={() => set({ lineHeight: round1(s.lineHeight - 0.1) })}>−</button>
              <span className="small muted" style={{ minWidth: 26, textAlign: 'center' }}>{s.lineHeight.toFixed(1).replace('.', ',')}</span>
              <button type="button" className="step" aria-label="Más interlineado" disabled={s.lineHeight >= 2.2} onClick={() => set({ lineHeight: round1(s.lineHeight + 0.1) })}>+</button>
            </div>
          </div>
          <div className="setting">
            <Icon name="margin" size={20} /><span className="name">Márgenes</span>
            <div className="ctl">
              <button type="button" className="step" aria-label="Márgenes más estrechos" disabled={s.margin <= 8} onClick={() => set({ margin: s.margin - 8 })}>−</button>
              <button type="button" className="step" aria-label="Márgenes más anchos" disabled={s.margin >= 80} onClick={() => set({ margin: s.margin + 8 })}>+</button>
            </div>
          </div>
        </>
      )}
    </Sheet>
  )
}
