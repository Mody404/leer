import type { ReadingSession } from '../../../shared/api'
import { db } from '../db/db'
import { scheduleFlush } from '../progress/sync'

const IDLE_MS = 120_000       // a gap longer than this counts as this much, no more
const MIN_SECONDS = 10
const MAX_PIECE_MS = 30 * 60_000

export function localDay(ms: number): string {
  const d = new Date(ms)
  const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`
}

const newId = () => (globalThis.crypto?.randomUUID?.() ?? `${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}-${Math.random().toString(36).slice(2)}`)

/** Counts active reading time for one open book and queues it as reading sessions. */
export function createTracker(bookId: string, now: () => number = () => Date.now()) {
  let startedAt: number | null = null
  let last = 0
  let activeMs = 0
  let paused = false
  let from = 0
  let to = 0
  let writes: Promise<void> = Promise.resolve()

  function cut(endedAt: number) {
    if (startedAt === null) return
    const seconds = Math.round(activeMs / 1000)
    const session: ReadingSession = { id: newId(), bookId, day: localDay(startedAt), startedAt, endedAt, seconds, progressFrom: from, progressTo: to }
    startedAt = null
    activeMs = 0
    if (seconds < MIN_SECONDS) return
    writes = writes.then(async () => {
      await db.outbox.put({ id: session.id, kind: 'session', payload: session, createdAt: endedAt })
      scheduleFlush()
    }).catch(() => {})
  }

  /** The reader did something (turned a page, scrolled). */
  function activity(progress: number) {
    const t = now()
    if (startedAt === null) {
      startedAt = t
      from = progress
    } else if (!paused) {
      activeMs += Math.min(t - last, IDLE_MS)
    }
    paused = false
    last = t
    to = progress
    if (activeMs >= MAX_PIECE_MS) {
      cut(t)
      startedAt = t
      from = progress
    }
  }

  /** The app went to the background. */
  function pause() {
    if (startedAt === null || paused) return
    const t = now()
    activeMs += Math.min(t - last, IDLE_MS)
    paused = true
    last = t
  }

  /** The book was closed. */
  async function stop() {
    pause()
    cut(now())
    await writes
  }

  /** The app is going away and may never come back: save the time so far. Reading on starts a new piece. */
  async function checkpoint() {
    pause()
    cut(now())
    await writes
  }

  return { activity, pause, checkpoint, stop }
}
export type Tracker = ReturnType<typeof createTracker>
