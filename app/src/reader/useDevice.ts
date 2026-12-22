import { useEffect, useState } from 'react'

const query = () => globalThis.matchMedia?.('(prefers-color-scheme: dark)')

/** Whether the phone or tablet itself is in dark mode, following changes. */
export function useDeviceDark(): boolean {
  const [dark, setDark] = useState(() => !!query()?.matches)
  useEffect(() => {
    const q = query()
    if (!q) return
    const on = () => setDark(q.matches)
    q.addEventListener('change', on)
    return () => q.removeEventListener('change', on)
  }, [])
  return dark
}

const IDLE = 10 * 60_000
/** Keeps the screen on while there is reading going on; ten minutes on the same page and it may switch off. */
export function useAwake(on: boolean, activity: unknown) {
  useEffect(() => {
    if (!on) return
    const plugin = import('@capacitor-community/keep-awake') // the module: see aloud.ts
    const allow = () => { void plugin.then(m => m.KeepAwake.allowSleep()).catch(() => {}) }
    void plugin.then(m => m.KeepAwake.keepAwake()).catch(() => {})
    const t = setTimeout(allow, IDLE)
    return () => { clearTimeout(t); allow() }
  }, [on, activity])
}
