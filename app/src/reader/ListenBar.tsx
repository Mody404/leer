import { Icon } from '../ui/Icon'
import type { AloudState, Sleep } from './aloud'

const RATES = [0.75, 1, 1.25, 1.5, 1.75, 2]
const SLEEP: { value: string; label: string; sleep: Sleep }[] = [
  { value: '', label: 'Sin temporizador', sleep: null }, { value: '15', label: '15 minutos', sleep: 15 }, { value: '30', label: '30 minutos', sleep: 30 },
  { value: '60', label: '1 hora', sleep: 60 }, { value: 'chapter', label: 'Al acabar el capítulo', sleep: 'chapter' },
]

interface Props { state: AloudState; rate: number; sleep: Sleep; onToggle(): void; onRate(r: number): void; onSleep(s: Sleep): void; onStop(): void }
export function ListenBar({ state, rate, sleep, onToggle, onRate, onSleep, onStop }: Props) {
  const next = RATES[(RATES.indexOf(rate) + 1) % RATES.length] ?? 1
  return (
    <div className="listen-bar" role="toolbar" aria-label="Lectura en voz alta">
      <button type="button" className="round" aria-label={state === 'playing' ? 'Pausar' : 'Seguir escuchando'} onClick={onToggle}><Icon name={state === 'playing' ? 'pause' : 'play'} /></button>
      <button type="button" className="rate" aria-label={`Velocidad ${rate}. Cambiar a ${next}`} onClick={() => onRate(next)}>{String(rate).replace('.', ',')}×</button>
      <label className="timer"><Icon name="timer" size={20} />
        <select aria-label="Temporizador" value={sleep === null ? '' : String(sleep)} onChange={e => onSleep(SLEEP.find(s => s.value === e.target.value)!.sleep)}>
          {SLEEP.map(s => <option key={s.value} value={s.value}>{s.label}</option>)}
        </select>
      </label>
      <button type="button" className="round plain" aria-label="Dejar de escuchar" onClick={onStop}><Icon name="close" /></button>
    </div>
  )
}
