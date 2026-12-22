import { putSettings } from '../api/client'
import { kvGet, kvSet } from '../db/db'

export type ReaderTheme = 'claro' | 'sepia' | 'oscuro' | 'negro'
export const FONTS = { literata: 'Literata', sans: 'Sin remates', dislexia: 'Para dislexia', sistema: 'La del libro' } as const
export type ReaderFont = keyof typeof FONTS
export interface ReaderSettings {
  fontSize: number
  /** 'auto' is light or dark, as the device is. */
  theme: ReaderTheme | 'auto'
  flow: 'paginas' | 'desplazar'
  font: ReaderFont
  lineHeight: number
  margin: number
  weight: 'normal' | 'fuerte'
  justify: boolean
  /** Pages slide instead of just changing. */
  animated: boolean
  /** Keep the screen on while reading. */
  awake: boolean
  /** 1 leaves the screen as it is; less darkens the page further. */
  brightness: number
  voiceRate: number
  /** Give PDF pages the colours of the theme. */
  pdfTint: boolean
}
export const DEFAULTS: ReaderSettings = {
  fontSize: 17, theme: 'claro', flow: 'paginas', font: 'literata', lineHeight: 1.6, margin: 32,
  weight: 'normal', justify: false, animated: true, awake: true, brightness: 1, voiceRate: 1, pdfTint: true,
}
export const FONT_MIN = 12
export const FONT_MAX = 30
export const THEMES: Record<ReaderTheme, { bg: string; fg: string; link: string }> = {
  claro: { bg: '#FFFFFF', fg: '#1C1C1A', link: '#3F4A39' },
  sepia: { bg: '#EFE6D5', fg: '#33281B', link: '#5A4630' },
  oscuro: { bg: '#2B2B29', fg: '#E4E2DC', link: '#B9C4B0' },
  negro: { bg: '#000000', fg: '#D0CEC8', link: '#B9C4B0' },
}

const num = (v: unknown, min: number, max: number, fallback: number) =>
  typeof v === 'number' && Number.isFinite(v) ? Math.min(max, Math.max(min, v)) : fallback
const oneOf = <T extends string>(v: unknown, options: readonly T[], fallback: T): T => (options.includes(v as T) ? (v as T) : fallback)

const flag = (v: unknown, fallback: boolean) => (typeof v === 'boolean' ? v : fallback)

export const resolveTheme = (t: ReaderSettings['theme'], deviceIsDark: boolean): ReaderTheme => (t === 'auto' ? (deviceIsDark ? 'oscuro' : 'claro') : t)

export function clean(raw: unknown): ReaderSettings {
  const r = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>
  return {
    fontSize: Math.round(num(r.fontSize, FONT_MIN, FONT_MAX, DEFAULTS.fontSize)),
    theme: oneOf(r.theme, ['auto', 'claro', 'sepia', 'oscuro', 'negro'] as const, DEFAULTS.theme),
    flow: oneOf(r.flow, ['paginas', 'desplazar'] as const, DEFAULTS.flow),
    font: oneOf(r.font, Object.keys(FONTS) as ReaderFont[], DEFAULTS.font),
    lineHeight: num(r.lineHeight, 1.2, 2.2, DEFAULTS.lineHeight),
    margin: num(r.margin, 8, 80, DEFAULTS.margin),
    weight: oneOf(r.weight, ['normal', 'fuerte'] as const, DEFAULTS.weight),
    justify: flag(r.justify, DEFAULTS.justify),
    animated: flag(r.animated, DEFAULTS.animated),
    awake: flag(r.awake, DEFAULTS.awake),
    brightness: num(r.brightness, 0.3, 1, DEFAULTS.brightness),
    voiceRate: num(r.voiceRate, 0.5, 2, DEFAULTS.voiceRate),
    pdfTint: flag(r.pdfTint, DEFAULTS.pdfTint),
  }
}

export const loadSettings = async (): Promise<ReaderSettings> => clean(await kvGet('reader'))

export async function saveSettings(s: ReaderSettings): Promise<ReaderSettings> {
  const cleaned = clean(s)
  await kvSet('reader', cleaned)
  void putSettings({ reader: cleaned }).catch(() => {}) // best effort: the device copy is what the reader uses
  return cleaned
}
