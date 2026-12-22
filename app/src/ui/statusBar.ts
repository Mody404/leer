import { useEffect } from 'react'

const isDark = (hex: string) => {
  const n = parseInt(hex.slice(1), 16)
  return ((n >> 16) & 255) * 0.299 + ((n >> 8) & 255) * 0.587 + (n & 255) * 0.114 < 128
}

async function apply(kind: 'Dark' | 'Light' | 'Default') {
  try {
    const { StatusBar, Style } = await import('@capacitor/status-bar')
    await StatusBar.setStyle({ style: Style[kind] })
  } catch { /* cosmetic only */ }
}

/** In the iOS app, keeps the clock and battery readable over a page of this colour ("#RRGGBB"). */
export function useStatusBar(background: string) {
  const ios = (globalThis as any).Capacitor?.getPlatform?.() === 'ios'
  useEffect(() => { if (ios) void apply(isDark(background) ? 'Dark' : 'Light') }, [ios, background])
  useEffect(() => (ios ? () => { void apply('Default') } : undefined), [ios])
}
