import type { Period } from '../../../shared/api'

const es1 = new Intl.NumberFormat('es', { minimumFractionDigits: 1, maximumFractionDigits: 1 })
const SHORT = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic']
const LONG = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre']
const p2 = (n: number) => String(n).padStart(2, '0')

export function formatSize(bytes: number): string {
  if (bytes < 1_048_576) return `${Math.max(1, Math.round(bytes / 1024))} KB`
  const mb = bytes / 1_048_576
  return `${mb >= 10 ? Math.round(mb) : es1.format(mb).replace(/,0$/, '')} MB`
}

export function formatDuration(seconds: number): string {
  if (seconds < 60) return 'menos de 1 min'
  const total = Math.round(seconds / 60)
  const h = Math.floor(total / 60)
  const m = total % 60
  return [h ? `${h} h` : '', m ? `${m} min` : ''].filter(Boolean).join(' ')
}

/** Whole percent; never 0 once started nor 100 before the end. */
export function percent(p: number): string {
  if (p >= 1) return '100 %'
  if (p <= 0) return '0 %'
  return `${Math.min(99, Math.max(1, Math.round(p * 100)))} %`
}

export function todayLocal(d = new Date()): string {
  return `${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())}`
}

const parts = (day: string) => day.split('-').map(Number) as [number, number, number]
const iso = (ms: number) => new Date(ms).toISOString().slice(0, 10)

export function addDays(day: string, n: number): string {
  const [y, m, d] = parts(day)
  return iso(Date.UTC(y, m - 1, d + n))
}

/** A date inside the period n steps away. */
export function shiftPeriod(period: Period, day: string, n: number): string {
  const [y, m] = parts(day)
  if (period === 'week') return addDays(day, 7 * n)
  if (period === 'month') return iso(Date.UTC(y, m - 1 + n, 1))
  return `${y + n}-01-01`
}

export function periodLabel(period: Period, from: string, to: string): string {
  const [fy, fm, fd] = parts(from)
  const [ty, tm, td] = parts(to)
  if (period === 'year') return String(fy)
  if (period === 'month') return `${LONG[fm - 1]} ${fy}`
  return fm === tm ? `${fd}–${td} ${SHORT[tm - 1]} ${ty}` : `${fd} ${SHORT[fm - 1]} – ${td} ${SHORT[tm - 1]} ${ty}`
}

export function daysBetween(from: string, to: string): string[] {
  const out: string[] = []
  for (let d = from; d <= to && out.length < 400; d = addDays(d, 1)) out.push(d)
  return out
}

export const plural = (n: number, one: string, many: string) => `${n.toLocaleString('es')} ${n === 1 ? one : many}`
