import type { Position } from '../../../shared/api'
import { db, type PositionRow } from '../db/db'

const toPosition = (r: PositionRow): Position => ({ location: r.location, progress: r.progress, updatedAt: r.updatedAt, finished: r.finished })

/** Saves where the reader is, on this device, marked as not yet sent. */
export async function savePosition(bookId: string, p: { location: string; progress: number; finished?: boolean }): Promise<Position> {
  return db.transaction('rw', db.positions, async () => {
    const prev = await db.positions.get(bookId)
    // Strictly increasing, so "which save did the server confirm" is never ambiguous.
    const updatedAt = Math.max(Date.now(), (prev?.updatedAt ?? 0) + 1)
    const row: PositionRow = { bookId, location: p.location, progress: p.progress, updatedAt, finished: p.finished ?? false, dirty: 1 }
    await db.positions.put(row)
    return toPosition(row)
  })
}

export async function getPosition(bookId: string): Promise<Position | null> {
  const row = await db.positions.get(bookId)
  return row ? toPosition(row) : null
}

export async function listDirty(): Promise<{ bookId: string; position: Position }[]> {
  return (await db.positions.where('dirty').equals(1).toArray()).map(r => ({ bookId: r.bookId, position: toPosition(r) }))
}

/** Clears "not yet sent" only if nothing newer was saved while the upload was in flight. */
export async function markSynced(bookId: string, updatedAt: number): Promise<void> {
  await db.positions.where('bookId').equals(bookId).and(r => r.updatedAt === updatedAt).modify({ dirty: 0 })
}

export async function adoptRemote(bookId: string, remote: Position): Promise<void> {
  await db.positions.put({ bookId, ...remote, dirty: 0 })
}
