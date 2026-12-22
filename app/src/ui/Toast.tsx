import { useSyncExternalStore } from 'react'

interface ToastState { id: number; message: string; action?: { label: string; run: () => void } }
let current: ToastState | null = null
let timer: ReturnType<typeof setTimeout> | undefined
let nextId = 1
const listeners = new Set<() => void>()
const emit = () => listeners.forEach(l => l())

export function toast(message: string, action?: { label: string; run: () => void }) {
  clearTimeout(timer)
  current = { id: nextId++, message, action }
  emit()
  timer = setTimeout(dismiss, action ? 9000 : 5000)
}
export function dismiss() {
  clearTimeout(timer)
  current = null
  emit()
}

export function Toaster() {
  const t = useSyncExternalStore(l => { listeners.add(l); return () => listeners.delete(l) }, () => current)
  if (!t) return null
  return (
    <div className="toast" role="status">
      <span>{t.message}</span>
      {t.action && <button type="button" onClick={() => { const run = t.action!.run; dismiss(); run() }}>{t.action.label}</button>}
    </div>
  )
}
