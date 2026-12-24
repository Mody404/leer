import type { Period } from '../../shared/api'

const DAY = 86_400_000
const iso = (ms: number) => new Date(ms).toISOString().slice(0, 10)
const utc = (day: string) => Date.parse(`${day}T00:00:00Z`)

export const isDay = (s: unknown): s is string => typeof s === 'string' && /^[12]\d{3}-\d{2}-\d{2}$/.test(s) && !Number.isNaN(utc(s)) && iso(utc(s)) === s

export const addDays = (day: string, n: number) => iso(utc(day) + n * DAY)

export function periodRange(period: Period, date: string): { from: string; to: string } {
  const [y, m] = date.split('-').map(Number)
  if (period === 'year') return { from: `${y}-01-01`, to: `${y}-12-31` }
  if (period === 'month') return { from: iso(Date.UTC(y, m - 1, 1)), to: iso(Date.UTC(y, m, 0)) }
  const weekday = (new Date(utc(date)).getUTCDay() + 6) % 7 // Monday = 0
  const from = addDays(date, -weekday)
  return { from, to: addDays(from, 6) }
}

/** Consecutive read days ending today, or yesterday when today has not been read yet. */
export function streak(days: string[], today: string): number {
  const read = new Set(days)
  let cursor = read.has(today) ? today : addDays(today, -1)
  let n = 0
  while (read.has(cursor)) {
    n++
    cursor = addDays(cursor, -1)
  }
  return n
}
