import { useEffect, useRef, useState, type PointerEvent } from 'react'
import { Icon } from '../ui/Icon'

const MAX = 6
/** A picture from the book, full screen: two fingers or a double tap to enlarge, one finger to move it. */
export function ImageViewer({ src, onClose }: { src: string; onClose(): void }) {
  const [t, setT] = useState({ k: 1, x: 0, y: 0 })
  const fingers = useRef(new Map<number, { x: number; y: number }>())
  const lastTap = useRef(0)

  useEffect(() => {
    const key = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose() }
    window.addEventListener('keydown', key)
    return () => window.removeEventListener('keydown', key)
  }, [onClose])

  const spread = () => {
    const [a, b] = [...fingers.current.values()]
    return { d: Math.hypot(a.x - b.x, a.y - b.y), x: (a.x + b.x) / 2 - innerWidth / 2, y: (a.y + b.y) / 2 - innerHeight / 2 }
  }
  function down(e: PointerEvent) {
    e.currentTarget.setPointerCapture?.(e.pointerId)
    fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY })
    if (fingers.current.size > 1) { lastTap.current = 0; return }
    if (e.timeStamp - lastTap.current < 300) {
      const x = e.clientX - innerWidth / 2, y = e.clientY - innerHeight / 2
      setT(p => (p.k > 1 ? { k: 1, x: 0, y: 0 } : { k: 2.5, x: -x * 1.5, y: -y * 1.5 }))
      lastTap.current = 0
    } else lastTap.current = e.timeStamp
  }
  function move(e: PointerEvent) {
    const was = fingers.current.get(e.pointerId)
    if (!was) return
    if (fingers.current.size === 1) {
      const dx = e.clientX - was.x, dy = e.clientY - was.y
      setT(p => (p.k > 1 ? { ...p, x: p.x + dx, y: p.y + dy } : p))
      fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY })
      return
    }
    const a = spread()
    fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY })
    const b = spread()
    setT(p => {
      const k = Math.min(MAX, Math.max(1, p.k * (b.d / (a.d || 1))))
      if (k === 1) return { k, x: 0, y: 0 }
      return { k, x: b.x - (a.x - p.x) * (k / p.k), y: b.y - (a.y - p.y) * (k / p.k) }
    })
  }
  const up = (e: PointerEvent) => { fingers.current.delete(e.pointerId) }

  return (
    <div className="viewer" role="dialog" aria-modal="true" aria-label="Imagen" onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up}>
      <img src={src} alt="" draggable={false} style={{ transform: `translate(${t.x}px, ${t.y}px) scale(${t.k})` }} />
      <button type="button" className="round" aria-label="Cerrar la imagen" onPointerDown={e => e.stopPropagation()} onClick={onClose}><Icon name="close" /></button>
    </div>
  )
}
