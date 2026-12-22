import type { ReactNode } from 'react'
import { Icon, type IconName } from '../ui/Icon'
import { Sheet } from '../ui/Sheet'
import { FONT_MAX, FONT_MIN, FONTS, THEMES, type ReaderFont, type ReaderSettings, type ReaderTheme } from './settings'

const round1 = (n: number) => Math.round(n * 10) / 10

interface Props {
  settings: ReaderSettings
  onChange(next: ReaderSettings): void
  onClose(): void
  kind: 'epub' | 'pdf'
  zoom?: number
  onZoom?(zoom: number): void
}

function Row({ icon, name, children }: { icon: IconName; name: string; children: ReactNode }) {
  return <div className="setting"><Icon name={icon} size={20} /><span className="name">{name}</span>{children}</div>
}
function Toggle({ icon, name, on, onChange }: { icon: IconName; name: string; on: boolean; onChange(v: boolean): void }) {
  return (
    <label className="setting"><Icon name={icon} size={20} /><span className="name">{name}</span>
      <input type="checkbox" role="switch" className="switch" checked={on} onChange={e => onChange(e.target.checked)} />
    </label>
  )
}

export function SettingsSheet({ settings: s, onChange, onClose, kind, zoom = 1, onZoom }: Props) {
  const set = (patch: Partial<ReaderSettings>) => onChange({ ...s, ...patch })
  return (
    <Sheet title="Ajustes de lectura" onClose={onClose}>
      {kind === 'epub' && (
        <Row icon="type" name="Letra">
          <div className="ctl">
            <button type="button" className="step" style={{ fontSize: 14 }} aria-label="Letra más pequeña" disabled={s.fontSize <= FONT_MIN} onClick={() => set({ fontSize: s.fontSize - 1 })}>A</button>
            <span className="small muted" style={{ minWidth: 26, textAlign: 'center' }}>{s.fontSize}</span>
            <button type="button" className="step" style={{ fontSize: 21 }} aria-label="Letra más grande" disabled={s.fontSize >= FONT_MAX} onClick={() => set({ fontSize: s.fontSize + 1 })}>A</button>
          </div>
        </Row>
      )}
      {kind === 'pdf' && onZoom && (
        <Row icon="search" name="Tamaño">
          <div className="ctl">
            <button type="button" className="step" aria-label="Más pequeño" disabled={zoom <= 0.5} onClick={() => onZoom(Math.max(0.5, zoom - 0.25))}>−</button>
            <span className="small muted" style={{ minWidth: 44, textAlign: 'center' }}>{Math.round(zoom * 100)} %</span>
            <button type="button" className="step" aria-label="Más grande" disabled={zoom >= 4} onClick={() => onZoom(Math.min(4, zoom + 0.25))}>+</button>
          </div>
        </Row>
      )}
      <Row icon="page" name="Tema">
        <div className="ctl">
          <button type="button" className="swatch" aria-label="Tema automático, como el dispositivo" aria-pressed={s.theme === 'auto'} onClick={() => set({ theme: 'auto' })}>
            <i style={{ background: `linear-gradient(90deg, ${THEMES.claro.bg} 50%, ${THEMES.oscuro.bg} 50%)` }} />
          </button>
          {(Object.keys(THEMES) as ReaderTheme[]).map(t => (
            <button key={t} type="button" className="swatch" aria-label={`Tema ${t}`} aria-pressed={s.theme === t} onClick={() => set({ theme: t })}><i style={{ background: THEMES[t].bg }} /></button>
          ))}
        </div>
      </Row>
      <Row icon="sun" name="Brillo">
        <input type="range" className="slide" aria-label="Brillo de la página" min={30} max={100} value={Math.round(s.brightness * 100)} onChange={e => set({ brightness: Number(e.target.value) / 100 })} />
      </Row>
      {kind === 'pdf' && <Toggle icon="moon" name="Colores del tema en las páginas" on={s.pdfTint} onChange={pdfTint => set({ pdfTint })} />}
      {kind === 'epub' && (
        <>
          <Row icon="book" name="Tipografía">
            <select className="pick" aria-label="Tipografía" value={s.font} onChange={e => set({ font: e.target.value as ReaderFont })}>
              {(Object.keys(FONTS) as ReaderFont[]).map(f => <option key={f} value={f}>{FONTS[f]}</option>)}
            </select>
          </Row>
          <Toggle icon="pen" name="Letra más gruesa" on={s.weight === 'fuerte'} onChange={v => set({ weight: v ? 'fuerte' : 'normal' })} />
          <Toggle icon="lines" name="Texto justificado" on={s.justify} onChange={justify => set({ justify })} />
          <Row icon="lines" name="Interlineado">
            <div className="ctl">
              <button type="button" className="step" aria-label="Menos interlineado" disabled={s.lineHeight <= 1.2} onClick={() => set({ lineHeight: round1(s.lineHeight - 0.1) })}>−</button>
              <span className="small muted" style={{ minWidth: 26, textAlign: 'center' }}>{s.lineHeight.toFixed(1).replace('.', ',')}</span>
              <button type="button" className="step" aria-label="Más interlineado" disabled={s.lineHeight >= 2.2} onClick={() => set({ lineHeight: round1(s.lineHeight + 0.1) })}>+</button>
            </div>
          </Row>
          <Row icon="margin" name="Márgenes">
            <div className="ctl">
              <button type="button" className="step" aria-label="Márgenes más estrechos" disabled={s.margin <= 8} onClick={() => set({ margin: s.margin - 8 })}>−</button>
              <button type="button" className="step" aria-label="Márgenes más anchos" disabled={s.margin >= 80} onClick={() => set({ margin: s.margin + 8 })}>+</button>
            </div>
          </Row>
          <Row icon="page" name="Paso">
            <div className="mini-seg">
              <button type="button" aria-pressed={s.flow === 'paginas'} onClick={() => set({ flow: 'paginas' })}>Páginas</button>
              <button type="button" aria-pressed={s.flow === 'desplazar'} onClick={() => set({ flow: 'desplazar' })}>Desplazar</button>
            </div>
          </Row>
          {s.flow === 'paginas' && <Toggle icon="forward" name="Deslizar al pasar página" on={s.animated} onChange={animated => set({ animated })} />}
        </>
      )}
      <Toggle icon="sun" name="Pantalla siempre encendida" on={s.awake} onChange={awake => set({ awake })} />
    </Sheet>
  )
}
