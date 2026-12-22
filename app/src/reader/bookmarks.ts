import type { Bookmark, HighlightColor } from '../../../shared/api'
import { listBookmarks } from '../api/client'
import { db } from '../db/db'
import { scheduleFlush } from '../progress/sync'

const newId = () => globalThis.crypto?.randomUUID?.() ?? `${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}`
const putId = (id: string) => `bm-put-${id}`
const delId = (id: string) => `bm-del-${id}`

async function store(b: Bookmark, queuedAt: number): Promise<Bookmark> {
  await db.transaction('rw', db.bookmarks, db.outbox, async () => {
    await db.bookmarks.put(b)
    await db.outbox.put({ id: putId(b.id), kind: 'bookmark-put', payload: b, createdAt: queuedAt })
  })
  scheduleFlush()
  return b
}

export function addBookmark(bookId: string, location: string, label: string): Promise<Bookmark> {
  const now = Date.now()
  return store({ id: newId(), bookId, location, label, createdAt: now }, now)
}

const MAX = 5000
export function addHighlight(bookId: string, h: { location: string; label: string; text: string; color: HighlightColor; note?: string }): Promise<Bookmark> {
  const now = Date.now()
  return store({ id: newId(), bookId, location: h.location, label: h.label.slice(0, 300), createdAt: now, color: h.color, text: h.text.slice(0, MAX), note: (h.note ?? '').slice(0, MAX) }, now)
}

let lastEdit = 0
export function updateHighlight(h: Bookmark, change: { color?: HighlightColor; note?: string }): Promise<Bookmark> {
  lastEdit = Math.max(Date.now(), lastEdit + 1) // two edits in the same millisecond are still two versions
  return store({ ...h, ...change, note: (change.note ?? h.note ?? '').slice(0, MAX) }, lastEdit)
}

export async function removeBookmark(id: string): Promise<void> {
  await db.transaction('rw', db.bookmarks, db.outbox, async () => {
    await db.bookmarks.delete(id)
    // Never uploaded: forgetting the pending upload is enough.
    if (await db.outbox.get(putId(id))) await db.outbox.delete(putId(id))
    else await db.outbox.put({ id: delId(id), kind: 'bookmark-delete', payload: { id }, createdAt: Date.now() })
  })
  scheduleFlush()
}

/** This book's bookmarks, brought up to date with the server when it can be reached. */
export async function loadBookmarks(bookId: string): Promise<Bookmark[]> {
  try {
    const remote = await listBookmarks(bookId)
    await db.transaction('rw', db.bookmarks, db.outbox, async () => {
      const pending = await db.outbox.toArray()
      const waitingUpload = new Set(pending.filter(o => o.kind === 'bookmark-put').map(o => (o.payload as Bookmark).id))
      const waitingDelete = new Set(pending.filter(o => o.kind === 'bookmark-delete').map(o => (o.payload as { id: string }).id))
      const onServer = new Set(remote.map(b => b.id))
      const local = await db.bookmarks.where('bookId').equals(bookId).toArray()
      await db.bookmarks.bulkDelete(local.filter(b => !onServer.has(b.id) && !waitingUpload.has(b.id)).map(b => b.id))
      // A server from before highlights existed answers without their colour and text: keep ours.
      const mine = new Map(local.map(b => [b.id, b]))
      await db.bookmarks.bulkPut(remote.filter(b => !waitingDelete.has(b.id) && !waitingUpload.has(b.id)).map(b => ({ ...mine.get(b.id), ...b })))
    })
  } catch { /* offline: what is saved here is what there is */ }
  return (await db.bookmarks.where('bookId').equals(bookId).toArray()).sort((a, b) => a.createdAt - b.createdAt)
}
